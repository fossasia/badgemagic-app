import 'package:flutter/widgets.dart';

/// Restores the home draft after temporarily using its controller in an editor.
Future<T> preserveTextEditingValue<T>(
  TextEditingController controller,
  Future<T> Function() action,
) async {
  final value = controller.value;
  try {
    return await action();
  } finally {
    controller.value = value;
  }
}
