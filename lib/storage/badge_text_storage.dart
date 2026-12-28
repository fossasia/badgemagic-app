import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/file_storage.dart';

/// A utility class to store and retrieve the original text of badges
class BadgeTextStorage {
  static const originalTextKey = 'originalText';
  static Future<void>? _pending;

  /// Save the original text for a badge
  static Future<void> saveOriginalText(
      String badgeFilename, String originalText) {
    return _update((texts) {
      texts[badgeFilename] = originalText;
      return true;
    });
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

  /// Move the original text mapping from oldFilename to newFilename
  static Future<void> moveOriginalText(String oldFilename, String newFilename) {
    return _update((texts) {
      final text = texts.remove(oldFilename);
      if (text == null) return false;
      texts[newFilename] = text;
      return true;
    });
  }

  /// Delete the original text for a badge
  static Future<void> deleteOriginalText(String badgeFilename) {
    return _update((texts) => texts.remove(badgeFilename) != null);
  }

  static Future<Map<String, Object?>> _getTextStorage() async {
    final file =
        File(await FileStorage.filePath(FileStorage.badgeTextFilename));
    if (!await file.exists()) return {};

    // A read error must not turn the next save into an empty replacement.
    final content = await file.readAsString();
    if (content.isEmpty) return {};
    // Validate only the requested value and preserve unrelated entries on save.
    return jsonDecode(content) as Map<String, Object?>;
  }

  // All badges share one file. Serialize the entire read-modify-write operation.
  static Future<void> _update(
      bool Function(Map<String, Object?>) change) async {
    final previous = _pending;
    final done = Completer<void>();
    _pending = done.future;
    if (previous != null) await previous;
    try {
      final texts = await _getTextStorage();
      if (change(texts)) {
        await FileStorage.write(
            FileStorage.badgeTextFilename, jsonEncode(texts),
            overwrite: true);
      }
    } finally {
      if (_pending == done.future) _pending = null;
      done.complete();
    }
  }
}
