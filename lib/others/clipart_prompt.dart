import 'package:badgemagic/others/clipart_drawing_tools.dart';
import 'package:badgemagic/others/clipart_layout.dart';

abstract interface class ClipartInference {
  Future<ClipartReply> generate(String modelPath, ClipartPrompt request);
  Future<void> dispose();
}

/// Keep the original arguments so a rejected call can be replayed with its error.
typedef ClipartCall = ({String name, Map<String, dynamic> arguments});

/// A completed scene is applied atomically. Pixel edits use native calls.
class ClipartReply {
  const ClipartReply(this.text, {this.calls = const []}) : scene = null;
  ClipartReply.scene(Set<ClipartPixel> points)
      : scene = Set.unmodifiable(points),
        text = '',
        calls = const [];

  final String text;
  final List<ClipartCall> calls;
  final Set<ClipartPixel>? scene;
}

/// One complete assistant call and its result, including validation failures.
typedef ClipartExchange = ({
  String id,
  ClipartCall call,
  String result,
});

/// One assistant response and the outcome recorded for this turn.
typedef ClipartBatch = ({String description, List<ClipartExchange> calls});

/// One user message, its executed calls and an optional final assistant reply.
class ClipartTurn {
  ClipartTurn(this.user, {List<ClipartBatch> batches = const [], this.finish})
      : batches = List.unmodifiable(batches);

  final String user;
  final List<ClipartBatch> batches;
  final String? finish;
}

/// Builds one model request from the visible canvas and recent drawing history.
class ClipartPrompt {
  ClipartPrompt(this.text, this.grid,
      {this.recent = const [], this.pixelTools = false})
      : turn = ClipartTurn('Current request: $text\n${canvas(grid)}');

  ClipartPrompt.next(ClipartPrompt previous, ClipartBatch batch)
      : text = previous.text,
        grid = previous.grid,
        pixelTools = previous.pixelTools,
        recent = previous.recent,
        turn = ClipartTurn(previous.user,
            batches: [...previous.turn.batches, batch]);

  final String text;
  final List<List<bool>> grid;
  final bool pixelTools;
  final List<ClipartTurn> recent;
  final ClipartTurn turn;
  String get user => turn.user;

  String get system =>
      'Draw on a 44x11 LED badge using tools. # lit, . off. x=0..43 across and y=0..10 down. '
      'Use explicit coordinates exactly. For freehand art, first describe what you want to paint in one short sentence. '
      'Make the subject recognizable with few strokes. Each [x1,y1,x2,y2] segment draws all pixels between the endpoints. '
      'Preserve unrelated work. You can make multiple tool calls. '
      'Inspect the updated canvas, fix errors, and reply only Done when finished.';

  static String canvas(List<List<bool>> grid) {
    if (!grid.any((row) => row.contains(true))) {
      return 'Empty canvas. Lit pixels: none';
    }
    final canvas = StringBuffer('Current canvas:\n'
        '   00000000001111111111222222222233333333334444\n'
        '   01234567890123456789012345678901234567890123\n');
    final lit = <String>[];
    for (var y = 0; y < grid.length; y++) {
      final row = grid[y].map((on) => on ? '#' : '.').join();
      canvas.writeln("${y.toString().padLeft(2, '0')} $row");
      final ranges = RegExp('#+').allMatches(row).map((run) =>
          run.end == run.start + 1
              ? '${run.start}'
              : '${run.start}..${run.end - 1}');
      if (ranges.isNotEmpty) lit.add('y=$y x=${ranges.join(',')}');
    }
    // Keep the full ASCII image but skip a long, redundant list on dense art.
    final summary = lit.join('; ');
    if (summary.length <= 320) canvas.writeln('Lit pixels: $summary');
    canvas.writeln(ClipartLayout(grid).description);
    return canvas.toString();
  }
}
