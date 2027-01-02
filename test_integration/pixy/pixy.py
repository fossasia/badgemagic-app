"""Local Pixy experiment. Only the ONNX graphs and tokenizer data are loaded."""

import argparse
import json
import math
import os
import sys
from functools import lru_cache
from pathlib import Path

import numpy as np
import onnxruntime as ort
from tokenizers import Regex, Tokenizer, models, normalizers, pre_tokenizers


def clip_tokenizer(config):
    # Pixy's tokenizer.json is a vocabulary and merge table, not a serialized
    # Hugging Face Tokenizer. CLIP encodes each word independently.
    vocab = {token: i for i, token in enumerate(config["tokens"])}
    merges = [tuple(pair.split()) for pair in config["merges"]]
    result = Tokenizer(models.BPE(vocab, merges, end_of_word_suffix="</w>"))
    result.normalizer = normalizers.Sequence(
        [normalizers.NFC(), normalizers.Lowercase()]
    )
    result.pre_tokenizer = pre_tokenizers.Sequence(
        [
            pre_tokenizers.Split(
                Regex(r"'s|'t|'re|'ve|'m|'ll|'d|\p{L}+|\p{N}|[^\s\p{L}\p{N}]+"),
                behavior="removed",
                invert=True,
            ),
            pre_tokenizers.ByteLevel(add_prefix_space=False, use_regex=False),
        ]
    )
    result.enable_truncation(max_length=config["max_len"] - 2)
    return result


class Pixy:
    def __init__(self, directory):
        config = json.loads((directory / "tokenizer.json").read_text())
        self.encoder = clip_tokenizer(config)
        self.config = config
        options = ort.SessionOptions()
        options.intra_op_num_threads = 4
        options.inter_op_num_threads = 1

        def session(name):
            return ort.InferenceSession(
                str(directory / f"{name}_fp16.onnx"),
                options,
                providers=["CPUExecutionProvider"],
            )

        self.text = session("text")
        self.sprite = session("sprite")

    @lru_cache(maxsize=32)
    def generate(self, subject, seed=0, levels=(0.0, 0.35, 0.65, 1.0)):
        if not isinstance(subject, str) or not subject.strip():
            raise ValueError("A sprite needs a subject")
        cfg = self.config
        ids = [cfg["bos"], *self.encoder.encode(subject).ids, cfg["eos"]]
        padding = cfg["max_len"] - len(ids)
        attention = np.array([[1] * len(ids) + [0] * padding], dtype=np.int64)
        (features,) = self.text.run(
            None,
            {
                "input_ids": np.array([ids + [cfg["pad"]] * padding], dtype=np.int64),
                "attention_mask": attention,
            },
        )
        # In OKLab a neutral colour has a=b=0. Index zero in the output
        # is always transparent, separate from the requested palette.
        lab = np.zeros((2, 32, 3), dtype=np.float32)
        lab[:, : len(levels), 0] = levels
        valid = np.zeros((2, 32), dtype=np.float32)
        valid[:, : len(levels)] = 1
        pixels = np.full((2, 256), -1, dtype=np.int32)
        inputs = {
            "text": np.repeat(features, 2, axis=0),
            "text_mask": np.tile(np.r_[1, attention[0]], (2, 1)).astype(np.float32),
            "drop_text": np.array([0, 1], dtype=np.float32),
            "pal_lab": lab,
            "pal_valid": valid,
            "pix": pixels,
            "guide": np.zeros((2, 256, 4), dtype=np.float32),
            "has_guide": np.zeros(2, dtype=np.float32),
        }
        rng = np.random.default_rng(seed)
        steps = 12
        for step in range(1, steps + 1):
            # Conditional and unconditional predictions share the current grid.
            (logits,) = self.sprite.run(None, inputs)
            conditional, plain = logits[:, :, : len(levels) + 1]
            guided = plain + 3 * (conditional - plain)
            if not np.isfinite(guided).all():
                raise RuntimeError("Invalid sprite prediction")
            scores = guided - guided.max(axis=1, keepdims=True)
            probs = np.exp(scores)
            probs /= probs.sum(axis=1, keepdims=True)
            chosen = (scores + rng.gumbel(size=scores.shape)).argmax(axis=1)
            confidence = probs[np.arange(256), chosen]
            masked = np.flatnonzero(pixels[0] == -1)
            remaining = int(256 * math.cos(math.pi * step / (2 * steps)))
            commit = masked[np.argsort(-confidence[masked])[: len(masked) - remaining]]
            pixels[:, commit] = chosen[commit]
        return pixels[0].reshape(16, 16)


def _weights(source, target):
    """Fraction of each destination cell covered by each source cell."""
    edges = np.linspace(0, source, target + 1)[:, None]
    pos = np.arange(source)
    lengths = np.minimum(pos + 1, edges[1:]) - np.maximum(pos, edges[:-1])
    return np.maximum(lengths, 0) * (target / source)


def _validate_position(x, y, height):
    if any(type(n) is not int for n in (x, y, height)):
        raise ValueError("Integer coordinates and height required")
    if not (0 <= x < 44 and 0 <= y < 11 and 1 <= height <= 11):
        raise ValueError("Expected x=0..43, y=0..10, height=1..11")


class InvisibleSprite(ValueError):
    """The sprite has no lit LEDs at the selected resolution."""


