import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/file_storage.dart';

/// The old library assigned IDs in modification order. Remember that ordering
/// on the first load and never recycle a deleted symbol's slot.
class ClipartIndex {
  static Future<Map<String, int>> assign(Iterable<String> names, int builtins,
      {String? deleted, bool loading = false}) async {
    final file = File(await FileStorage.filePath('.clipart-ids'));
    final slots = <String?>[];
    try {
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());
        if (data is! List) throw const FormatException('Invalid clipart index');
        // Reserve damaged slots so valid entries retain their original IDs.
        slots.addAll(data.map((name) => name is String ? name : null));
      }
    } on Exception catch (e) {
      if (!loading) rethrow;
      // Leave an unreadable index intact. Show the legacy order for now.
      logger.w('Could not read the clipart index: $e');
      return {for (final entry in names.indexed) entry.$2: builtins + entry.$1};
    }
    final ids = <String, int>{};
    var changed = false;
    for (var i = 0; i < slots.length; i++) {
      final name = slots[i];
      if (name == null) continue;
      if (name == deleted || i < builtins) {
        slots[i] = null;
        changed = true;
      } else {
        ids[name] = i;
      }
    }
    for (final name in names) {
      if (ids.containsKey(name)) continue;
      if (slots.length < builtins) slots.length = builtins;
      ids[name] = slots.length;
      slots.add(name);
      changed = true;
    }
    if (changed) {
      final temp = File('${file.path}.tmp');
      try {
        await temp.writeAsString(jsonEncode(slots), flush: true);
        await temp.rename(file.path);
      } on FileSystemException catch (e) {
        if (!loading) rethrow;
        // A read-only library should still be usable on startup.
        logger.w('Could not persist clipart IDs: $e');
      }
    }
    return ids;
  }
}
