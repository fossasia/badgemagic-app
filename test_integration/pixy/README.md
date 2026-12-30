# Architecture study — Pixy and a local drawing agent

This draft records an experiment with two ways to change the same 44 × 11
LED matrix. The model files require a **1.31 GB** download on first activation.
That cost may put users off. The prompt competes with drawing space on a
phone, and the mode switch, preview controls and dialogs need more work.

## Two ways to draw

1. **Draw Clipart**. Given a prompt such as “House”, LFM3 1.7B returns a
   structured plan with subjects, centers and heights. Pixy generates a
   16 × 16 sprite for each distinct subject. The app crops, scales and
   positions the sprites while protecting the LEDs already lit on the badge.
2. **Edit pixels and lines**. Keep the house, then use the icon at the start
   of the prompt to change modes. Ask for “Add a line from (4,10) to (39,10)”.
   The [agent](../../lib/others/clipart_agent.dart) lets the same LLM call
   `add_pixels`, `erase_pixels`, `add_lines` and `erase_lines`. The app checks
   the coordinates, applies valid calls to a preview and sends back the
   results and updated matrix. The model can correct an edit or finish.
   The loop stops on repeated lack of progress, after 48 turns or when the
   editor's two-minute time limit expires. The user can also stop it.

Both modes produce a preview. **Keep** makes the whole request one undoable
change. **Cancel** restores the previous matrix. The sequential `draw_sprite`
experiment described below is a separate comparison in the test harness.

| Pixy draws the house | The agent adds a line under it |
| --- | --- |
| ![House preview on the LED matrix](../../docs/images/pixy-scene.png) | ![The same house with its base extended on both sides](../../docs/images/pixy-edit.png) |

These are Flutter widget captures with both models running locally on macOS.
The line covers 36 LEDs. The house already lit nine of them, so the editor
added 27. After keeping the line, **Undo** restored the original house.

## Native Flutter path

