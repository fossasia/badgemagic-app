import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:badgemagic/others/clipart_inference.dart';
import 'package:badgemagic/others/clipart_prompt.dart';
import 'package:badgemagic/others/clipart_agent.dart';
import 'package:badgemagic/others/pixy/layout.dart';
import 'package:badgemagic/others/pixy/planner.dart';
import 'package:badgemagic/others/pixy/renderer.dart';
import 'package:badgemagic/providers/draw_badge_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

const instruction =
    'You arrange pixel art on a 44x11 LED badge. Call draw_sprite once per '
    'object. A separate artist draws it. Give the artist a short English '
    'subject, without coordinates. The center is x=22, y=5. x increases '
    'right, y increases down. Fit the objects on the badge and keep them '
    'apart. Prefer the full height of 11 for a single object unless the user '
    'specifies a size. Inspect the canvas after each call. If all requested '
    'objects are present, answer Done without calling any tool.';

class DrawSprite extends ToolDefinition {
  DrawSprite()
      : super(
            name: 'draw_sprite',
            description:
                'Draw a single object centered at (x,y) with the requested height in LEDs.',
            parameters: [
              ToolParam.string('subject',
                  required: true,
                  description: 'Short English name of one object'),
              ToolParam.integer('x',
                  required: true, description: 'Horizontal center, 0 to 43'),
              ToolParam.integer('y',
                  required: true, description: 'Vertical center, 0 to 10'),
              ToolParam.integer('height',
                  required: true, description: 'Height, 1 to 11'),
            ]);
  @override
  Map<String, dynamic> toJsonSchema() {
    final schema = super.toJsonSchema();
    final properties = schema['properties'];
    for (final item in {'x': 43, 'y': 10, 'height': 11}.entries) {
      properties[item.key]['minimum'] = item.key == 'height' ? 1 : 0;
      properties[item.key]['maximum'] = item.value;
    }
    return schema;
  }
}

final spriteTools = [DrawSprite()];

Future<LlamaEngine> loadModel(String path) =>
    LlamaEngine.load(LlamaModel(ModelSource.path(path)),
        params: const ModelParams(
            device: ComputeDevice.cpu,
            contextSize: 4096,
            numberOfThreads: 4,
            numberOfThreadsBatch: 4,
            batchSize: 256,
            microBatchSize: 128));

Future<ClipartReply> generate(
    LlamaEngine engine, List<LlamaChatMessage> messages) async {
  final r = await engine.complete(messages,
      tools: spriteTools,
      parallelToolCalls: false,
      enableThinking: messages.length == 2,
      params: GenerationParams(
          maxTokens: 512,
          temp: 0,
          penalty: messages.length == 2 ? 1 : 1.12,
          thinkingBudget: messages.length == 2
              ? const ThinkingBudget(maxTokens: 192)
              : null));
  return clipartReply(r);
}

class _Request extends ClipartPrompt {
  _Request(super.text, super.grid);
  _Request.next(super.previous, super.batch) : super.next();
  @override
  String get system => instruction;
}

typedef _Placement = ({
  String subject,
  int left,
  int right,
  int top,
  int bottom
});

class _Artist {
  _Artist(this.process)
      : responses = StreamIterator(process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
    process.stderr.listen(stderr.add);
  }

  final Process process;
  final StreamIterator<String> responses;

  Future<Map<String, dynamic>> render(Object request) async {
    process.stdin.writeln(jsonEncode(request));
    await process.stdin.flush();
    if (!await responses.moveNext()) throw StateError('Pixy worker closed');
    final reply = jsonDecode(responses.current) as Map<String, dynamic>;
    if (reply['error'] != null) throw FormatException(reply['error'] as String);
    return reply;
  }

  Future<void> close() async {
    await process.stdin.close();
    await responses.cancel();
    process.kill();
    await process.exitCode;
  }
}

class _Tile {
  _Tile(Map<String, dynamic> json)
      : left = json['left'] as int,
        top = json['top'] as int,
        rows = (json['rows'] as List).cast<String>();

  final int left, top;
  final List<String> rows;

  Iterable<List<int>> get points sync* {
    for (var row = 0; row < rows.length; row++) {
      for (var col = 0; col < rows[row].length; col++) {
        if (rows[row][col] == '#') yield [left + col, top + row];
      }
    }
  }

  _Placement bounds(String subject) => (
        subject: subject,
        left: left,
        right: left + rows.first.length - 1,
        top: top,
        bottom: top + rows.length - 1
      );
}

void _logScene(DrawBadgeProvider editor, Map<String, Object> record) {
  final grid = [
    for (final row in editor.getDrawViewGrid())
      row.map((p) => p ? '#' : '.').join()
  ];
  stdout.writeln('SCENE ${jsonEncode({...record, "grid": grid})}');
  if (Platform.environment.containsKey('PIXY_PROMPT')) {
    for (final line in grid) {
      stdout.writeln('│${line.replaceAll(".", " ").replaceAll("#", "█")}│');
    }
  }
}

