import 'dart:convert';
import 'dart:io';
import 'package:badgemagic/others/file_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:badgemagic/storage/badge_loader_helper.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:get_it/get_it.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';

// Mocks for path_provider to use a temp directory for tests
typedef TestCallback = Future<void> Function(Directory tempDir);
Future<void> withTempDir(TestCallback callback) async {
  final tempDir = await Directory.systemTemp.createTemp('badgemagic_test_');
  final oldProvider = PathProviderPlatform.instance;
  PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
  try {
    await callback(tempDir);
  } finally {
    PathProviderPlatform.instance = oldProvider;
    await tempDir.delete(recursive: true);
  }
}

class _FakePathProvider extends PathProviderPlatform {
  final String path;
  _FakePathProvider(this.path);
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Register a dummy InlineImageProvider so FileHelper/GetIt works in tests.
  setUpAll(() {
    if (!GetIt.I.isRegistered<InlineImageProvider>()) {
      GetIt.I.registerSingleton<InlineImageProvider>(InlineImageProvider());
    }
  });

  group('BadgeLoaderHelper', () {
    test('loads badge data and original text correctly', () async {
      await withTempDir((dir) async {
        // Arrange
        final badgeFilename = 'badge1.json';
        final badgeData =
            '{"messages":[{"text":["Test123"],"flash":true,"marquee":false,"mode":"0","speed":"1"}],"invert":true}';
        final badgeFile = File('${dir.path}/$badgeFilename');
        await badgeFile.writeAsString(badgeData);
        await BadgeTextStorage.saveOriginalText(badgeFilename, 'Test123');

        // Act
        final (text, data, map) =
            await BadgeLoaderHelper.loadBadgeDataAndText(badgeFilename);

        // Assert
        expect(text, 'Test123');
        expect(data.messages[0].text, isA<List<String>>());
        expect(data.messages[0].text[0], 'Test123');
        expect(map!['invert'], true);
      });
    });

    test('falls back to Hello if original text missing', () async {
      await withTempDir((dir) async {
        final badgeFilename = 'badge2.json';
        final badgeData =
            '{"messages":[{"text":["FallbackTest"],"flash":false,"marquee":true,"mode":"1","speed":"2"}],"invert":false}';
        final badgeFile = File('${dir.path}/$badgeFilename');
        await badgeFile.writeAsString(badgeData);
        // Do NOT save original text

        final (text, data, map) =
            await BadgeLoaderHelper.loadBadgeDataAndText(badgeFilename);
        expect(text, 'Hello');
        expect(data.messages[0].text, isA<List<String>>());
        expect(data.messages[0].text[0], 'FallbackTest');
        expect(map!['invert'], false);
      });
    });

    test('throws if badge file missing', () async {
      await withTempDir((dir) async {
        final badgeFilename = 'doesnotexist.json';
        expect(
          () async =>
              await BadgeLoaderHelper.loadBadgeDataAndText(badgeFilename),
          throwsException,
        );
      });
    });

    test('parses animation mode from int and string', () {
      expect(BadgeLoaderHelper.parseAnimationMode(1), 1);
      expect(BadgeLoaderHelper.parseAnimationMode('1'), 1);
      expect(BadgeLoaderHelper.parseAnimationMode('BadgeMode.left'), 0);
      expect(BadgeLoaderHelper.parseAnimationMode('BadgeMode.right'), 1);
      expect(BadgeLoaderHelper.parseAnimationMode('BadgeMode.fixed'), 4);
      expect(BadgeLoaderHelper.parseAnimationMode('unknown'), 0);
    });
  });

