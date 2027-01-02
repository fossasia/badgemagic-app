import 'dart:isolate';

import 'layout.dart';
import 'model.dart';

/// Native sessions belong to a worker isolate. Cancellation is cooperative
/// so the worker can finish its current native call and release both arenas.
class PixyRenderer {
  PixyRenderer({this.library = 'libonnxruntime.so'});
  final String library;
  SendPort? _stop;
  bool _closed = false;

  Future<List<Tile>> render(
      String directory, List<Sprite> plan, List<List<bool>> canvas) async {
    if (_closed) throw StateError('Editor closed');
    final ready = ReceivePort();
    ready.listen((port) {
      _stop = port as SendPort;
      if (_closed) _stop!.send(null);
    });
    try {
      final result =
          await _launch(directory, library, plan, canvas, ready.sendPort);
      if (_closed) throw StateError('Request cancelled');
      return result;
    } finally {
      ready.close();
      _stop = null;
    }
  }

  void close() {
    _closed = true;
    _stop?.send(null);
  }
}

// Keep the closure free of the editor, engine and native handles.
Future<List<Tile>> _launch(String directory, String library, List<Sprite> plan,
        List<List<bool>> canvas, SendPort ready) =>
    Isolate.run(() async {
      final stop = ReceivePort();
      var cancelled = false;
      stop.listen((_) => cancelled = true);
      ready.send(stop.sendPort);
      Future<void> checkpoint() async {
        await Future<void>.delayed(Duration.zero);
        if (cancelled) throw StateError('Request cancelled');
      }

      try {
        final model = PixyModel(directory, library, checkpoint);
        final images = await model.generate(plan.map((item) => item.subject));
        await checkpoint();
        return layoutSprites(plan, images, canvas);
      } finally {
        stop.close();
      }
    }, debugName: 'Pixy');