def render(sprite, x, y, height):
    """Fit the nontransparent pixels at the requested center, in badge coordinates."""
    _validate_position(x, y, height)
    rows, cols = np.nonzero(sprite)
    if not len(rows):
        raise ValueError("Pixy produced a transparent sprite")
    obj = sprite[rows.min() : rows.max() + 1, cols.min() : cols.max() + 1]
    h, w = obj.shape
    scale = min(height / h, 44 / w)
    out_h, out_w = max(1, round(h * scale)), max(1, round(w * scale))
    vertical, horizontal = _weights(h, out_h), _weights(w, out_w).T
    # Trace the reduced alpha mask so a one-pixel stroke survives resizing.
    # Preserve interior ink where black covers at least half the LED.
    mask = vertical @ (obj != 0) @ horizontal >= 0.5
    ink = vertical @ (obj == 1) @ horizontal >= 0.5
    p = np.pad(mask, 1)
    inside = p[1:-1, :-2] & p[1:-1, 2:] & p[:-2, 1:-1] & p[2:, 1:-1]
    leds = mask & (~inside | ink)
    if not leds.any():
        raise InvisibleSprite("Sprite disappears at this height")
    left = min(max(x - out_w // 2, 0), 44 - out_w)
    top = min(max(y - out_h // 2, 0), 11 - out_h)
    return {
        "left": left,
        "top": top,
        "rows": ["".join("#" if b else "." for b in row) for row in leds],
    }


def _validate_request(subject, x, y, height):
    _validate_position(x, y, height)
    if not isinstance(subject, str) or not subject.strip() or len(subject) > 64:
        raise ValueError("A sprite needs a subject")


def draw(model, subject, x, y, height, seed=0):
    _validate_request(subject, x, y, height)
    sprite = model.generate(subject.strip().lower(), seed)
    return {**render(sprite, x, y, height), "source": sprite.tolist()}


def _overlap(a, b):
    return (
        a["left"] < b["left"] + len(b["rows"][0])
        and b["left"] < a["left"] + len(a["rows"][0])
        and a["top"] < b["top"] + len(b["rows"])
        and b["top"] < a["top"] + len(a["rows"])
    )


def _pack(plan, sources, original):
    """Resolve collisions in a horizontal row, keeping the requested x order."""
    if not any(_overlap(a, b) for i, a in enumerate(original) for b in original[:i]):
        return original

    # For each possible right edge retain the best prefix of the row.
    # Prefer keeping the original heights, then leaving an unlit column,
    # then minimizing squared movement. Equal x values keep the plan order.
    order = sorted(range(len(plan)), key=lambda i: plan[i]["x"])
    states = {0: ((0, 0, 0), [])}
    for i in order:
        item = plan[i]
        options = {}
        for height in range(item["height"], 0, -1):
            try:
                tile = render(sources[i], item["x"], item["y"], height)
            except InvisibleSprite:
                continue
            width = len(tile["rows"][0])
            # A shorter sprite of the same width can never improve the cost.
            if width in options:
                continue
            options[width] = tile, (item["height"] - height) ** 2
        following = {}
        for edge, ((shrink, touching, motion), prefix) in states.items():
            for width, (tile, loss) in options.items():
                for left in range(edge, 45 - width):
                    end = left + width
                    cost = (
                        shrink + loss,
                        touching + int(edge > 0 and left == edge),
                        motion + (left + width // 2 - item["x"]) ** 2,
                    )
                    if end not in following or cost < following[end][0]:
                        following[end] = cost, [*prefix, {**tile, "left": left}]
        if not following:
            raise ValueError("No visible non-overlapping layout fits the badge")
        states = following
    _, row = min(states.values(), key=lambda state: state[0])
    placed = original.copy()
    for index, tile in zip(order, row):
        placed[index] = tile
    return placed


def compose(model, plan, seed=0):
    """Render a complete plan without adding, removing or renaming objects."""
    if not isinstance(plan, list) or not 1 <= len(plan) <= 8:
        raise ValueError("Expected one to eight sprites")
    for item in plan:
        if not isinstance(item, dict) or set(item) != {"subject", "x", "y", "height"}:
            raise ValueError("Expected subject, x, y, height")
        _validate_request(**item)
    sources = [model.generate(item["subject"].strip().lower(), seed) for item in plan]
    original = [
        render(source, item["x"], item["y"], item["height"])
        for item, source in zip(plan, sources)
    ]
    return {"original": original, "placed": _pack(plan, sources, original)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=os.environ.get("PIXY_DIR"))
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--serve", action="store_true")
    parser.add_argument("subjects", nargs="*")
    args = parser.parse_args()
    if not args.model:
        parser.error("Provide --model or set PIXY_DIR")
    model = Pixy(args.model)
    if args.serve:
        for line in sys.stdin:
            try:
                request = json.loads(line)
                if isinstance(request, list):
                    reply = compose(model, request, seed=args.seed)
                elif isinstance(request, dict) and set(request) == {
                    "subject",
                    "x",
                    "y",
                    "height",
                }:
                    reply = draw(model, **request, seed=args.seed)
                else:
                    raise ValueError("Expected subject, x, y, height")
            except (TypeError, ValueError) as error:
                reply = {"error": str(error)}
            print(json.dumps(reply), flush=True)
        return
    for subject in args.subjects or ["Rocket", "House", "cat", "fish", "sailing boat"]:
        result = draw(model, subject, 22, 5, 11, args.seed)
        print(subject)
        for i, original in enumerate(result["source"]):
            line = result["rows"][i] if i < len(result["rows"]) else ""
            print("".join(" ░▒▓█"[i] for i in original), "  ", line)
        print()


if __name__ == "__main__":
    main()