  group('Saved file identification', () {
    const badge = '{"messages":[{"text":["00"],"mode":"0","speed":"1"}]}';

    test('badge lists use JSON content even for names containing data_',
        () async {
      await withTempDir((dir) async {
        const names = ['Hello.json', 'sensor_data_1.json', 'data_logger.json'];
        for (final name in names) {
          await File('${dir.path}/$name').writeAsString(badge);
        }
        await File('${dir.path}/badge_original_texts.json')
            .writeAsString('{"Hello.json":"Hello"}');
        await File('${dir.path}/other.json')
            .writeAsString('{"messages":"bad"}');
        await File('${dir.path}/data_heart.json').writeAsString('[[1]]');

        final helper = FileHelper();
        final provider = helper.imageCacheProvider;
        await helper.getBadgeDataFiles();
        expect(
            provider.savedBadgeCache.map((e) => e.key), unorderedEquals(names));
        await provider.reloadSavedBadgeCache();
        expect(
            provider.savedBadgeCache.map((e) => e.key), unorderedEquals(names));
      });
    });

    test('legacy messages are wrapped only in memory on both reload paths',
        () async {
      await withTempDir((dir) async {
        const original = '{"text":["aa"],"invert":true,"animationIndex":3}';
        final file = File('${dir.path}/legacy.json');
        await file.writeAsString(original);
        await File('${dir.path}/other.json').writeAsString('{"text":[null]}');
        final helper = FileHelper();
        final provider = helper.imageCacheProvider;
        for (final reload in [
          helper.getBadgeDataFiles,
          provider.reloadSavedBadgeCache
        ]) {
          await reload();
          final entry = provider.savedBadgeCache.single;
          expect(entry.key, 'legacy.json');
          expect(entry.value['messages'].single['invert'], isTrue);
          expect(
              helper.jsonToData(entry.value).messages.single.animationIndex, 3);
        }
        final (_, data, saved) =
            await BadgeLoaderHelper.loadBadgeDataAndText('legacy.json');
        expect(data.messages.single.text, ['aa']);
        final legacy = helper.jsonToData({
          'text': ['aa'],
          'speed': null,
          'mode': null
        });
        expect(legacy.messages.single.speed, data.messages.single.speed);
        expect(legacy.messages.single.mode, data.messages.single.mode);
        expect(saved!['messages'].single['invert'], isTrue);
        expect(await file.readAsString(), original);
      });
    });

    test('startup indexes only valid clipart and preserves the original files',
        () async {
      await withTempDir((dir) async {
        const files = {
          'data_heart_123.json': '[[0,1],[1,0]]',
          'star.json': '[[1,1]]',
          'data_broken.json': '{',
          'data_empty.json': '[]',
          'data_ragged.json': '[[1,0],[1]]',
          'data_invalid_pixel.json': '[[1,2]]',
          'data_negative_pixel.json': '[[-1]]',
          'data_bad_pixel.json': '[[1,"x"]]',
          'data_badge.json': badge,
          'empty_badge.json': '{"messages":[]}',
          'broken_badge.json': '{"messages":[null]}',
          'badge_original_texts.json': '{"data_badge.json":"Hello"}',
        };
        for (final entry in files.entries) {
          await File('${dir.path}/${entry.key}').writeAsString(entry.value);
        }

        final helper = FileHelper();
        await helper.loadImageCacheFromFiles();
        final provider = helper.imageCacheProvider;
        expect(provider.savedBadgeCache.single.key, 'data_badge.json');
        const cliparts = ['data_heart_123.json', 'star.json'];
        expect(provider.clipartsCache.keys, unorderedEquals(cliparts));
        expect(
            provider.imageCache.keys.whereType<List>().map((key) => key.first),
            unorderedEquals(cliparts));
        expect(dir.listSync().map((file) => file.uri.pathSegments.last),
            unorderedEquals([...files.keys, '.clipart-ids']));
        final index = File('${dir.path}/.clipart-ids');
        expect(
            jsonDecode(await index.readAsString()), unorderedEquals(cliparts));
        for (final entry in files.entries) {
          expect(await File('${dir.path}/${entry.key}').readAsString(),
              entry.value);
        }
      });
    });
  });
}
