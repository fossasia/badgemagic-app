// Opt in with an existing copy of the app's LFM3-1.7B-Q4_K_M.gguf:
// CLIPART_MODEL=/path/to/model.gguf flutter test -r expanded test_integration/clipart_model_test.dart
// Use --plain-name to repeat one case. This never downloads a model.
import 'dart:io';

import 'package:badgemagic/others/clipart_agent.dart';
import 'package:badgemagic/others/clipart_drawing_tools.dart';
import 'package:badgemagic/others/clipart_inference.dart';
import 'package:badgemagic/providers/clipart_model_download.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final path = Platform.environment['CLIPART_MODEL'];
  late LocalClipartInference inference;
  late ClipartAgent agent;
  late List<List<bool>> grid;

  setUpAll(() async {
    if (path == null || path.isEmpty) {
      fail('Set CLIPART_MODEL to the GGUF path.');
    }
    final model = ClipartModelDownload.models.first;
    final file = File(path);
    expect(await file.length(), model.size);
    final digest = await sha256.bind(file.openRead()).single;
    expect(digest.toString(), model.checksum);
    stdout.writeln('Model SHA-256 $digest on ${Platform.operatingSystem}');
  });

  setUp(() {
    inference = LocalClipartInference();
    addTearDown(inference.dispose);
    agent = ClipartAgent();
    grid = List.generate(11, (_) => List.filled(44, false));
  });

  Future<Set<ClipartPixel>> draw(String prompt,
      {List<String>? expectedFirstCalls}) async {
    final timer = Stopwatch()..start();
    final calls = <String>[];
    final strokes = agent.draw(
      prompt,
      pixelTools: true,
      trace: stdout.writeln,
      snapshot: () => [
        for (final row in grid) [...row]
      ],
      generate: (request) async {
        final reply = await inference.generate(path!, request);
        if (calls.isEmpty && expectedFirstCalls != null) {
          expect(reply.calls.map((call) => call.name), expectedFirstCalls);
        }
        calls.addAll(reply.calls.map((call) => call.name));
        return reply;
      },
    );
    final pixels = <ClipartPixel>{};
    try {
      await strokes.forEach((changes) {
        for (final p in changes) {
          grid[p.y][p.x] = !grid[p.y][p.x];
        }
      }).timeout(const Duration(minutes: 2));
    } finally {
      // Include the actual preview even when the next response is truncated.
      for (var y = 0; y < 11; y++) {
        for (var x = 0; x < 44; x++) {
          if (grid[y][x]) pixels.add((x: x, y: y));
        }
      }
      stdout.writeln('[$prompt] ${timer.elapsedMilliseconds} ms, '
          '${pixels.length} pixels, calls=$calls');
      for (final row in grid) {
        stdout.writeln(row.map((on) => on ? '#' : '.').join());
      }
    }
    expect(calls, isNotEmpty);
    expect(pixels, isNotEmpty);
    expect(agent.hasPartialPreview, isFalse,
        reason: 'The model must finish after seeing its work.');
    return pixels;
  }

  const timeout = Timeout(Duration(minutes: 5));

  test('two native calls in one reply draw the endpoints before the line',
      () async {
    final pixels = await draw(
      'In one response call add_pixels for (2,5) and (40,5), then call add_lines to connect those two dots.',
      expectedFirstCalls: ['add_pixels', 'add_lines'],
    );
    expect(pixels, {for (var x = 2; x <= 40; x++) (x: x, y: 5)});
  }, timeout: timeout);

  test('two dots and a follow-up using the kept canvas', () async {
    final dots = await draw('Draw two dots at (2,5) and (40,5)');
    expect(dots, {(x: 2, y: 5), (x: 40, y: 5)});
    agent.remember(grid);
    final line = await draw('Connect the two dots with a straight line');
    expect(line, {for (var x = 2; x <= 40; x++) (x: x, y: 5)});
  }, timeout: timeout);

  test('rectangle outline without extra pixels', () async {
    final pixels = await draw('Draw a rectangle with corners (8,2) and (35,8)');
    expect(pixels, {
      for (var x = 8; x <= 35; x++) ...[(x: x, y: 2), (x: x, y: 8)],
      for (var y = 3; y < 8; y++) ...[(x: 8, y: y), (x: 35, y: y)],
    });
  }, timeout: timeout);

  test('erase a segment without changing unrelated LEDs', () async {
    grid[1][1] = true;
    grid[5].fillRange(2, 41, true);
    final pixels = await draw('Erase the line from (2,5) to (40,5)');
    expect(pixels, {(x: 1, y: 1)});
  }, timeout: timeout);

  test('triangle outline with all three edges', () async {
    final pixels =
        await draw('Draw a triangle with vertices (1,9), (22,1), (42,9)');
    // Interpolate the slopes independently of the drawing tool.
    expect(pixels, {
      for (var x = 1; x <= 42; x++) ...[
        (x: x, y: 9),
        (x: x, y: 1 + (8 * (x - 22).abs() / (x < 22 ? 21 : 20)).round()),
      ],
    });
  }, timeout: timeout);

  // A single row or column cannot depict either object. Passing this minimum
  // still requires visual review of the printed silhouettes.
  for (final subject in ['Rocket', 'House']) {
    test('$subject spans multiple rows and columns', () async {
      final pixels = await draw(subject);
      final columns = pixels.map((p) => p.x).toSet().length;
      final rows = pixels.map((p) => p.y).toSet().length;
      expect(columns > 1 && rows > 1, isTrue,
          reason: '$subject spans $columns × $rows (columns × rows).');
    }, timeout: timeout);
  }
}
