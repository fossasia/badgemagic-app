import 'package:badgemagic/others/clipart_drawing_tools.dart';
import 'package:badgemagic/others/clipart_prompt.dart';

/// One editor session. Only Keep adds context for subsequent requests.
class ClipartAgent {
  // Bound even a model that keeps changing the grid without ever stopping.
  static const _maxSteps = 48;
  final _recent = <ClipartTurn>[];
  ClipartTurn? _preview;
  String? _lastKept;
  int _callId = 0;

  bool get hasPartialPreview => _preview != null && _preview!.finish == null;

  void remember(List<List<bool>> grid) {
    final turn = _preview;
    if (turn == null) return;
    _preview = null;
    _lastKept = _canvasKey(grid);
    _recent.add(turn);
    if (_recent.length > 2) _recent.removeAt(0);
  }

  /// Each event toggles a set of LEDs. Wait for the editor to apply it before
  /// resolving another call, including calls from the same model response.
  Stream<Set<ClipartPixel>> draw(
    String text, {
    bool pixelTools = false,
    void Function(String message)? trace,
    void Function(FormatException error, StackTrace stack)? onToolError,
    required List<List<bool>> Function() snapshot,
    required Future<ClipartReply> Function(ClipartPrompt) generate,
  }) async* {
    _preview = null;
    var grid = snapshot();
    final initial = _canvasKey(grid);
    if (initial != _lastKept) _recent.clear();

    var prompt = ClipartPrompt(text, grid,
        recent: List.unmodifiable(_recent), pixelTools: pixelTools);
    final seen = {initial};
    var stalled = 0;
    for (var step = 1; step <= _maxSteps; step++) {
      trace?.call('step=$step generate');
      final reply = await generate(prompt);
      final scene = reply.scene;
      if (scene != null) {
        final additions = ClipartDrawingTools(grid).resolve('add_pixels', [
          for (final p in scene) [p.x, p.y]
        ]);
        if (additions.isNotEmpty) {
          yield additions;
          _preview = ClipartTurn(prompt.user, finish: 'Scene drawn.');
        }
        trace?.call('step=$step stop=scene changed=${additions.length}');
        return;
      }
      if (reply.calls.isEmpty) {
        if (_preview != null) {
          _preview = ClipartTurn(prompt.user,
              batches: prompt.turn.batches, finish: reply.text);
        }
        trace?.call('step=$step stop=finish');
        return;
      }

      final exchanges = <ClipartExchange>[];
      for (final call in reply.calls) {
        String result;
        try {
          if (call.arguments.length != 1 ||
              !call.arguments.containsKey('args')) {
            throw const FormatException('Expected only the args parameter');
          }
          final changes = ClipartDrawingTools(grid)
              .resolve(call.name, call.arguments['args']);
          final adding = call.name.startsWith('add_');
          final count = changes.length;
          trace?.call('step=$step changed=$count ${call.name}');
          if (changes.isNotEmpty) {
            // A timeout mid-stroke must not keep stale history.
            _preview = null;
            yield changes;
            grid = snapshot();
            if (changes.any((p) => grid[p.y][p.x] != adding)) {
              throw StateError('Editor did not apply the drawing command');
            }
          }
          result =
              '${adding ? "Added" : "Erased"} $count pixel${count == 1 ? "" : "s"}.';
          if (changes.isEmpty) {
            result += adding
                ? ' All requested pixels are already lit (#).'
                : ' All requested pixels are already off (.).';
          }
        } on FormatException catch (error, stack) {
          onToolError?.call(error, stack);
          result = 'Tool failed. ${error.message}. Correct the call.';
        }
        exchanges.add((id: 'paint_${++_callId}', call: call, result: result));
      }

      // Judge the whole response. A redundant call may precede a useful one,
      // and alternating add/erase commands can revisit the same canvas.
      final key = _canvasKey(grid);
      stalled = seen.add(key) ? 0 : stalled + 1;
      final last = exchanges.removeLast();
      final result = StringBuffer(last.result);
      if (stalled > 0) {
        result.write(' Do not repeat this edit. Add unlit (.) pixels, '
            'erase lit (#) pixels, or finish without a tool call.');
      }
      result.write('\n${ClipartPrompt.canvas(grid)}');
      if (stalled > 0) {
        result.write('\nChoose your next action. Use a tool to change the '
            'picture or answer Done. No explanation.');
      }
      exchanges.add((
        id: last.id,
        call: last.call,
        result: result.toString(),
      ));
      prompt = ClipartPrompt.next(prompt,
          (description: reply.text, calls: List.unmodifiable(exchanges)));
      _preview = key == initial ? null : prompt.turn;

      if (stalled >= 2) {
        trace?.call('step=$step stop=no_progress');
        return;
      }
      if (stalled > 0) trace?.call('step=$step retry=no_progress');
    }
    trace?.call('stop=step_limit');
  }

  static String _canvasKey(List<List<bool>> grid) =>
      grid.expand((row) => row).map((pixel) => pixel ? '#' : '.').join();
}
