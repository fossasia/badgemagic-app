import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/others/file_storage.dart';

/// The old library assigned IDs in modification order. Remember that ordering
/// on the first load and never recycle a deleted symbol's slot.
class ClipartIndex {
  static Future<Map<String, int>> assign(Iterable<String> names, int builtins,
      {String? deleted}) async {
    final file = File(await FileStorage.filePath('.clipart-ids'));
    final slots = await file.exists()
        ? List<String?>.from(jsonDecode(await file.readAsString()) as List)
        : <String?>[];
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
      await temp.writeAsString(jsonEncode(slots), flush: true);
      await temp.rename(file.path);
    }
    return ids;
  }
}
