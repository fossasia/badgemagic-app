import 'package:flutter/foundation.dart';

/// Filter Android logcat for [PaintModel]. Keep prompts and canvas data out
/// of the log. Only debug builds report validated drawing commands.
abstract final class ClipartLog {
  static void trace(String message) {
    if (kDebugMode) debugPrint('[PaintModel] $message');
  }

  static void error(String stage, Object error, [StackTrace? stack]) {
    // FormatException.toString() can include the entire rejected input.
    final message = error is FormatException ? error.message : error.toString();
    final detail = kDebugMode ? ' ${message.split('\n').first}' : '';
    debugPrint('[PaintModel] ERROR $stage ${error.runtimeType}$detail');
    if (kDebugMode && stack != null) {
      for (final line in stack.toString().split('\n').take(6)) {
        if (line.isNotEmpty) debugPrint('[PaintModel] $line');
      }
    }
  }
}
