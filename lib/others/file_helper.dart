import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/clipart_image_processor.dart';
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

  Future<void> generateClipartCache() async {
    imageCacheProvider.clipartsCache.clear();
    final directory = await getApplicationDocumentsDirectory();
    final List<FileSystemEntity> files = directory.listSync();
    for (final file in files) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is! List || data.isEmpty) continue;

        final rows = data.map((row) => List<int>.from(row as List)).toList();
        final width = rows.first.length;
        if (width == 0 ||
            rows.any((row) =>
                row.length != width ||
                row.any((pixel) => pixel != 0 && pixel != 1))) {
          continue;
        }
        imageCacheProvider.clipartsCache[file.uri.pathSegments.last] = rows;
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

    logger.d('Updating clipart: $filename');
    String jsonData = jsonEncode(trimmed);

    final directory = await getApplicationDocumentsDirectory();
    final filePath = '${directory.path}/$filename';

    logger.d('File path: $filePath');

    final file = File(filePath);

    if (await file.exists()) {
      logger.d('File found: $filename');
      await file.writeAsString(jsonData);
      logger.d('File content updated: $filename');
    } else {
      await file.create(recursive: true);
      await file.writeAsString(jsonData);
      logger.d('New file created and content written: $filename');
    }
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

    for (final file in files.whereType<File>()) {
      final name = file.uri.pathSegments.last;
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

  Future<void> updateBadgeText(String filename, List<String> newText) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final filePath = '${directory.path}/$filename';

      File file = File(filePath);
      if (await file.exists()) {
        String jsonString = await file.readAsString();

        Map<String, dynamic> jsonData = jsonDecode(jsonString);

        if (jsonData.containsKey('messages') && jsonData['messages'] is List) {
          List<dynamic> messages = jsonData['messages'];

          if (messages.isNotEmpty && messages[0] is Map<String, dynamic>) {
            Map<String, dynamic> message = messages[0];

            message['text'] = newText;

            String updatedJsonString = jsonEncode(jsonData);

            await file.writeAsString(updatedJsonString, mode: FileMode.write);
            logger.i('Text field updated in $filePath');
            await getBadgeDataFiles();
          } else {
            logger.i('No message found to update.');
          }
        } else {
          logger.i('Invalid JSON structure: No messages found.');
        }
      } else {
        logger.i('File not found: $filePath');
      }
    } catch (e) {
      logger.i('Error updating text: $e');
    }
  }

  /// Whether [name] contains a path separator, which cannot be part of a
  /// badge file name.
  static bool hasPathSeparator(String name) =>
      name.contains('/') || name.contains('\\');

  /// Saves [data] as `[filename].json` and returns whether it was written.
  Future<bool> saveBadgeData(Data data, String filename, bool invert) async {
    try {
      Map<String, dynamic> jsonData = data.toJson();
      jsonData['messages'][0]['invert'] = invert;
      logger.d('JSON data: $jsonData');
      String jsonString = jsonEncode(jsonData);

      final directory = await getApplicationDocumentsDirectory();
      final filePath = '${directory.path}/$filename.json';

      File file = File(filePath);
      await file.writeAsString(jsonString);

      _updateSavedBadgeCache(filename, jsonData);

      logger.i('Data saved to $filePath');
      return true;
    } catch (e) {
      logger.i('Error saving data: $e');
      return false;
    }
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
    imageCacheProvider.notify();
  }

  Future<void> getBadgeDataFiles() async {
    imageCacheProvider.savedBadgeCache = await readBadgeFiles();
  }

  static Future<List<MapEntry<String, Map<String, dynamic>>>>
      readBadgeFiles() async {
    final directory = await getApplicationDocumentsDirectory();
    final List<FileSystemEntity> files = directory.listSync();
    final badgeDataList = <MapEntry<String, Map<String, dynamic>>>[];

    for (final file in files) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is! Map<String, dynamic>) continue;
        final badge = normalizeBadge(data);
        // Keep fields such as invert that the playback model doesn't store.
        Data.fromJson(badge);
        badgeDataList.add(MapEntry(file.uri.pathSegments.last, badge));
      } catch (e) {
        logger.i('Error parsing file ${file.path}: $e');
      }
    }
    return badgeDataList;
  }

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

  Data jsonToData(Map<String, dynamic> jsonData) =>
      Data.fromJson(normalizeBadge(jsonData));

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
      final directory = await getApplicationDocumentsDirectory();
      final oldPath = '${directory.path}/$oldFilename';
      final newFilename = '$newName.json';
      final newPath = '${directory.path}/$newFilename';

      final oldFile = File(oldPath);
      if (!await oldFile.exists()) {
        logger.w('renameBadge: source file not found: $oldPath');
        return false;
      }
      if (await File(newPath).exists()) {
        logger
            .w('renameBadge: a badge with that name already exists: $newPath');
        return false;
      }

      await oldFile.rename(newPath);
      logger.i('Renamed badge on disk: $oldFilename → $newFilename');

      await BadgeTextStorage.moveOriginalText(oldFilename, newFilename);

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
      Data data = Data.fromJson(badgeJson);
      String filename = await _uniqueBadgeFilename(baseName);
      await FileStorage.write('$filename.json', jsonEncode(data.toJson()));
      logger.d('Imported badge from QR: $filename');
      return true;
    } catch (e) {
      logger.i('Error importing badge from QR: $e');
      return false;
    }
  }

  Future<String> _uniqueBadgeFilename(String baseName) async {
    final directory = await getApplicationDocumentsDirectory();
    String candidate = baseName;
    int counter = 1;
    while (await File('${directory.path}/$candidate.json').exists()) {
      candidate = '$baseName ($counter)';
      counter++;
    }
    return candidate;
  }

  static String _stripJsonExtension(String filename) {
    final trimmed = filename.trim();
    if (trimmed.toLowerCase().endsWith('.json')) {
      return trimmed.substring(0, trimmed.length - 5).trim();
    }
    return trimmed;
  }

  /// Returns true when [name] matches the internal text-metadata filename.
  static bool isReservedBadgeName(String name) =>
      _stripJsonExtension(name).toLowerCase() == 'badge_original_texts';

  /// Suggests a copy name such as `"Greeting 2"` for a saved badge,
  /// incrementing any existing copy number (`2..99`) and avoiding conflicts
  /// with [existingNames] case-insensitively while respecting UTF-16 and
  /// POSIX UTF-8 filename byte limits (`<name>.json` <= [maxUtf8Bytes]).
  static String suggestCopyName(
    String currentFilename,
    Iterable<String> existingNames, {
    String fallbackBase = 'Badge',
    int maxLength = 200,
    int maxUtf8Bytes = 255,
  }) {
    var clean = _stripJsonExtension(currentFilename);
    if (clean.isEmpty) {
      clean = fallbackBase;
    }

    String root = clean;
    int nextNumber = 2;
    final match = RegExp(r'^(.*?)\s+(\d+)$').firstMatch(clean);
    if (match != null) {
      final rootPart = match.group(1)!.trimRight();
      final parsed = int.tryParse(match.group(2)!);
      if (rootPart.isNotEmpty &&
          parsed != null &&
          parsed >= 2 &&
          parsed <= 99) {
        root = rootPart;
        nextNumber = parsed + 1;
      }
    }

    final existingLower = existingNames
        .map((name) => _stripJsonExtension(name).toLowerCase())
        .toSet();
    final extensionUtf8Bytes = utf8.encode('.json').length;

    for (int counter = nextNumber;; counter++) {
      final suffixWithSpace = ' $counter';
      final maxRootLen =
          (maxLength - suffixWithSpace.length).clamp(0, root.length);
      final maxRootUtf8Bytes = (maxUtf8Bytes -
              extensionUtf8Bytes -
              utf8.encode(suffixWithSpace).length)
          .clamp(0, maxUtf8Bytes);
      final truncatedRoot = (root.length > maxRootLen ||
              utf8.encode(root).length > maxRootUtf8Bytes)
          ? _truncateToGraphemeBoundary(root, maxRootLen, maxRootUtf8Bytes)
          : root;
      final candidate = (truncatedRoot.isEmpty
              ? '$counter'
              : '$truncatedRoot$suffixWithSpace')
          .trim();
      if (candidate.length <= maxLength &&
          utf8.encode('$candidate.json').length <= maxUtf8Bytes &&
          !existingLower.contains(candidate.toLowerCase())) {
        return candidate;
      }
    }
  }

  static String _truncateToGraphemeBoundary(
    String input,
    int maxCodeUnits,
    int maxUtf8Bytes,
  ) {
    final buffer = StringBuffer();
    int usedUtf8Bytes = 0;
    for (final grapheme in input.characters) {
      final graphemeBytes = utf8.encode(grapheme).length;
      if (buffer.length + grapheme.length > maxCodeUnits ||
          usedUtf8Bytes + graphemeBytes > maxUtf8Bytes) {
        break;
      }
      buffer.write(grapheme);
      usedUtf8Bytes += graphemeBytes;
    }
    return buffer.toString().trimRight();
  }

  /// Returns a suggested unique name for "Save as" when editing [currentFilename].
  Future<String> suggestSaveAsName(
    String currentFilename, {
    String fallbackBase = 'Badge',
  }) async {
    final existingNames = <String>{
      ...imageCacheProvider.savedBadgeCache.map((e) => e.key),
    };
    try {
      final directory = await getApplicationDocumentsDirectory();
      for (final entity in directory.listSync()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.json')) {
          final name = entity.uri.pathSegments.last;
          if (name != 'badge_original_texts.json') {
            existingNames.add(name);
          }
        }
      }
    } catch (e) {
      logger.w('Could not list saved badges for Save as suggestion: $e');
    }
    return suggestCopyName(
      currentFilename,
      existingNames,
      fallbackBase: fallbackBase,
    );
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
      File file = File(pickedFile.path!);

      if (file.path.toLowerCase().endsWith('.gif')) {
        final fileName = file.uri.pathSegments.last.replaceAll('.gif', '.json');

        final hexFrames =
            imageUtils.convertGifFramesToLEDHex(await file.readAsBytes());

        Data data = Data.fromJson({
          "messages": [
            {
              "text": hexFrames,
              "flash": false,
              "marquee": false,
              "speed": "0x70",
              "mode": "0x05"
            }
          ],
        });

        await FileStorage.write(fileName, jsonEncode(data.toJson()));

        logger.d('Imported badge: $fileName, data: $data');

        return true;
      } else if (file.path.toLowerCase().endsWith('.json')) {
        Data data = Data.fromJson(jsonDecode(await file.readAsString()));

        await FileStorage.write(pickedFile.name, jsonEncode(data.toJson()));

        logger.d('Imported badge to: ${pickedFile.name}, data: $data');

        return true;
      } else {
        throw Exception('Only .gif and .json are supported!');
      }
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

      String content = await file.readAsString();
      final List<dynamic> decodedData = jsonDecode(content);

      if (decodedData.isNotEmpty && decodedData[0] is List) {
        await FileStorage.write(newFilename, content);

        final List<List<dynamic>> imageData = decodedData.cast<List<dynamic>>();
        List<List<int>> intImageData =
            imageData.map((list) => list.cast<int>()).toList();

        await _addImageDataToCache(imageData, newFilename);
        imageCacheProvider.clipartsCache[newFilename] = intImageData;

        logger.d('Clipart imported successfully: $newFilename');
        ToastUtils().showToast('Clipart imported successfully!');
        return true;
      } else {
        throw Exception(
            'Invalid Clipart Format: File does not contain badge data.');
      }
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
