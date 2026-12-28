import 'package:badgemagic/storage/badge_storage.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';
import 'package:badgemagic/others/file_storage.dart';
import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/providers/badge_message_provider.dart'
    show modeValueMap;

/// Helper class for loading and parsing badge data and original text from disk.
/// This class centralizes logic-heavy operations for badge editing, keeping UI code clean and testable.
class BadgeLoaderHelper {
  /// Loads badge data and original text from disk for editing.
  ///
  /// [badgeFilename] is the filename of the badge JSON (with or without .json extension).
  /// Returns a tuple: (badgeText, Data object, savedData Map).
  /// Throws if the badge file is not found or cannot be parsed.
  static Future<(String, Data, Map<String, dynamic>?)> loadBadgeDataAndText(
          String badgeFilename) =>
      FileStorage.transaction((_) async {
        final filename = badgeFilename.endsWith('.json')
            ? badgeFilename
            : '$badgeFilename.json';
        final badge = await BadgeStorage.read(filename);
        final text = await BadgeTextStorage.getOriginalText(filename);
        return (text.isEmpty ? 'Hello' : text, Data.fromJson(badge), badge);
      });

  /// Parses the animation mode value from a badge message's mode field.
  ///
  /// Accepts either an int or an enum-like string (e.g., 'BadgeMode.left').
  /// Returns the integer mode value for use with animationMap.
  ///
  /// This logic is centralized here to allow easy extension if new modes are added.
  static int parseAnimationMode(dynamic mode) {
    if (mode is int) {
      return mode;
    }
    for (final entry in modeValueMap.entries) {
      if (entry.value == mode) {
        return entry.key;
      }
    }
    final modeString = mode.toString();
    final asInt = int.tryParse(modeString);
    if (asInt != null) {
      return asInt;
    }
    final name = modeString.contains('.')
        ? modeString.split('.').last.toLowerCase()
        : modeString.toLowerCase();
    for (final entry in modeValueMap.entries) {
      if (entry.value.name == name) {
        return entry.key;
      }
    }
    return 0;
  }
}
