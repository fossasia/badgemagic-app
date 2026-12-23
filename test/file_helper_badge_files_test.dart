import 'dart:convert';
import 'dart:io';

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

final String _badgeJson = jsonEncode({
  'messages': [
    {
      'text': ['00'],
      'flash': false,
      'marquee': false,
      'speed': '0x00',
      'mode': '0x00',
    }
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late PathProviderPlatform oldProvider;

  setUpAll(() {
    if (!GetIt.I.isRegistered<InlineImageProvider>()) {
      GetIt.I.registerSingleton<InlineImageProvider>(InlineImageProvider());
    }
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('badgemagic_files_');
    oldProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    // Two badges whose names contain "data_", like the cliparts do.
    await File('${dir.path}/sensor_data_1.json').writeAsString(_badgeJson);
    await File('${dir.path}/data_logger.json').writeAsString(_badgeJson);
  });

  tearDown(() async {
    PathProviderPlatform.instance = oldProvider;
    await dir.delete(recursive: true);
  });

  test('badges with "data_" in the name are listed as saved badges', () async {
    await File('${dir.path}/data_1700000000000_abc.json')
        .writeAsString(jsonEncode([
      [1, 0],
      [0, 1],
    ]));
    final helper = FileHelper();

    await helper.getBadgeDataFiles();

    final names = helper.imageCacheProvider.savedBadgeCache
        .map((entry) => entry.key)
        .toList()
      ..sort();
    expect(names, ['data_logger.json', 'sensor_data_1.json']);
  });

  test('clipart cache skips badges with "data_" in the name', () async {
    await File('${dir.path}/data_1700000000000_abc.json')
        .writeAsString(jsonEncode([
      [1, 0],
      [0, 1],
    ]));
    final helper = FileHelper();

    await helper.generateClipartCache();

    expect(helper.imageCacheProvider.clipartsCache.keys,
        ['data_1700000000000_abc.json']);
  });

  test('loading the image cache does not fail on such badges', () async {
    final helper = FileHelper();

    await expectLater(helper.loadImageCacheFromFiles(), completes);
  });
}
