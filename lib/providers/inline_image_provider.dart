import 'dart:ui' as ui;

import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/image_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class InlineImageProvider extends ChangeNotifier {
  InlineImageProvider();

  // Share the library but keep cursor, controller and frame selection local.
  InlineImageProvider.forEditor(InlineImageProvider library) {
    _library = library;
    vectors = library.vectors;
    imageCache = library.imageCache;
    clipartsCache = library.clipartsCache;
    library.addListener(_onLibraryChanged);
  }

  InlineImageProvider? _library;

  void _onLibraryChanged() => notifyListeners();

  @override
  void dispose() {
    _library?.removeListener(_onLibraryChanged);
    message.dispose();
    super.dispose();
  }

  static final placeholderPattern = RegExp(r'<<(\d+)>>');

  static String placeholderFor(int index) =>
      '<<${index.toString().padLeft(2, '0')}>>';

  Future<void> reloadSavedBadgeCache() async {
    savedBadgeCache = await FileHelper.readBadgeFiles();
    notifyListeners();
  }

  bool isCacheInitialized = false;

  List<MapEntry<String, Map<String, dynamic>>> savedBadgeCache = [];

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
      rethrow;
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

  Object? clipartKey(String filename) => imageCache.keys
      .whereType<List>()
      .where((key) => key.length > 1 && key.first == filename)
      .firstOrNull;

  Object? imageKeyForIndex(int index) => imageCache.keys
      .where((key) =>
          key == index || (key is List && key.length > 1 && key[1] == index))
      .firstOrNull;

  // Library keys hold a filename. A badge can also supply its own pixels
  // after the user removes the corresponding file from the library.
  List<List<int>>? clipartPixels(List key) {
    final source = key.first;
    return source is List<List<int>> ? source : clipartsCache[source];
  }

  void removeFromCache(String filename) {
    clipartsCache.remove(filename);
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
    isCacheInitialized = false;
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
    final placeholder = placeholderFor(index);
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