Future<List<_Placement>> _runPlan(
    LlamaEngine engine, _Artist artist, String prompt) async {
  final editor = DrawBadgeProvider();
  final timer = Stopwatch()..start();
  final record = <String, Object>{'prompt': prompt, 'finished': false};
  try {
    final plan = await planScene(engine, prompt);
    record['planMs'] = timer.elapsedMilliseconds;
    record['commands'] = plan;
    final result = await artist.render(plan);
    record.addAll(result.cast<String, Object>());
    final tiles = (result['placed'] as List)
        .cast<Map<String, dynamic>>()
        .map(_Tile.new)
        .toList();
    expect(tiles, hasLength(plan.length));
    // Apply the entire validated scene as one editor preview.
    final points = tiles.expand((tile) => tile.points).toList();
    expect(editor.previewTool('add_pixels', points), isTrue);
    record['finished'] = true;
    return [
      for (var i = 0; i < plan.length; i++)
        tiles[i].bounds(plan[i]['subject'] as String)
    ];
  } finally {
    record['ms'] = timer.elapsedMilliseconds;
    _logScene(editor, record);
    editor.dispose();
  }
}

Future<List<_Placement>> _runLoop(
    LlamaEngine engine, _Artist artist, String prompt) async {
  final editor = DrawBadgeProvider();
  final timer = Stopwatch()..start();
  var request = _Request(prompt, editor.getDrawViewGrid());
  var repeats = 0;
  var finished = false;
  final commands = <Map<String, dynamic>>[];
  final placements = <_Placement>[];
  try {
    for (var step = 1; step <= 8; step++) {
      final messages = await clipartMessages(request, (chat) async {
        final template = await engine.chatTemplate(chat,
            tools: spriteTools,
            parallelToolCalls: false,
            enableThinking: chat.length == 2);
        return template.tokenCount ??
            (await engine.tokenize(template.prompt)).length;
      });
      final response = await generate(engine, messages);
      if (response.calls.isEmpty) {
        finished = true;
        break;
      }
      final call = response.calls.single;
      commands.add(call.arguments);
      final previous = ClipartPrompt.canvas(editor.getDrawViewGrid());
      String report;
      try {
        if (call.name != 'draw_sprite') {
          throw const FormatException('Unknown tool');
        }
        final tile = _Tile(await artist.render(call.arguments));
        if (!editor.previewTool('add_pixels', tile.points.toList())) {
          report = 'No change. This sprite is already visible.';
        } else {
          final placed = tile.bounds(call.arguments['subject'] as String);
          placements.add(placed);
          report =
              'Drew ${placed.subject} at x=${placed.left}..${placed.right}, y=${placed.top}..${placed.bottom}.';
        }
      } on FormatException catch (e) {
        report = 'Tool failed. ${e.message}';
      }
      final canvas = ClipartPrompt.canvas(editor.getDrawViewGrid());
      stdout.writeln('CALL ${jsonEncode(call.arguments)} $report');
      repeats = canvas == previous ? repeats + 1 : 0;
      if (repeats >= 2) break;
      request = _Request.next(request, (
        description: response.text,
        calls: [(id: 'sprite_$step', call: call, result: '$report\n$canvas')]
      ));
    }
    expect(editor.hasPendingPreview, isTrue,
        reason: 'The model must paint a sprite.');
    expect(finished, isTrue, reason: 'The model must stop on its own.');
    return placements;
  } finally {
    _logScene(editor, {
      'prompt': prompt,
      'commands': commands,
      'finished': finished,
      'ms': timer.elapsedMilliseconds,
    });
    editor.dispose();
  }
}

// Exercise the app path while allowing the GGUF and Pixy files to reside in
// different directories on the desktop. Observe the actual plan and tiles.
class _NativeRenderer extends PixyRenderer {
  _NativeRenderer() : super(library: Platform.environment['PIXY_ORT']!);
  late List<Sprite> sprites;
  late List<Tile> tiles;
  @override
  Future<List<Tile>> render(
      String directory, List<Sprite> plan, List<List<bool>> canvas) async {
    sprites = plan;
    tiles = await super.render(Platform.environment['PIXY_DIR']!, plan, canvas);
    return tiles;
  }
}

