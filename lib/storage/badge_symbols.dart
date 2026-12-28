import 'dart:convert';
import 'dart:typed_data';

import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/others/file_storage.dart';
import 'package:badgemagic/others/image_utils.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/storage/badge_storage.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';

/// Translate between portable symbol pixels and the current device's IDs.
class BadgeSymbols {
  static const _customCliparts = 'customCliparts';
  static const maxRows = 11;
  static const maxColumns = 44;
  static const maxSymbols = 256;

  final InlineImageProvider imageCacheProvider;
  final ImageUtils imageUtils;
  final int Function(Uint8List, Object) cacheImage;

  BadgeSymbols(this.imageCacheProvider, this.imageUtils, this.cacheImage);

  void embed(Map<String, dynamic> badge, String text) {
    badge[BadgeTextStorage.originalTextKey] = text;
    final cliparts = usedCliparts(text);
    if (cliparts.isNotEmpty) {
      badge[_customCliparts] = cliparts;
      _embeddedCliparts(badge);
    }
  }

  static List<List<int>>? parseClipart(dynamic data) {
    if (data is! List ||
        data.isEmpty ||
        data.length > maxRows ||
        data.first is! List) {
      return null;
    }
    final width = (data.first as List).length;
    if (width == 0 || width > maxColumns) return null;
    final rows = <List<int>>[];
    for (final row in data) {
      if (row is! List ||
          row.length != width ||
          row.any((p) => p is! int || (p != 0 && p != 1))) {
        return null;
      }
      rows.add(List<int>.from(row));
    }
    return rows;
  }

  Map<String, List<List<int>>> usedCliparts(String text) {
    final used = <String, List<List<int>>>{};
    for (final match
        in InlineImageProvider.placeholderPattern.allMatches(text)) {
      final index = int.tryParse(match[1]!);
      if (index == null) continue;
      final key = imageCacheProvider.imageKeyForIndex(index);
      if (key is! List) continue; // Built-in symbols already ship with the app.
      final pixels = imageCacheProvider.clipartPixels(key);
      if (pixels != null) used[match[0]!] = pixels;
    }
    return used;
  }

  // IDs depend on cache order. Resolve the saved pixels on each edit without
  // changing the portable badge or rewriting any files.
  Future<String> editableBadgeText(
      String? filename, Map<String, dynamic> badge) async {
    final text = await BadgeTextStorage.getOriginalText(filename, badge: badge);
    if (!text.contains('<<')) return text;
    if (badge[BadgeTextStorage.originalTextKey] != text) {
      // A legacy ID can be reused after a deletion. Only trust personal
      // symbols when they still reproduce the badge's saved bitmap.
      final current = usedCliparts(text);
      if (current.isNotEmpty) {
        final first = (badge['messages'] as List).first;
        final rendered =
            await Converters().messageTohex(text, first['invert'] == true);
        if (rendered.isNotEmpty &&
            rendered.join().toLowerCase() ==
                (first['text'] as List).join().toLowerCase()) {
          return text;
        }
      }
    }
    final embedded = badge[BadgeTextStorage.originalTextKey] == text
        ? _embeddedCliparts(badge)
        : <String, List<List<int>>>{};
    final local = <String, int>{
      if (embedded.isNotEmpty)
        for (final key in imageCacheProvider.imageCache.keys.whereType<List>())
          jsonEncode(imageCacheProvider.clipartPixels(key)): key[1],
    };
    final replacements = <String, String>{};
    for (final entry in embedded.entries) {
      final content = jsonEncode(entry.value);
      var index = local[content];
      if (index == null) {
        // Editing a badge must not recreate or overwrite a library file.
        final bytes = await imageUtils.convert2DListToUint8List(entry.value);
        index = cacheImage(bytes, entry.value);
        local[content] = index;
      }
      replacements[entry.key] = InlineImageProvider.placeholderFor(index);
    }
    return text.replaceAllMapped(InlineImageProvider.placeholderPattern,
        (match) {
      final token = match[0]!;
      final resolved = replacements[token];
      if (resolved != null) return resolved;
      // Only built-ins have integer keys. An unknown ID must never bind to
      // unrelated local pixels when this badge is edited and shared again.
      final index = int.tryParse(match[1]!);
      return imageCacheProvider.imageCache.containsKey(index) ? token : '?';
    });
  }

  static Map<String, List<List<int>>> _embeddedCliparts(
      Map<String, dynamic> badge) {
    final embedded = badge[_customCliparts];
    final text = badge[BadgeTextStorage.originalTextKey];
    if (embedded == null) return {};
    if (embedded is! Map || text is! String || embedded.length > maxSymbols) {
      throw const FormatException('Invalid badge clipart');
    }
    final tokens = InlineImageProvider.placeholderPattern
        .allMatches(text)
        .map((match) => match[0]!)
        .toSet();
    final used = <String, List<List<int>>>{};
    for (final entry in embedded.entries) {
      final pixels = parseClipart(entry.value);
      if (pixels == null) {
        throw const FormatException('Invalid badge clipart');
      }
      if (tokens.contains(entry.key)) used[entry.key] = pixels;
    }
    return used;
  }

  Future<void> importBadge(String baseName, Map<String, dynamic> badge,
      Future<void> Function() loadLibrary) async {
    BadgeStorage.validate(badge);
    final cliparts = _embeddedCliparts(badge);
    await FileStorage.transaction((storage) async {
      final name = await BadgeStorage.importName(baseName);
      if (cliparts.isNotEmpty &&
          !imageCacheProvider.isCacheInitialized &&
          imageCacheProvider.clipartsCache.isEmpty) {
        await loadLibrary();
      }
      final known =
          imageCacheProvider.clipartsCache.values.map(jsonEncode).toSet();
      final changes = <String, String>{};
      final images = <String, (List<List<int>>, Uint8List)>{};
      for (final pixels in cliparts.values) {
        final content = jsonEncode(pixels);
        if (!known.add(content)) continue;
        final filename = FileStorage.generateUniqueFilename(fromBadge: true);
        changes[filename] = content;
        images[filename] =
            (pixels, await imageUtils.convert2DListToUint8List(pixels));
      }
      changes[name] = jsonEncode(badge);
      await storage.commit(changes, create: changes.keys.toSet());
      for (final entry in images.entries) {
        imageCacheProvider.clipartsCache[entry.key] = entry.value.$1;
        cacheImage(entry.value.$2, entry.key);
      }
    });
  }
}
