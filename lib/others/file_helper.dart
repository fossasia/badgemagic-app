import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/clipart_image_processor.dart';
import 'package:badgemagic/others/data_to_bytearray_converter.dart';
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
  final InlineImageProvider imageCacheProvider =
      GetIt.instance<InlineImageProvider>();
  ImageUtils imageUtils = ImageUtils();

  void addToCache(Uint8List imageData, String filename) {
    int key;
    if (imageCacheProvider.availableKeys.isNotEmpty) {
      key = imageCacheProvider.availableKeys.first;
      imageCacheProvider.availableKeys.remove(key);
    } else {
      key = imageCacheProvider.imageCache.length;
      while (imageCacheProvider.imageCache.containsKey(key)) {
        key++;
      }
    }

    imageCacheProvider.imageCache[[filename, key]] = imageData;
    imageCacheProvider.notify();
  }

  static List<List<int>>? _parseClipart(dynamic data) {
    if (data is! List || data.isEmpty) return null;
    final rows = data.map((row) => List<int>.from(row as List)).toList();
    final width = rows.first.length;
    if (width == 0 || rows.any((row) => row.length != width)) return null;
    return rows;
  }

  Future<void> generateClipartCache() async {
    imageCacheProvider.clipartsCache = {};
    final directory = await getApplicationDocumentsDirectory();
    final List<FileSystemEntity> files = directory.listSync();
    for (var file in files) {
      if (file is File &&
          file.path.endsWith('.json') &&
          file.path.contains('data_')) {
        try {
          Uint8List fileBytes = await file.readAsBytes();
          String content = utf8.decode(fileBytes);

          if (content.isNotEmpty) {
            final List<dynamic> decodedData = jsonDecode(content);
            final List<List<dynamic>> imageData =
                decodedData.cast<List<dynamic>>();
            List<List<int>> intImageData =
                imageData.map((list) => list.cast<int>()).toList();
            imageCacheProvider.clipartsCache[file.uri.pathSegments.last] =
                intImageData;
          }
        } catch (e) {
          logger.i('Error reading or decoding the file: $e');
        }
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
      List<List<dynamic>> imageData, String filename) async {
    List<List<int>> intImageData =
        imageData.map((list) => list.cast<int>()).toList();
    Uint8List imageBytes =
        await imageUtils.convert2DListToUint8List(intImageData);
    addToCache(imageBytes, filename);
  }

  Future<bool> updateClipart(String filename, List<List<int>> image) async {
    final List<List<int>> trimmed =
        ClipartImageProcessor.trimEmptyPadding(image);
    if (trimmed.isEmpty) {
      logger.i('Skipping save: clipart is empty after trimming');
      return false;
    }

    if (_parseClipart(await readFromFile(filename)) == null) return false;
    await FileStorage.write(filename, jsonEncode(trimmed), overwrite: true);
    return true;
  }

  Future<void> loadImageCacheFromFiles() async {
    await generateClipartCache();
    await getBadgeDataFiles();
    final directory = await getApplicationDocumentsDirectory();
    final List<FileSystemEntity> files = directory.listSync();

    files.sort((a, b) {
      if (a is File && b is File) {
        return b.lastModifiedSync().compareTo(a.lastModifiedSync());
      }
      return 0;
    });

    for (var file in files) {
      if (file is File &&
          file.path.endsWith('.json') &&
          file.path.contains('data_')) {
        final String content = await file.readAsString();
        if (content.isNotEmpty) {
          final List<dynamic> decodedData = jsonDecode(content);
          final List<List<dynamic>> imageData =
              decodedData.cast<List<dynamic>>();
          await _addImageDataToCache(imageData, file.uri.pathSegments.last);
        }
      }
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

  Future<void> updateBadgeText(String filename, List<String> newText) async {
    final file = File(await FileStorage.filePath(filename));
    final Map<String, dynamic> data = jsonDecode(await file.readAsString());
    data['messages'][0]['text'] = newText;
    _validateBadge(data);
    await FileStorage.write(filename, jsonEncode(data), overwrite: true);
    await getBadgeDataFiles();
  }

  static void _validateBadge(Map<String, dynamic> json) {
    final data = Data.fromJson(json);
    if (data.messages.length > DataToByteArrayConverter.maxMessages) {
      throw const FormatException('Too many badge messages');
    }
    for (final message in data.messages) {
      final hex = message.text.join();
      if (hex.length.isOdd || !isValidHex(hex)) {
        throw const FormatException('Invalid badge message');
      }
    }
  }

  Future<void> saveBadgeData(Data data, String filename, bool invert,
      {bool overwrite = false, String? originalText}) async {
    if (!FileStorage.isValidBadgeName(filename)) {
      throw const FormatException('Invalid badge name');
    }
    final jsonData = data.toJson();

    final target = '$filename.json';
    String? previous;
    if (overwrite) {
      previous = await File(await FileStorage.filePath(target)).readAsString();
      // A matching filename could also belong to clipart or unrelated JSON.
      final existing = jsonDecode(previous) as Map<String, dynamic>;
      final oldBadge = Data.fromJson(existing);
      // The editor only loads the first slot. Preserve the other slots,
      // including fields outside the Message model.
      if (data.messages.length == 1 && oldBadge.messages.length > 1) {
        final messages = existing['messages'] as List;
        messages[0] = jsonData['messages'][0];
        jsonData['messages'] = messages;
      }
    } else if (await FileStorage.matchingBadgeName(filename) != null) {
      throw FileSystemException('Badge already exists', target);
    }

    _validateBadge(jsonData);
    jsonData['messages'][0]['invert'] = invert;
    final file = await FileStorage.write(target, jsonEncode(jsonData),
        overwrite: overwrite);
    if (originalText != null) {
      try {
        await BadgeTextStorage.saveOriginalText(target, originalText);
      } catch (_) {
        // Keep the badge and its original text together if the second write fails.
        if (previous == null) {
          await file.delete();
        } else {
          await FileStorage.write(target, previous, overwrite: true);
        }
        rethrow;
      }
    }
    _updateSavedBadgeCache(filename, jsonData);
  }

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
  }

  Future<void> getBadgeDataFiles() async {
    final directory = await getApplicationDocumentsDirectory();
    final List<FileSystemEntity> files = directory.listSync();
    List<MapEntry<String, Map<String, dynamic>>> badgeDataList = [];

    for (var file in files) {
      if (file is File &&
          file.path.endsWith('.json') &&
          !file.path.contains('data_')) {
        try {
          String jsonString = await file.readAsString();
          Map<String, dynamic> jsonData = jsonDecode(jsonString);

          if (jsonData.containsKey('messages') &&
              jsonData['messages'] is List) {
            badgeDataList.add(MapEntry(file.uri.pathSegments.last, jsonData));
          } else {
            logger.i('Skipping invalid badge file: ${file.path}');
          }
        } catch (e) {
          logger.i('Error parsing file ${file.path}: $e');
        }
      }
    }
    imageCacheProvider.savedBadgeCache = badgeDataList;
  }

  Data jsonToData(Map<String, dynamic> jsonData) {
    try {
      Data data = Data.fromJson(jsonData);
      return data;
    } catch (e) {
      if (e.toString().contains("Missing \"messages\" key")) {
        logger.w('Fixing missing "messages" key in badge data');

        Map<String, dynamic> fixedJsonData =
            Map<String, dynamic>.from(jsonData);
        fixedJsonData['messages'] = [
          {
            'text': jsonData['text'] ?? ['00'],
            'flash': jsonData['flash'] ?? false,
            'marquee': jsonData['marquee'] ?? false,
            'speed': jsonData['speed'] ?? '0x70',
            'mode': jsonData['mode'] ?? '0x00',
            'invert': jsonData['invert'] ?? false
          }
        ];

        return Data.fromJson(fixedJsonData);
      } else {
        logger.e('Error parsing badge data: $e');
        rethrow;
      }
    }
  }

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

  Future<void> deleteFile(String filename) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final filePath = '${directory.path}/$filename';
      File file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        if (!imageCacheProvider.clipartsCache.containsKey(filename)) {
          await BadgeTextStorage.deleteOriginalText(filename);
        }
        logger.i('File deleted: $filePath');
      } else {
        logger.i('File not found: $filePath');
      }
    } catch (e) {
      logger.i('Error deleting file: $e');
    }
  }

  Future<bool> renameBadge(String oldFilename, String newName) async {
    try {
      newName = newName.trim();
      if (oldFilename.toLowerCase() == FileStorage.badgeTextFilename ||
          !FileStorage.isValidBadgeName(newName)) {
        return false;
      }
      final duplicate =
          await FileStorage.matchingBadgeName(newName, excluding: oldFilename);
      if (duplicate != null) return false;
      final oldPath = await FileStorage.filePath(oldFilename);
      final newFilename = '$newName.json';
      final newPath = await FileStorage.filePath(newFilename);
      final oldFile = File(oldPath);
      if (await File(newPath).exists()) return false;
      final renamed = await oldFile.rename(newPath);
      try {
        await BadgeTextStorage.moveOriginalText(oldFilename, newFilename);
      } catch (_) {
        await renamed.rename(oldPath);
        rethrow;
      }

      final cache = imageCacheProvider.savedBadgeCache;
      final idx = cache.indexWhere((e) => e.key == oldFilename);
      if (idx >= 0) {
        cache[idx] = MapEntry(newFilename, cache[idx].value);
      }
      imageCacheProvider.notify();

      return true;
    } catch (e) {
      logger.e('Error renaming badge: $e');
      return false;
    }
  }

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

  Future<void> _importBadge(String baseName, Map<String, dynamic> badge) async {
    if (!FileStorage.isValidBadgeName(baseName)) {
      throw const FormatException('Invalid badge name');
    }
    _validateBadge(badge);
    final names = (await FileStorage.jsonNames())
        .map((name) => name.trim().toLowerCase())
        .toSet();
    String candidate = baseName;
    int counter = 1;
    while (names.contains(candidate.toLowerCase()) ||
        (await BadgeTextStorage.getOriginalText('$candidate.json'))
            .isNotEmpty) {
      candidate = '$baseName (${counter++})';
    }
    await FileStorage.write('$candidate.json', jsonEncode(badge));
  }

  Future<void> importBadgeFile(File file, String filename) async {
    final dot = filename.lastIndexOf('.');
    final extension = filename.substring(dot + 1).toLowerCase();
    if (dot < 0 || (extension != 'json' && extension != 'gif')) {
      throw const FormatException('Only .gif and .json are supported!');
    }
    final name = filename.substring(0, dot).trim();
    if (extension == 'json') {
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
      final rows = _parseClipart(jsonDecode(content));
      if (rows == null) throw const FormatException('Invalid clipart format');
      final bytes = await imageUtils.convert2DListToUint8List(rows);
      await FileStorage.write(newFilename, content);
      imageCacheProvider.clipartsCache[newFilename] = rows;
      addToCache(bytes, newFilename);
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
