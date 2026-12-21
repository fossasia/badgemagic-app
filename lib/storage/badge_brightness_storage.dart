import 'package:badgemagic/models/badge_brightness.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stores the display brightness that is sent to the badge with every
/// transfer.
class BadgeBrightnessStorage {
  static const String _brightnessKey = 'badge_brightness';

  /// Returns the saved brightness, or [BadgeBrightness.full] if none is saved.
  static Future<BadgeBrightness> load() async {
    final prefs = await SharedPreferences.getInstance();
    return BadgeBrightness.fromName(prefs.getString(_brightnessKey));
  }

  /// Saves [brightness] for future transfers.
  static Future<void> save(BadgeBrightness brightness) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_brightnessKey, brightness.name);
  }
}
