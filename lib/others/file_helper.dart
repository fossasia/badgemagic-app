import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/clipart_image_processor.dart';
import 'package:badgemagic/storage/badge_storage.dart';
import 'package:badgemagic/storage/badge_symbols.dart';
import 'package:badgemagic/others/file_storage.dart';
import 'package:badgemagic/others/image_utils.dart';
import 'package:badgemagic/others/toast_utils.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class FileHelper {
  late final _symbols =
      BadgeSymbols(imageCacheProvider, imageUtils, _cacheInlineImage);

  final InlineImageProvider imageCacheProvider =
      GetIt.instance<InlineImageProvider>();
  ImageUtils imageUtils = ImageUtils();

  void addToCache(Uint8List imageData, String filename) {
    // Inline messages refer to the index in this key, so keep it on edits.
    final existing = imageCacheProvider.clipartKey(filename);
    if (existing != null) {
      imageCacheProvider.imageCache[existing] = imageData;
      imageCacheProvider.notify();
      return;
    }
    _cacheInlineImage(imageData, filename);
  }

  int _cacheInlineImage(Uint8List imageData, Object source) {
    int key;
    if (imageCacheProvider.availableKeys.isNotEmpty) {
      key = imageCacheProvider.availableKeys.first;
      imageCacheProvider.availableKeys.remove(key);
    } else {
      key = imageCacheProvider.imageCache.length;
      while (imageCacheProvider.imageKeyForIndex(key) != null) {
        key++;
      }
    }

    imageCacheProvider.imageCache[[source, key]] = imageData;
    imageCacheProvider.notify();
    return key;
  }

  Future<void> generateClipartCache() =>
      FileStorage.transaction((_) => _readCliparts());

  Future<void> _readCliparts() async {
    imageCacheProvider.clipartsCache = {};
    final directory = await getApplicationDocumentsDirectory();
    for (final file in directory.listSync().whereType<File>()) {
      if (!file.path.endsWith('.json')) continue;
      try {
        final rows =
            BadgeSymbols.parseClipart(jsonDecode(await file.readAsString()));
        if (rows != null) {
          imageCacheProvider.clipartsCache[file.uri.pathSegments.last] = rows;
        }
      } catch (e) {
        logger.i('Error loading clipart ${file.path}: $e');
      }
    }
  }

  void removeFromCache(int key) {
    if (imageCacheProvider.imageCache.containsKey(key)) {
      imageCacheProvider.imageCache.remove(key);
      imageCacheProvider.availableKeys.add(key);
    }
  }

  Future<void> _addImageDataToCache(
      List<List<int>> imageData, String filename) async {
    final imageBytes = await imageUtils.convert2DListToUint8List(imageData);
    imageCacheProvider.clipartsCache[filename] = imageData;
    addToCache(imageBytes, filename);
  }

  Future<bool> updateClipart(String filename, List<List<int>> image) async {
    final List<List<int>> trimmed =
        ClipartImageProcessor.trimEmptyPadding(image);
    if (trimmed.isEmpty) {
      logger.i('Skipping save: clipart is empty after trimming');
      return false;
    }

    if (BadgeSymbols.parseClipart(await readFromFile(filename)) == null) {
      return false;
    }
    await FileStorage.write(filename, jsonEncode(trimmed), overwrite: true);
    await _addImageDataToCache(trimmed, filename);
    return true;
  }

  Future<void> loadImageCacheFromFiles() => FileStorage.transaction((_) async {
        await _loadLibrary();
        imageCacheProvider.savedBadgeCache = await _readBadgeFiles();
      });

  Future<void> _loadLibrary() async {
    await _readCliparts();
    final directory = await getApplicationDocumentsDirectory();
    // Legacy text stores positional IDs. Append symbols restored from badges
    // after the existing library, just as we do when first importing them.
    final modified = <String, DateTime>{};
    final restored = <String>[];
    for (final name in imageCacheProvider.clipartsCache.keys) {
      if (name.startsWith(FileStorage.badgeClipartPrefix)) {
        restored.add(name);
      } else {
        modified[name] = File('${directory.path}/$name').lastModifiedSync();
      }
    }
    final local = modified.keys.toList()
      ..sort((a, b) => modified[b]!.compareTo(modified[a]!));
    restored.sort();
    for (final name in local.followedBy(restored)) {
      final image = imageCacheProvider.clipartsCache[name];
      if (image != null) await _addImageDataToCache(image, name);
    }
  }

  Future<bool> saveImage(List<List<bool>> imageData) async {
    List<List<int>> image = List.generate(
        imageData.length, (i) => List<int>.filled(imageData[i].length, 0));

    for (int i = 0; i < imageData.length; i++) {
      for (int j = 0; j < imageData[i].length; j++) {
        image[i][j] = imageData[i][j] ? 1 : 0;
      }
    }

    final List<List<int>> trimmed =
        ClipartImageProcessor.trimEmptyPadding(image);
    if (trimmed.isEmpty) {
      logger.i('Skipping save: clipart is empty');
      return false;
    }

    String filename = FileStorage.generateUniqueFilename();

    logger.d('Saving image to file: $filename');

    String jsonData = jsonEncode(trimmed);

    logger.d('JSON data: $jsonData');

    await FileStorage.write(filename, jsonData);

    logger.d('Image saved to file: $filename');

    await _addImageDataToCache(trimmed, filename);
    return true;
  }

  Future<dynamic> readFromFile(String filename) async {
    try {
      final path = await FileStorage.filePath(filename);
      final file = File(path);
      if (await file.exists()) {
        final content = await file.readAsString();
        return jsonDecode(content);
      } else {
        logger.i('File not found: $path');
        return null;
      }
    } catch (e) {
      logger.i('Error reading from file: $e');
      return null;
    }
  }

  Future<void> updateBadgeText(String filename, List<String> newText) =>
      FileStorage.transaction((storage) async {
        final badge = await BadgeStorage.read(filename);
        badge['messages'][0]['text'] = newText;
        badge.remove('originalText');
        badge.remove('customCliparts');
        BadgeStorage.validate(badge);
        await storage.commit({
          filename: jsonEncode(badge),
          ...await BadgeTextStorage.changesFor(filename),
        });
        _updateSavedBadgeCache(
            filename.substring(0, filename.length - 5), badge);
      });

  Future<String> editableBadgeText(
          String? filename, Map<String, dynamic> badge) =>
      _symbols.editableBadgeText(filename, badge);

  Future<void> saveBadgeData(
          Future<Data> Function() build, String filename, bool invert,
          {required bool overwrite, required String originalText}) =>
      FileStorage.transaction((storage) async {
        final badge = (await build()).toJson();
        badge['messages'][0]['invert'] = invert;
        _symbols.embed(badge, originalText);
        await BadgeStorage.save(
            storage, filename, badge, originalText, overwrite);
        _updateSavedBadgeCache(filename, badge);
      });

  void _updateSavedBadgeCache(String filename, Map<String, dynamic> jsonData) {
    final cacheKey = "$filename.json";
    final cache = imageCacheProvider.savedBadgeCache;
    final existingIndex = cache.indexWhere((entry) => entry.key == cacheKey);
    if (existingIndex >= 0) {
      logger.i('Updating existing badge in cache: $cacheKey');
      cache[existingIndex] = MapEntry(cacheKey, jsonData);
    } else {
      logger.i('Adding new badge to cache: $cacheKey');
      cache.add(MapEntry(cacheKey, jsonData));
    }
    imageCacheProvider.notify();
  }

  Future<void> getBadgeDataFiles() => reloadBadges(imageCacheProvider);

  static Future<void> reloadBadges(InlineImageProvider provider) =>
      FileStorage.transaction((_) async {
        provider.savedBadgeCache = await _readBadgeFiles();
      });

  static Future<List<MapEntry<String, Map<String, dynamic>>>>
      _readBadgeFiles() async {
    final directory = await getApplicationDocumentsDirectory();
    final List<FileSystemEntity> files = directory.listSync();
    final badgeDataList = <MapEntry<String, Map<String, dynamic>>>[];

    for (final file in files) {
      if (file is! File ||
          !file.path.endsWith('.json') ||
          file.uri.pathSegments.last == FileStorage.badgeTextFilename) {
        continue;
      }
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is! Map<String, dynamic>) continue;
        final badge = BadgeStorage.normalizeBadge(data);
        // Keep fields such as invert that the playback model doesn't store.
        Data.fromJson(badge);
        badgeDataList.add(MapEntry(file.uri.pathSegments.last, badge));
      } catch (e) {
        logger.i('Error parsing file ${file.path}: $e');
      }
    }
    return badgeDataList;
  }

  Data jsonToData(Map<String, dynamic> jsonData) =>
      Data.fromJson(BadgeStorage.normalizeBadge(jsonData));

  Future<void> shareBadgeData(String filename) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final filePath = '${directory.path}/$filename';

      File file = File(filePath);
      if (await file.exists()) {
        final result = await SharePlus.instance
            .share(ShareParams(files: [XFile(filePath)]));
        if (result.status == ShareResultStatus.success) {
          logger.i('File shared successfully');
        } else {
          logger.i('Error sharing file');
        }
      } else {
        logger.i('File not found: $filePath');
      }
    } catch (e) {
      logger.i('Error sharing file: $e');
    }
  }

  Future<bool> deleteFile(String filename) =>
      FileStorage.transaction((storage) async {
        try {
          if (filename.toLowerCase() == FileStorage.badgeTextFilename) {
            return false;
          }
          final clipart =
              imageCacheProvider.clipartsCache.containsKey(filename);
          await storage.commit({
            filename: null,
            if (!clipart) ...await BadgeTextStorage.changesFor(filename),
          });
          if (!clipart) {
            imageCacheProvider.savedBadgeCache
                .removeWhere((entry) => entry.key == filename);
            imageCacheProvider.notify();
          }
          return true;
        } catch (e) {
          logger.i('Error deleting file: $e');
          return false;
        }
      });

  Future<bool> renameBadge(String oldFilename, String newName) =>
      FileStorage.transaction((storage) async {
        try {
          final name = newName.trim();
          await BadgeStorage.rename(storage, oldFilename, name);
          final cache = imageCacheProvider.savedBadgeCache;
          final idx = cache.indexWhere((e) => e.key == oldFilename);
          if (idx >= 0) cache[idx] = MapEntry('$name.json', cache[idx].value);
          imageCacheProvider.notify();
          return true;
        } catch (e) {
          logger.e('Error renaming badge: $e');
          return false;
        }
      });

  Future<void> saveImageWithName(
      List<List<bool>> imageData, String customName) async {
    List<List<int>> image = List.generate(
        imageData.length, (i) => List<int>.filled(imageData[i].length, 0));

    for (int i = 0; i < imageData.length; i++) {
      for (int j = 0; j < imageData[i].length; j++) {
        image[i][j] = imageData[i][j] ? 1 : 0;
      }
    }

    String safeName = customName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    String timestamp = DateTime.now().millisecondsSinceEpoch.toString();

    String filename = 'data_${safeName}_$timestamp.json';

    logger.d('Saving named clipart to file: $filename');

    String jsonData = jsonEncode(image);
    await FileStorage.write(filename, jsonData);
    await _addImageDataToCache(image, filename);
  }

  Future<bool> importBadgeFromJson(Map<String, dynamic> json) async {
    try {
      Map<String, dynamic> badgeJson;
      String baseName;
      if (json.containsKey('badge') && json.containsKey('name')) {
        badgeJson = Map<String, dynamic>.from(json['badge'] as Map);
        baseName = (json['name'] as String?)?.trim() ?? '';
      } else {
        badgeJson = json;
        baseName = '';
      }
      if (baseName.isEmpty) {
        baseName = 'Imported Badge';
      }
      await _importBadge(baseName, badgeJson);
      return true;
    } catch (e) {
      logger.i('Error importing badge from QR: $e');
      return false;
    }
  }

  Future<void> _importBadge(String name, Map<String, dynamic> badge) =>
      _symbols.importBadge(name, badge, _loadLibrary);

  Future<void> importBadgeFile(File file, String filename) async {
    final dot = filename.lastIndexOf('.');
    final extension = filename.substring(dot + 1).toLowerCase();
    if (dot < 0 || (extension != 'json' && extension != 'gif')) {
      throw const FormatException('Only .gif and .json are supported!');
    }
    final name = filename.substring(0, dot).trim();
    if (extension == 'json') {
      if (await file.length() > 4 * 1024 * 1024) {
        throw const FormatException('Badge JSON exceeds 4 MiB');
      }
      final badge = jsonDecode(await file.readAsString());
      if (badge is! Map<String, dynamic>) {
        throw const FormatException('Invalid badge format');
      }
      await _importBadge(name, badge);
    } else {
      final frames =
          imageUtils.convertGifFramesToLEDHex(await file.readAsBytes());
      await _importBadge(name, {
        'messages': [
          {
            'text': frames,
            'flash': false,
            'marquee': false,
            'speed': '0x70',
            'mode': '0x05',
          }
        ],
      });
    }
  }

  Future<bool> importBadgeData(BuildContext context) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'gif'],
      );

      if (result.isEmpty) {
        ToastUtils().showToast('No file selected');
        return false;
      }

      final pickedFile = result.first;
      await importBadgeFile(File(pickedFile.path!), pickedFile.name);
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error importing badge: $e')),
        );
      }
      return false;
    }
  }

  Future<bool> importClipart(BuildContext context) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (result.isEmpty) {
        ToastUtils().showToast('No file selected');
        return false;
      }

      final pickedFile = result.first;
      File file = File(pickedFile.path!);

      String originalName = pickedFile.name;

      String baseName =
          originalName.replaceAll(RegExp(r'\.json$', caseSensitive: false), '');

      String safeName = baseName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');

      if (safeName.isEmpty || safeName == 'data') {
        safeName = 'Imported_Clipart';
      }

      String timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      String newFilename = 'data_${safeName}_$timestamp.json';

      final content = await file.readAsString();
      final pixels = BadgeSymbols.parseClipart(jsonDecode(content));
      if (pixels == null) throw const FormatException('Invalid clipart');
      await FileStorage.write(newFilename, content);
      await _addImageDataToCache(pixels, newFilename);
      ToastUtils().showToast('Clipart imported successfully!');
      return true;
    } catch (e) {
      logger.i('Error importing clipart: $e');

      return false;
    }
  }

  Future<void> exportClipart(String filename) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final filePath = '${directory.path}/$filename';

      File file = File(filePath);
      if (await file.exists()) {
        String cleanName = 'BadgeMagic_Clipart';

        if (filename.startsWith('data_')) {
          String namePart = filename.substring(5);
          int lastUnderscore = namePart.lastIndexOf('_');

          if (lastUnderscore != -1) {
            String extractedName = namePart.substring(0, lastUnderscore);
            if (extractedName.isNotEmpty) {
              cleanName = extractedName;
            }
          }
        }

        String cleanFilename = '$cleanName.json';

        String fileContent = await file.readAsString();
        final tempDir = await getTemporaryDirectory();
        final tempFilePath = '${tempDir.path}/$cleanFilename';

        File tempFile = File(tempFilePath);
        await tempFile.writeAsString(fileContent);

        final result = await SharePlus.instance
            .share(ShareParams(files: [XFile(tempFilePath)]));

        if (result.status == ShareResultStatus.success) {
          logger.i('Clipart exported successfully as $cleanFilename');
        } else {
          logger.i('Error exporting clipart');
        }
      } else {
        logger.i('Clipart file not found: $filePath');
      }
    } catch (e) {
      logger.i('Error exporting clipart: $e');
    }
  }
}