**Draw Clipart** on 64-bit Android uses the [LFM3 planner](../../lib/others/pixy/planner.dart) once per scene. A Dart worker isolate runs [Pixy](https://huggingface.co/harryfrz/pixy) through the [ONNX Runtime C API](https://github.com/microsoft/onnxruntime/blob/v1.23.2/include/onnxruntime/core/session/onnxruntime_c_api.h) from the [Android AAR](https://central.sonatype.com/artifact/com.microsoft.onnxruntime/onnxruntime-android/1.23.2). The app has no Python dependency. The text graph is released before loading the sprite graph. Repeated subjects in one scene share an image. Stop requests are handled between native calls. The renderer protects existing lit pixels and submits one combined preview.

The app's [download manifest](../../lib/providers/clipart_model_download.dart) pins the files, sizes and SHA-256 digests. Models are downloaded only on activation. A partial installation stays unavailable until every file is verified.

Run these checks on a desktop from the project root. The integration test needs a local copy of [LFM3-1.7B-Q4_K_M.gguf](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF), the three Pixy files listed below, and a native ONNX Runtime library exposing C API 23. The test environment variables supply local paths. The Android app uses its private storage and the packaged library.

```sh
flutter test test/pixy_test.dart test/clipart_prompt_test.dart test/clipart_model_download_test.dart
export CLIPART_MODEL=/path/to/LFM3-1.7B-Q4_K_M.gguf
export PIXY_DIR=/path/to/pixy
export PIXY_ORT=/path/to/libonnxruntime.dylib
PIXY_NATIVE=1 PIXY_EXTRA=1 flutter test -r expanded test_integration/pixy/scene_test.dart
PIXY_NATIVE=1 PIXY_PROMPT="Two sailboats" flutter test -r expanded test_integration/pixy/scene_test.dart
flutter test -r expanded test_integration/clipart_model_test.dart
```

In native mode the test checks a single response, preview, commit and undo availability. It prints the actual plan, bounds and final grid. The desktop timings do not predict Android performance. The native sampler uses the same seed and noise sequence as the Python reference. Differences in floating-point precision and ordering equally confident pixels can change the sprite.

The native renderer measures LED coverage using integer areas. It first tries the requested heights. If a collision requires shrinking the row, the renderer prioritizes a dark column between adjacent sprites to keep their outlines distinct. Both modes preserve the model's left-to-right order, using plan order to break ties.

For Android verification, install a fresh build on a 64-bit device and activate the model. Check progress and cancellation, then restart offline. Try a single subject, two identical subjects and an addition beside existing artwork. Check Stop, Keep, Undo and removal. Monitor memory while loading and drawing on the target device.

## Python reference

The [Pixy model card](https://huggingface.co/harryfrz/pixy) describes the two ONNX graphs. The experiment uses a local implementation of the 12-step sampler with guidance 3 and a fixed seed. The following commands use Python 3.12 and the model revision tested on macOS.

```sh
python3.12 -m venv build/pixy-venv
. build/pixy-venv/bin/activate
python -m pip install numpy onnxruntime tokenizers huggingface_hub
export PIXY_DIR="$PWD/build/pixy"
hf download harryfrz/pixy text_fp16.onnx sprite_fp16.onnx tokenizer.json \
  --revision 9985693068447ff30d2e0931617e08e75eef72ac --local-dir "$PIXY_DIR"
python test_integration/pixy/pixy.py --seed 0 Rocket House 'sailing boat'
python -m unittest discover -s test_integration/pixy
```

You can set `PIXY_DIR` to an existing download. The three files total roughly 208.5 MB. No model files are bundled. Keep the model and CLIP license notices with any future redistribution.

The first column shows the generated 16 × 16 sprite. The second shows the lit pixels after cropping transparent margins and scaling to 11 rows. The renderer averages coverage, lights the outer edge and retains dark interior marks. It uses the same conversion for every subject. The origin is at the top left. The requested center moves inward if necessary to fit the sprite on the badge.

## Plan the entire scene in one response

With the same Python environment, set `CLIPART_MODEL` to an existing local copy of LFM3-1.7B-Q4_K_M.gguf. The default experiment runs five requests on empty badges. Use `PIXY_PROMPT` for your own request or `PIXY_EXTRA=1` for six additional checks.

```sh
export PIXY_PYTHON="$(command -v python)"
export CLIPART_MODEL=/path/to/LFM3-1.7B-Q4_K_M.gguf
flutter test -r expanded test_integration/pixy/scene_test.dart
PIXY_PROMPT="Two sailboats" flutter test -r expanded test_integration/pixy/scene_test.dart
PIXY_EXTRA=1 flutter test -r expanded test_integration/pixy/scene_test.dart
```

LFM3 returns a constrained JSON array of one to eight sprites. Each entry has a free-text English subject, center x and y, and height. The instructions give default x positions for left, center and right. Only the model sees the request. An incomplete or invalid plan fails before any pixels enter the editor.

Pixy generates each distinct subject once per seed while cached. If the measured sprite rectangles already fit without intersections, their positions stay unchanged. On collision the renderer searches for a horizontal arrangement in the requested x order, keeping the original order for ties. It minimizes squared height loss first, then the number of touching pairs, then squared movement from the requested centers. Resizing reuses the original sprite. If no visible arrangement fits, the request fails. This fallback assumes a row of separate objects. Deliberate overlaps and complex layered scenes are unsupported.

Each `SCENE` line contains the plan (`commands`), tiles before and after collision handling (`original` and `placed`), planning and total times in milliseconds, completion status and the final editor grid. The editor applies the whole plan as a single preview.

The fixtures check subject names, order, separation, requested numeric coordinates and completion. A custom prompt only checks execution and prints the final badge in the terminal. Inspect the grids to judge recognizability.

## Compare with the sequential tool loop

```sh
PIXY_LOOP=1 flutter test -r expanded test_integration/pixy/scene_test.dart
```

In this mode LFM3 calls `draw_sprite(subject, x, y, height)` for one object at a time and sees the canvas after every call. The editor combines lit pixels without resolving collisions. Use `--plain-name Rocket` in either mode to run a single fixture. A failed test can still leave a useful preview.
