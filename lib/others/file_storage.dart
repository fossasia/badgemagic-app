import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class FileStorage {
  static const Uuid _uuid = Uuid();
  static const badgeTextFilename = 'badge_original_texts.json';
  static const badgeClipartPrefix = 'data_badge-';

  static final _unsafeCharacters = RegExp(r'[/\\\x00-\x1f]');

  static bool isValidBadgeName(String name) {
    final trimmed = name.trim();
    return trimmed.isNotEmpty &&
        trimmed != '.' &&
        trimmed != '..' &&
        !name.contains(_unsafeCharacters) &&
        '${trimmed.toLowerCase()}.json' != badgeTextFilename;
  }

  static Future<Set<String>> jsonNames() async {
    final directory = await getApplicationDocumentsDirectory();
    return directory
        .list(followLinks: false)
        .map((entry) => entry.uri.pathSegments.last)
        .where((filename) => filename.toLowerCase().endsWith('.json'))
        .map((filename) => filename.substring(0, filename.length - 5))
        .toSet();
  }

  /// Keep the spelling of an existing name when confirming an overwrite.
  static Future<String?> matchingBadgeName(String name,
      {String? excluding}) async {
    final names = await jsonNames();
    if (names.contains(name) && '$name.json' != excluding) return name;
    final key = name.trim().toLowerCase();
    return names
        .where((base) =>
            '$base.json' != excluding && base.trim().toLowerCase() == key)
        .firstOrNull;
  }

  static Future<String> filePath(String filename) async {
    if (filename.contains(_unsafeCharacters) ||
        filename == '.' ||
        filename == '..') {
      throw const FormatException('Invalid filename');
    }
    final directory = await getApplicationDocumentsDirectory();
    return '${directory.path}/$filename';
  }

  static Future<File> write(String filename, String data,
      {bool overwrite = false}) async {
    final target = File(await filePath(filename));
    // Stage alongside the target so a failed write cannot truncate it.
    final temp = File('${target.parent.path}/.${_uuid.v4()}.tmp');
    var reserved = false;
    try {
      await temp.writeAsString(data, flush: true);
      if (!overwrite) {
        await target.create(exclusive: true);
        reserved = true;
      }
      return await temp.rename(target.path);
    } catch (_) {
      if (reserved) await target.delete();
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  static String generateUniqueFilename({bool fromBadge = false}) {
    final String uniqueId = _uuid.v4();
    final String timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final prefix = fromBadge ? badgeClipartPrefix : 'data_';
    return '$prefix${timestamp}_$uniqueId.json';
  }
}
