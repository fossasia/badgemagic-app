import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String path;
  _FakePathProvider(this.path);
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform oldProvider;
  late InlineImageProvider images;

  // A 3 columns wide drawing in the middle of the 44x11 canvas.
  final canvas = List.generate(
      11, (_) => List.generate(44, (column) => column >= 20 && column < 23));
  final rows = [
    for (final row in canvas) [for (final lit in row) lit ? 1 : 0]
  ];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('badgemagic_clipart_test_');
    oldProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    images = InlineImageProvider()..isCacheInitialized = true;
    GetIt.I.registerSingleton<InlineImageProvider>(images);
  });

  tearDown(() async {
    PathProviderPlatform.instance = oldProvider;
    await GetIt.I.reset();
    await tempDir.delete(recursive: true);
  });

  Future<int> cachedImageWidth() async {
    final codec =
        await ui.instantiateImageCodec(images.imageCache.values.single!);
    return (await codec.getNextFrame()).image.width;
  }

  test('a new named clipart is shown without its empty side columns', () async {
    await FileHelper().saveImageWithName(canvas, 'bar');

    // The file keeps the whole canvas, so editing shows the drawing in place.
    final file = tempDir
        .listSync()
        .whereType<File>()
        .singleWhere((file) => file.path.endsWith('.json'));
    expect(jsonDecode(await file.readAsString()), rows);
    expect(await cachedImageWidth(), 3);
  });

  test('a clipart saved with empty side columns is shown without them',
      () async {
    File('${tempDir.path}/data_bar_1.json').writeAsStringSync(jsonEncode(rows));

    await FileHelper().loadImageCacheFromFiles();

    expect(await cachedImageWidth(), 3);
  });

  test('an edited clipart keeps its place on the canvas', () async {
    final file = File('${tempDir.path}/data_bar_1.json')
      ..writeAsStringSync(jsonEncode(rows));
    final moved = [
      for (final row in rows) [0, ...row.take(43)]
    ];

    expect(await FileHelper().updateClipart('data_bar_1.json', moved), isTrue);

    expect(jsonDecode(await file.readAsString()), moved);
    expect(await cachedImageWidth(), 3);
  });

  test('a blank clipart can still be loaded', () async {
    final blank = List.generate(11, (_) => List.filled(44, 0));
    File('${tempDir.path}/data_blank_1.json')
        .writeAsStringSync(jsonEncode(blank));

    await FileHelper().loadImageCacheFromFiles();

    expect(images.imageCache.keys.single, ['data_blank_1.json', 0]);
    expect(await cachedImageWidth(), 44);
  });
}
