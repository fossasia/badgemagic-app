import 'dart:convert';
import 'dart:io';
import 'package:badgemagic/others/file_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/storage/badge_loader_helper.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';
import 'package:badgemagic/utils/qr_code_helper.dart';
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
  setUp(() {
    if (!GetIt.I.isRegistered<InlineImageProvider>()) {
      GetIt.I.registerSingleton<InlineImageProvider>(InlineImageProvider());
      addTearDown(() => GetIt.I.unregister<InlineImageProvider>());
    }
  });

  group('Saving and importing badges', () {
    const badge =
        '{"messages":[{"text":["aa"],"mode":"0x00","speed":"0x10","invert":true}]}';

    setUpAll(() {
      GetIt.I.registerSingleton<FontProvider>(FontProvider());
    });

    Future<bool> save(String name, String message, {bool overwrite = false}) {
      return SavedBadgeProvider().saveBadgeData(
          name, message, false, false, false, 1, 0,
          overwrite: overwrite);
    }

    test('JSON and QR copies retain editable text without local text entries',
        () async {
      await withTempDir((dir) async {
        const text = ' Hi | Bye ';
        expect(await save('Demo', text), isTrue);
        final helper = FileHelper();
        final source = File('${dir.path}/Demo.json');
        final cached = helper.imageCacheProvider.savedBadgeCache
            .firstWhere((entry) => entry.key == 'Demo.json')
            .value;
        expect(cached.containsKey('customCliparts'), isFalse);
        await helper.importBadgeFile(source, 'Copy.json');
        final qr = QrCodeHelper.encode(cached, 'Scanned');
        expect(await helper.importBadgeFromJson(QrCodeHelper.decode(qr!)!),
            isTrue);

        for (final name in ['Copy.json', 'Scanned.json']) {
          expect(await BadgeTextStorage.getOriginalText(name), isEmpty);
          final (editable, _, saved) =
              await BadgeLoaderHelper.loadBadgeDataAndText(name);
          expect(editable, text);
          expect(saved!['messages'], cached['messages']);
        }
      });
    });

    test('JSON and QR restore only used clipart and remap local IDs on edit',
        () async {
      final helper = FileHelper();
      final images = helper.imageCacheProvider;
      void resetCache(int slots) {
        images.imageCache = {for (var i = 0; i < slots; i++) i: null};
        images.clipartsCache.clear();
        images.savedBadgeCache.clear();
      }

      await withTempDir((sender) async {
        resetCache(1);
        images.vectors = ['assets/vectors/clip_apple.svg'];
        await helper.saveImageWithName([
          [true, false, true]
        ], 'Used');
        await helper.saveImageWithName([
          [true, true]
        ], 'Unused');
        expect(await save('Demo', 'A<<01>>|<<00>><<01>>'), isTrue);
        final source = File('${sender.path}/Demo.json');
        final original = await source.readAsString();
        final badge = images.savedBadgeCache.single.value;
        expect(badge['customCliparts'], {
          '<<01>>': [
            [1, 0, 1]
          ]
        });
        final qr = QrCodeHelper.encode(badge, 'Scanned')!;

        await withTempDir((receiver) async {
          resetCache(1);
          await helper.saveImageWithName([
            [false, true]
          ], 'Existing');
          final existing = images.clipartsCache.keys.single;
          await helper.importBadgeFile(source, 'Copy.json');
          expect(images.clipartsCache, hasLength(2));
          expect(await helper.importBadgeFromJson(QrCodeHelper.decode(qr)!),
              isTrue);
          expect(images.clipartsCache, hasLength(2));
          expect(await helper.readFromFile(existing), [
            [0, 1]
          ]);
          expect(await source.readAsString(), original);
          final (text, _, _) =
              await BadgeLoaderHelper.loadBadgeDataAndText('Copy.json');
          expect(text, 'A<<02>>|<<00>><<02>>');

          // A rebuilt cache can assign different IDs, including three digits.
          resetCache(100);
          await helper.loadImageCacheFromFiles();
          final restored =
              images.clipartsCache.keys.singleWhere((k) => k != existing);
          final index = (images.clipartKey(restored) as List)[1];
          for (final name in ['Copy.json', 'Scanned.json']) {
            final file = File('${receiver.path}/$name');
            final before = await file.readAsString();
            final (editable, _, saved) =
                await BadgeLoaderHelper.loadBadgeDataAndText(name);
            expect(editable, 'A<<$index>>|<<00>><<$index>>');
            expect(saved!['messages'], badge['messages']);
            expect(await file.readAsString(), before);
            expect(await save(name.split('.').first, editable, overwrite: true),
                isTrue);
            final updated = await helper.readFromFile(name);
            expect(updated['messages'], badge['messages']);
          }
          expect(images.clipartsCache, hasLength(2));
        });
      });
    });

    test('invalid embedded clipart cannot leave partial imports', () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final data = jsonDecode(badge)
          ..['originalText'] = '<<60>><<61>>'
          ..['customCliparts'] = {
            '<<60>>': [
              [1]
            ],
            '<<61>>': [
              [0, 2]
            ],
          };
        expect(await helper.importBadgeFromJson(data), isFalse);
        expect(dir.listSync(), isEmpty);

        // A filesystem error after the clipart write must roll it back too.
        data['originalText'] = '<<60>>';
        expect(
            await helper.importBadgeFromJson({
              'name': 'x' * 300,
              'badge': data,
            }),
            isFalse);
        expect(dir.listSync(), isEmpty);
        expect(helper.imageCacheProvider.clipartsCache, isEmpty);
        expect(helper.imageCacheProvider.imageCache, isEmpty);
      });
    });

    test('importing clipart keeps legacy symbols in place after restart',
        () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final images = helper.imageCacheProvider;
        final original = File('${dir.path}/data_original.json');
        await original.writeAsString('[[1,0,1]]');
        await original.setLastModified(DateTime(2020));
        images.imageCache = {0: null};
        await helper.loadImageCacheFromFiles();
        const text = 'A<<01>>';
        final expected =
            await SavedBadgeProvider().converters.messageTohex(text, false);
        final old = File('${dir.path}/Old.json');
        final data = jsonDecode(badge);
        data['messages'][0]['text'] = expected;
        final content = jsonEncode(data);
        await old.writeAsString(content);
        await BadgeTextStorage.saveOriginalText('Old.json', text);

        final incoming = jsonDecode(badge)
          ..['originalText'] = '<<01>>'
          ..['customCliparts'] = {
            '<<01>>': [
              [1, 1, 1]
            ]
          };
        expect(await helper.importBadgeFromJson(incoming), isTrue);
        images.imageCache = {0: null};
        await helper.loadImageCacheFromFiles();
        final (editable, _, _) =
            await BadgeLoaderHelper.loadBadgeDataAndText('Old.json');
        expect(
            await SavedBadgeProvider().converters.messageTohex(editable, false),
            expected);
        expect(await old.readAsString(), content);
        expect(await original.readAsString(), '[[1,0,1]]');
        expect(images.clipartsCache, hasLength(2));
      });
    });

    test('missing imported symbols never pick up personal clipart', () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final images = helper.imageCacheProvider;
        images.imageCache[0] = null;
        images.vectors = ['assets/vectors/clip_apple.svg'];
        await helper.saveImageWithName([
          [true, false, true]
        ], 'Personal');
        final incoming = jsonDecode(badge)..['originalText'] = 'A<<01>><<00>>';
        expect(
            await helper
                .importBadgeFromJson({'name': 'Copy', 'badge': incoming}),
            isTrue);
        final (text, _, _) =
            await BadgeLoaderHelper.loadBadgeDataAndText('Copy.json');
        expect(text, 'A?<<00>>');
        expect(await helper.readFromFile('Copy.json'), incoming);
        expect(await save('Copy', text, overwrite: true), isTrue);
        final updated = await helper.readFromFile('Copy.json');
        expect(updated.containsKey('customCliparts'), isFalse);
        incoming['customCliparts'] = {
          '<<02>>': [
            [1]
          ]
        };
        incoming['originalText'] = '<<02>><<01>>';
        expect(await helper.editableBadgeText(null, incoming), '<<02>>?');
      });
    });

    test('a deleted symbol stays editable without recreating the library file',
        () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final images = helper.imageCacheProvider;
        await helper.saveImageWithName([
          [true, false, true]
        ], 'Example');
        final name = images.clipartsCache.keys.single;
        expect(await save('Demo', 'A<<00>>'), isTrue);
        await helper.deleteFile(name);
        images.removeFromCache(name);
        final (text, _, original) =
            await BadgeLoaderHelper.loadBadgeDataAndText('Demo.json');
        expect(images.clipartsCache, isEmpty);
        expect(dir.listSync(), hasLength(2));
        expect(await save('Demo', text, overwrite: true), isTrue);
        final updated = await helper.readFromFile('Demo.json');
        expect(updated['messages'], original!['messages']);
        expect(updated['customCliparts'], original['customCliparts']);
      });
    });

    test(
        'embedded text takes priority and invalid metadata falls back without rewriting',
        () async {
      await withTempDir((dir) async {
        const name = 'Demo.json';
        final file = File('${dir.path}/$name');
        await BadgeTextStorage.saveOriginalText(name, 'Local');
        for (final value in ['Héllo', '  ', 42, null]) {
          final data = jsonDecode(badge)..['originalText'] = value;
          final content = jsonEncode(data);
          await file.writeAsString(content);
          final (text, _, _) =
              await BadgeLoaderHelper.loadBadgeDataAndText(name);
          expect(text, value == 'Héllo' ? 'Héllo' : 'Local');
          expect(await file.readAsString(), content);
        }
        expect(await BadgeTextStorage.getOriginalText(name), 'Local');
      });
    });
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
}
