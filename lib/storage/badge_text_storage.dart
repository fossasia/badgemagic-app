import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/file_storage.dart';

/// A utility class to store and retrieve the original text of badges
class BadgeTextStorage {
  static const originalTextKey = 'originalText';

  /// Save the original text for a badge
  static Future<void> saveOriginalText(
      String badgeFilename, String originalText) {
    return FileStorage.transaction((storage) async =>
        storage.commit(await changesFor(badgeFilename, text: originalText)));
  }

  /// Prefer text that travels with the badge, then check the legacy local file.
  static Future<String> getOriginalText(String? badgeFilename,
      {Map<String, dynamic>? badge}) async {
    final embedded = badge?[originalTextKey];
    if (embedded is String && embedded.trim().isNotEmpty) return embedded;
    if (badgeFilename == null) return '';

    try {
      final text = (await _getTextStorage())[badgeFilename];
      return text is String ? text : '';
    } catch (e) {
      logger.e('Error getting original text: $e');
      return '';
    }
  }

  /// Prepare the text change without publishing it separately from the badge.
  static Future<Map<String, String>> changesFor(String filename,
      {String? text, String? renameTo}) async {
    final texts = await _getTextStorage();
    if (text != null) {
      texts[filename] = text;
    } else {
      final present = texts.containsKey(filename);
      final previous = texts.remove(filename);
      if (renameTo != null) {
        final stale = texts.containsKey(renameTo);
        texts.remove(renameTo);
        if (previous is String) texts[renameTo] = previous;
        if (!present && !stale) return {};
      } else if (!present) {
        return {};
      }
    }
    return {FileStorage.badgeTextFilename: jsonEncode(texts)};
  }

  static Future<void> moveOriginalText(
          String oldFilename, String newFilename) =>
      FileStorage.transaction((storage) async =>
          storage.commit(await changesFor(oldFilename, renameTo: newFilename)));

  static Future<void> deleteOriginalText(String filename) =>
      FileStorage.transaction(
          (storage) async => storage.commit(await changesFor(filename)));

  static Future<Map<String, Object?>> _getTextStorage() async {
    final file =
        File(await FileStorage.filePath(FileStorage.badgeTextFilename));
    if (!await file.exists()) return {};

    // A read error must not turn the next save into an empty replacement.
    final content = await file.readAsString();
    if (content.isEmpty) return {};
    // Validate only the requested value and preserve unrelated entries on save.
    final data = jsonDecode(content);
    if (data is! Map<String, Object?>) {
      throw const FormatException('Invalid text index');
    }
    return data;
  }
}
