import 'package:badgemagic/models/badge_brightness.dart';
import 'package:badgemagic/others/app_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stores the display brightness that is sent to the badge with every
/// transfer.
class BadgeBrightnessStorage {
  static const String _brightnessKey = 'badge_brightness';

  /// Returns the saved brightness, or [BadgeBrightness.full] if none is saved
  /// or if it cannot be read, so that a transfer is never blocked by it.
  static Future<BadgeBrightness> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return BadgeBrightness.fromName(prefs.getString(_brightnessKey));
    } catch (e) {
      logger.w('Could not read the badge brightness: $e');
      return BadgeBrightness.full;
    }
  }

  /// Saves [brightness] for future transfers.
  ///
  /// Throws if it could not be saved.
  static Future<void> save(BadgeBrightness brightness) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_brightnessKey, brightness.name)) {
      throw Exception('Could not save the badge brightness');
    }
  }
}