Future<List<_Placement>> _runNative(LocalClipartInference inference,
    _NativeRenderer renderer, String prompt) async {
  final editor = DrawBadgeProvider();
  final timer = Stopwatch()..start();
  var responses = 0;
  try {
    final events = ClipartAgent().draw(prompt, snapshot: editor.getDrawViewGrid,
        generate: (request) {
      responses++;
      return inference.generate(
          Platform.environment['CLIPART_MODEL']!, request);
    });
    final delta = await events.single;
    expect(responses, 1);
    expect(editor.applyPreviewDelta(delta), isTrue);
    final preview = editor.getDrawViewGrid();
    final elapsed = timer.elapsedMilliseconds;
    editor.commitGridUpdate();
    expect(editor.getDrawViewGrid(), preview);
    expect(editor.canUndo, isTrue);
    final plan = renderer.sprites;
    final tiles = renderer.tiles;
    expect(tiles, hasLength(plan.length));
    _logScene(editor, {
      'prompt': prompt,
      'finished': true,
      'ms': elapsed,
      'commands': [
        for (final p in plan)
          {
            'subject': p.subject,
            'x': p.x,
            'y': p.y,
            'height': p.height,
          }
      ],
      'bounds': [
        for (final tile in tiles) [tile.left, tile.top, tile.width, tile.height]
      ],
    });
    return [
      for (var i = 0; i < tiles.length; i++)
        (
          subject: plan[i].subject,
          left: tiles[i].left,
          right: tiles[i].end - 1,
          top: tiles[i].top,
          bottom: tiles[i].top + tiles[i].height - 1
        )
    ];
  } finally {
    editor.dispose();
  }
}

void main() {
  final native = Platform.environment['PIXY_NATIVE'] == '1';
  late LocalClipartInference inference;
  late _NativeRenderer renderer;
  late LlamaEngine engine;
  late _Artist artist;
  setUpAll(() async {
    final path = Platform.environment['CLIPART_MODEL'];
    if (path == null || Platform.environment['PIXY_DIR'] == null) {
      fail('Set CLIPART_MODEL and PIXY_DIR.');
    }
    if (native) {
      if (Platform.environment['PIXY_ORT'] == null) fail('Set PIXY_ORT.');
      renderer = _NativeRenderer();
      inference = LocalClipartInference(renderer: renderer);
      addTearDown(inference.dispose);
      return;
    }
    engine = await loadModel(path);
    addTearDown(engine.dispose);
    artist = _Artist(await Process.start(
        Platform.environment['PIXY_PYTHON'] ?? 'python3',
        ['-B', 'test_integration/pixy/pixy.py', '--serve']));
    addTearDown(artist.close);
  });
  Future<List<_Placement>> runScene(String prompt) {
    if (native) return _runNative(inference, renderer, prompt);
    final run = Platform.environment['PIXY_LOOP'] == '1' ? _runLoop : _runPlan;
    return run(engine, artist, prompt);
  }

  final custom = Platform.environment['PIXY_PROMPT'];
  if (custom != null) {
    test(custom, () async {
      await runScene(custom);
    }, timeout: const Timeout(Duration(minutes: 2)));
    return;
  }
  // Expectations only inspect completed drawings. No object list is given to the model.
  const cat = 'A cat at x=6, y=5, 9 pixels tall';
  const key = 'A key at x=32, y=4, 7 pixels tall';
  final cases = {
    'Rocket': ['rocket'],
    'House': ['house'],
    'A sailing boat with the sun on the left and birds on the right': [
      'sun',
      'boat',
      'bird'
    ],
    cat: ['cat'],
    'Ein Fisch rechts und ein Herz links': ['heart', 'fish'],
    if (Platform.environment['PIXY_EXTRA'] == '1') ...{
      'A lighthouse': ['lighthouse'],
      'A moon on the right and a star on the left': ['star', 'moon'],
      'Two apples': ['apple', 'apple'],
      'Links eine Blume, in der Mitte eine Katze, rechts ein Baum': [
        'flower',
        'cat',
        'tree'
      ],
      key: ['key'],
      'Four fish in a row': ['fish', 'fish', 'fish', 'fish'],
    },
  };
  for (final entry in cases.entries) {
    test(entry.key, () async {
      final placed = await runScene(entry.key);
      placed.sort((a, b) => a.left.compareTo(b.left));
      expect(placed, hasLength(entry.value.length));
      for (var i = 0; i < placed.length; i++) {
        expect(placed[i].subject.toLowerCase(), contains(entry.value[i]));
        if (i > 0) {
          expect(placed[i - 1].right, lessThan(placed[i].left),
              reason: 'Sprites should not overlap.');
        }
      }
      if (entry.key == cat || entry.key == key) {
        final p = placed.single;
        final (x, y, height) = entry.key == cat ? (6, 5, 9) : (32, 4, 7);
        expect(p.left + (p.right - p.left + 1) ~/ 2, x);
        expect(p.top + (p.bottom - p.top + 1) ~/ 2, y);
        expect(p.bottom - p.top + 1, height);
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
