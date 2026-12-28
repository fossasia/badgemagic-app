import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/image_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class InlineImageProvider extends ChangeNotifier {
  InlineImageProvider();

  // Share the library but keep cursor, controller and frame selection local.
  InlineImageProvider.forEditor(InlineImageProvider library) {
    vectors = library.vectors;
    imageCache = library.imageCache;
    clipartsCache = library.clipartsCache;
  }

  Future<void> reloadSavedBadgeCache() async {
    final directory = await getApplicationDocumentsDirectory();
    final files = directory.listSync();
    final badgeFiles = files
        .whereType<File>()
        .where((file) =>
            file.path.endsWith('.json') &&
            !file.path.endsWith('badge_original_texts.json'))
        .toList();
    List<MapEntry<String, Map<String, dynamic>>> badgeList = [];
    for (final file in badgeFiles) {
      final contents = await file.readAsString();
      try {
        final data = json.decode(contents) as Map<String, dynamic>;
        badgeList.add(MapEntry(file.uri.pathSegments.last, data));
      } catch (_) {}
    }
    savedBadgeCache = badgeList;
    notifyListeners();
  }

  bool isCacheInitialized = false;

  List<MapEntry<String, Map<String, dynamic>>> savedBadgeCache = [];

  Set<int> availableKeys = {};

  bool isBackSpacePressed = false;

  void setBackSpacePressed(bool value) {
    isBackSpacePressed = value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      notifyListeners();
    });
  }

  bool isSavedBadgeData = false;

  List<String> vectors = [];

  Map<String, List<List<int>>?> clipartsCache = {};

  void setIsSavedBadgeData(bool value) {
    isSavedBadgeData = value;
    notifyListeners();
  }

  bool getIsSavedBadgeData() => isSavedBadgeData;

  Future<void> initVectors() async {
    vectors.clear();
    try {
      final manifestContent =
          await AssetManifest.loadFromAssetBundle(rootBundle);
      final vectorAssets = manifestContent
          .listAssets()
          .where((key) => key.startsWith('assets/vectors/'))
          .toList();
      vectors.addAll(vectorAssets);
      notifyListeners();
    } catch (e) {
      logger.e('Error loading asset manifest: $e');
    }
  }

  int controllerLength = 0;

  ImageUtils imageUtils = ImageUtils();

  TextEditingController message = TextEditingController();

  TextEditingController? activeFrameController;

  String? savedMultiFrameText;

  int? savedActiveFrameIndex;

  TextEditingController getController() => message;

  late int selectedVector;

  BuildContext? context;

  void setContext(BuildContext context) {
    this.context = context;
  }

  BuildContext? get getContext => context;

  Map<Object, Uint8List?> imageCache = {};

  void notify() {
    notifyListeners();
  }

  void removeFromCache(String filename) {
    imageCache.removeWhere(
      (key, value) => key is List && key.isNotEmpty && key[0] == filename,
    );
    logger.d('Removed from cache: $filename');
    notifyListeners();
  }

  Future<void>? _loading;
  Future<void> generateImageCache() =>
      _loading ??= _generateImageCache().whenComplete(() => _loading = null);

  Future<void> _generateImageCache() async {
    imageCache.clear();
    FileHelper fileHelper = FileHelper();
    await initVectors();
    for (int x = 0; x < vectors.length; x++) {
      ui.Image image = await imageUtils.generateImageView(vectors[x]);
      ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      var unit8List = byteData!.buffer.asUint8List();
      imageCache[x] = unit8List;
    }
    await fileHelper.loadImageCacheFromFiles();
    isCacheInitialized = true;
    notifyListeners();
  }

  void insertInlineImage(Object key) {
    int index = 0;
    if (key is int) {
      index = key;
    } else if (key is List) {
      index = key[1];
    }
    logger.d('Inserting image at index: $index');
    String placeholder = index < 10 ? '<<0$index>>' : '<<$index>>';
    final target = activeFrameController ?? message;
    int cursorPos =
        target.selection.baseOffset == -1 ? 0 : target.selection.baseOffset;
    String beforeCursor = target.text.substring(0, cursorPos);
    String afterCursor = target.text.substring(cursorPos);
    target.text = beforeCursor + placeholder + afterCursor;
    target.selection = TextSelection.fromPosition(
        TextPosition(offset: cursorPos + placeholder.length));
  }
}
