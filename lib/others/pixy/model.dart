import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'ort.dart';
import 'tokenizer.dart';

const _steps = 12;
const _colors = 5; // Transparent, then four neutral OKLab levels.
const _pixels = 16 * 16;

/// Match the desktop experiment's NumPy default_rng(0) Gumbel stream.
/// PCG64's initial state and odd increment come from SeedSequence(0).
/// The same noise is used for every subject, independent of plan order.
Float64List _noise() {
  var state = BigInt.parse('35399562948360463058890781895381311971');
  final increment = BigInt.parse('87136372517582989555478159403783844777');
  final multiplier = BigInt.parse('47026247687942121848144207491837523525');
  final noise = Float64List(_steps * _pixels * _colors);
  for (var i = 0; i < noise.length; i++) {
    state = (state * multiplier + increment).toUnsigned(128);
    final bits = ((state >> 64) ^ state).toUnsigned(64);
    final rotate = (state >> 122).toInt();
    final value = ((bits >> rotate) | (bits << (64 - rotate))).toUnsigned(64);
    final uniform = (value >> 11).toInt() / 9007199254740992.0;
    noise[i] = -log(-log(1 - uniform));
  }
  return noise;
}

typedef _Encoding = ({Float32List features, Float32List mask});

/// Runs exclusively in a worker isolate. Keep only the text embeddings
/// through the transition from the text graph to the sprite graph.
class PixyModel {
  PixyModel(this.directory, this.library, this.checkpoint);

  final String directory, library;
  final Future<void> Function() checkpoint;
  final _threads = (Platform.numberOfProcessors ~/ 2).clamp(1, 4);
  late final _gumbels = _noise();

  Future<Map<String, Uint8List>> generate(Iterable<String> subjects) async {
    final unique = subjects.map((s) => s.trim().toLowerCase()).toSet();
    final encodings = await using((arena) async {
      final config =
          jsonDecode(await File('$directory/tokenizer.json').readAsString());
      final tokenizer = PixyTokenizer(config);
      await checkpoint();
      final text = OrtRuntime(arena, library, _threads)
          .open('$directory/text_fp16.onnx');
      final result = <String, _Encoding>{};
      for (final subject in unique) {
        await checkpoint();
        final input = tokenizer.encode(subject);
        final encoded = text.run(
            {
              'input_ids': (input.ids, [1, 32]),
              'attention_mask': (input.mask, [1, 32]),
            },
            'features',
            [1, 33, 512]);
        final mask =
            Float32List.fromList([1, ...input.mask.map((v) => v.toDouble())]);
        result[subject] = (features: encoded, mask: mask);
      }
      return result;
    });

    await checkpoint();
    return using((arena) async {
      // Android ORT 1.23.2 loses a shared FP16 constant when fusing the
      // sprite graph's layer norms. Keep the original normalization ops.
      final sprite = OrtRuntime(arena, library, _threads,
              disabledOptimizers: 'SimplifiedLayerNormFusion')
          .open('$directory/sprite_fp16.onnx');
      return {
        for (final item in encodings.entries)
          item.key: await _sample(sprite, item.value)
      };
    });
  }

  Future<Uint8List> _sample(OrtSession session, _Encoding text) async {
    final palette = Float32List(2 * 32 * 3);
    final valid = Float32List(2 * 32);
    const levels = [0.0, 0.35, 0.65, 1.0];
    for (final base in [0, 32]) {
      for (var i = 0; i < levels.length; i++) {
        palette[(base + i) * 3] = levels[i];
        valid[base + i] = 1;
      }
    }
    Float32List twice(Float32List values) => Float32List(2 * values.length)
      ..setAll(0, values)
      ..setAll(values.length, values);
    final pixels = Int32List(2 * _pixels)..fillRange(0, 2 * _pixels, -1);
    final inputs = <String, Tensor>{
      'text': (twice(text.features), [2, 33, 512]),
      'text_mask': (twice(text.mask), [2, 33]),
      'drop_text': (Float32List.fromList([0, 1]), [2]),
      'pal_lab': (palette, [2, 32, 3]),
      'pal_valid': (valid, [2, 32]),
      'pix': (pixels, [2, _pixels]),
      'guide': (Float32List(2 * _pixels * 4), [2, _pixels, 4]),
      'has_guide': (Float32List(2), [2]),
    };

    final scores = Float32List(_colors);
    final chosen = Uint8List(_pixels);
    final confidence = Float64List(_pixels);
    final masked = List.generate(_pixels, (i) => i);
    for (var step = 0; step < _steps; step++) {
      await checkpoint();
      final output = session.run(inputs, 'logits', [2, _pixels, 33]);
      for (final p in masked) {
        // The second batch item is unconditional. Guidance strength is 3.
        var highest = double.negativeInfinity;
        var best = double.negativeInfinity;
        for (var c = 0; c < _colors; c++) {
          final idx = p * 33 + c;
          final plain = output[idx + _pixels * 33];
          scores[c] = plain + 3 * (output[idx] - plain);
          if (!scores[c].isFinite) {
            throw StateError('Non-finite Pixy prediction');
          }
          highest = max(highest, scores[c]);
          final noisy =
              scores[c] + _gumbels[(step * _pixels + p) * _colors + c];
          if (noisy > best) {
            best = noisy;
            chosen[p] = c;
          }
        }
        var total = 0.0;
        for (final score in scores) {
          total += exp(score - highest);
        }
        confidence[p] = exp(scores[chosen[p]] - highest) / total;
      }
      // Commit the most confident predictions on a cosine schedule.
      masked.sort((a, b) {
        final order = confidence[b].compareTo(confidence[a]);
        return order == 0 ? a.compareTo(b) : order;
      });
      final remaining = (_pixels * cos(pi * (step + 1) / (2 * _steps))).floor();
      final count = masked.length - remaining;
      for (final p in masked.take(count)) {
        pixels[p] = pixels[p + _pixels] = chosen[p];
      }
      masked.removeRange(0, count);
    }
    return Uint8List.fromList(pixels.sublist(0, _pixels));
  }
}
