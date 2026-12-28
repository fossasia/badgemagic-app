import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/data_to_bytearray_converter.dart';
import 'package:badgemagic/others/file_storage.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';

/// Badge operations run inside one FileStorage transaction, including checks
/// for collisions with names in the separate legacy text index.
class BadgeStorage {
  // Older files store one message at the top level. Only wrap actual
  // messages, leaving unrelated JSON (such as the text index) out of the list.
  static Map<String, dynamic> normalizeBadge(Map<String, dynamic> json) {
    if (json.containsKey('messages') || json['text'] is! List) return json;
    return {
      'messages': [
        {
          ...json,
          'speed': json['speed'] ?? '0x70',
          'mode': json['mode'] ?? '0x00'
        },
      ],
    };
  }

  static void validate(Map<String, dynamic> badge) {
    final data = Data.fromJson(badge);
    if (data.messages.length > DataToByteArrayConverter.maxMessages) {
      throw const FormatException('Too many badge messages');
    }
    for (final (i, message) in data.messages.indexed) {
      final hex = message.text.join();
      final invert = badge['messages'][i]['invert'];
      if ((invert != null && invert is! bool) ||
          hex.length.isOdd ||
          (hex.isNotEmpty && !isValidHex(hex))) {
        throw const FormatException('Invalid badge message');
      }
    }
  }

  static Future<String> importName(String baseName) async {
    if (!FileStorage.isValidBadgeName(baseName)) {
      throw const FormatException('Invalid badge name');
    }
    final names = (await FileStorage.jsonNames())
        .map((name) => name.trim().toLowerCase())
        .toSet();
    var name = baseName;
    var counter = 1;
    while (names.contains(name.toLowerCase()) ||
        (await BadgeTextStorage.getOriginalText('$name.json')).isNotEmpty) {
      name = '$baseName (${counter++})';
    }
    return '$name.json';
  }

  static Future<Map<String, dynamic>> read(String filename) async {
    final file = File(await FileStorage.filePath(filename));
    final badge = normalizeBadge(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>);
    Data.fromJson(badge);
    return badge;
  }

  static Future<void> save(FileStorage storage, String name,
      Map<String, dynamic> badge, String originalText, bool overwrite) async {
    if (!FileStorage.isValidBadgeName(name, existing: overwrite)) {
      throw const FormatException('Invalid badge name');
    }
    final filename = '$name.json';
    if (overwrite) {
      final existing = await read(filename);
      // The editor only rebuilds fields of the first message.
      final messages = existing['messages'] as List;
      messages[0] = {
        ...messages.first as Map<String, dynamic>,
        ...badge['messages'][0] as Map<String, dynamic>
      };
      existing.remove('originalText');
      existing.remove('customCliparts');
      badge.addAll({...existing, ...badge, 'messages': messages});
    } else if (await FileStorage.matchingBadgeName(name) != null) {
      throw FileSystemException('Badge already exists', filename);
    }
    validate(badge);
    final changes = {filename: jsonEncode(badge)};
    try {
      changes.addAll(
          await BadgeTextStorage.changesFor(filename, text: originalText));
    } on FormatException {
      // A self-contained badge can be saved without replacing a damaged index.
      if (badge[BadgeTextStorage.originalTextKey] != originalText ||
          originalText.trim().isEmpty) {
        rethrow;
      }
    }
    await storage.commit(changes, create: {if (!overwrite) filename});
  }

  static Future<void> rename(
      FileStorage storage, String from, String to) async {
    if (from == '$to.json' ||
        from.toLowerCase() == FileStorage.badgeTextFilename ||
        !FileStorage.isValidBadgeName(to) ||
        await FileStorage.matchingBadgeName(to, excluding: from) != null) {
      throw const FormatException('Invalid or occupied badge name');
    }
    final target = '$to.json';
    final source = File(await FileStorage.filePath(from));
    await storage.commit({
      target: await source.readAsString(),
      ...await BadgeTextStorage.changesFor(from, renameTo: target),
      from: null,
    }, create: {
      target
    });
  }
}
