import 'dart:convert';
import 'dart:io';
import 'package:badgemagic/others/file_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:badgemagic/others/file_storage.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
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

    test('invalid names and failed writes leave no badge or original text',
        () async {
      await withTempDir((dir) async {
        for (final name in [
          '',
          '   ',
          '.',
          '..',
          '27/12 talk',
          r'a\b',
          'badge_original_texts'
        ]) {
          expect(await save(name, 'Hi'), isFalse, reason: name);
        }
        expect(dir.listSync(), isEmpty);
        final target = await Directory('${dir.path}/Busy.json').create();
        expect(await save('Busy', 'Hi'), isFalse);
        expect(dir.listSync().single.path, target.path);
      });
    });

    test('only an explicit overwrite replaces a badge and its original text',
        () async {
      await withTempDir((dir) async {
        expect(await save('Demo', 'Hi'), isTrue);
        final file = File('${dir.path}/Demo.json');
        final previous = await file.readAsString();
        expect(await save('demo', 'Bye'), isFalse);
        await expectLater(FileStorage.write('Demo.json', 'replacement'),
            throwsA(isA<FileSystemException>()));
        expect(await file.readAsString(), previous);
        expect(await BadgeTextStorage.getOriginalText('Demo.json'), 'Hi');
        expect(await save('Demo', 'Bye', overwrite: true), isTrue);
        expect(await file.readAsString(), isNot(previous));
        expect(await BadgeTextStorage.getOriginalText('Demo.json'), 'Bye');
        expect(await FileHelper().renameBadge('Demo.json', 'New'), isTrue);
        expect(await BadgeTextStorage.getOriginalText('New.json'), 'Bye');
        expect(dir.listSync(), hasLength(2));
      });
    });

    test('overlapping saves keep both original texts', () async {
      await withTempDir((dir) async {
        expect(await Future.wait([save('One', 'Hi'), save('Two', 'Bye')]),
            [true, true]);
        expect(await BadgeTextStorage.getOriginalText('One.json'), 'Hi');
        expect(await BadgeTextStorage.getOriginalText('Two.json'), 'Bye');
      });
    });

    test('one invalid original text does not block unrelated reads and writes',
        () async {
      await withTempDir((dir) async {
        final file = File('${dir.path}/badge_original_texts.json');
        const content = '{"Good.json":"Good","Old.json":null,"Extra.json":42}';
        await file.writeAsString(content);
        expect(await BadgeTextStorage.getOriginalText('Good.json'), 'Good');
        expect(await BadgeTextStorage.getOriginalText('Old.json'), isEmpty);
        expect(await file.readAsString(), content);
        expect(await save('New', 'Hi'), isTrue);
        expect(jsonDecode(await file.readAsString()), {
          ...jsonDecode(content) as Map,
          'New.json': 'Hi',
        });
      });
    });

    test('damaged original-text storage leaves previous files and cache intact',
        () async {
      await withTempDir((dir) async {
        final file = File('${dir.path}/Demo.json');
        await file.writeAsString(badge);
        final texts = File('${dir.path}/badge_original_texts.json');
        await texts.writeAsString('{');
        final helper = FileHelper();
        await helper.getBadgeDataFiles();
        expect(await save('Demo', 'Hi', overwrite: true), isFalse);
        expect(await save('New', 'Hi'), isFalse);
        expect(await helper.renameBadge('Demo.json', 'New'), isFalse);
        expect(await file.readAsString(), badge);
        expect(await texts.readAsString(), '{');
        expect(dir.listSync(), hasLength(2));
        expect(helper.imageCacheProvider.savedBadgeCache.single.value,
            jsonDecode(badge));
      });
    });

    test('JSON and GIF imports keep the original and choose the next suffix',
        () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final original = File('${dir.path}/Demo.json');
        await original.writeAsString(badge);
        await BadgeTextStorage.saveOriginalText('Demo.json', 'Hi');
        final source = File('${dir.path}/source');
        final incoming = badge.replaceFirst('aa', 'ff');
        await source.writeAsString(incoming);
        await helper.importBadgeFile(source, 'Demo.JSON');
        await helper.importBadgeFile(File('assets/gifs/ghost.gif'), 'Demo.GIF');
        expect(await original.readAsString(), badge);
        expect(await BadgeTextStorage.getOriginalText('Demo.json'), 'Hi');
        expect(
            jsonDecode(await File('${dir.path}/Demo (1).json').readAsString()),
            jsonDecode(incoming));
        final gif = await helper.readFromFile('Demo (2).json');
        expect(gif['messages'][0]['mode'], '0x05');
        expect(gif['messages'][0]['text'], isNotEmpty);
      });
    });

    test('a reused filename cannot lend old text to an imported badge',
        () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        expect(await save('Demo', 'Previous'), isTrue);
        await helper.deleteFile('Demo.json');
        expect(
            await helper.importBadgeFromJson({
              'name': 'Demo',
              'badge': jsonDecode(badge),
            }),
            isTrue);
        final (text, _, _) =
            await BadgeLoaderHelper.loadBadgeDataAndText('Demo.json');
        expect(text, isNot('Previous'));

        // A deletion before the update may already have left orphaned text.
        await BadgeTextStorage.saveOriginalText('Old.json', 'Unrelated');
        await helper.importBadgeFile(File('${dir.path}/Demo.json'), 'Old.json');
        expect(await helper.readFromFile('Old (1).json'), jsonDecode(badge));
        expect(await BadgeTextStorage.getOriginalText('Old.json'), 'Unrelated');
      });
    });

    test('imports respect eight slots and editing preserves the other seven',
        () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final messages = List.generate(
            8,
            (i) => <String, dynamic>{
                  'mode': '0x00',
                  'speed': '0x10',
                  'invert': true,
                  'text': ['0$i'],
                });
        final data = {
          'name': 'Multi',
          'badge': {'messages': messages}
        };
        messages.add(messages.first);
        expect(await helper.importBadgeFromJson(data), isFalse);
        expect(dir.listSync(), isEmpty);
        messages.removeLast();
        expect(await helper.importBadgeFromJson(data), isTrue);
        expect(await save('Multi', 'Hi', overwrite: true), isTrue);
        final edited = await helper.readFromFile('Multi.json');
        expect(edited['messages'][0]['text'], isNot(messages.first['text']));
        expect(edited['messages'].skip(1), messages.skip(1));
      });
    });

    test('invalid imports and badge overwrites cannot replace clipart',
        () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final file = File('${dir.path}/Demo.json');
        await file.writeAsString('[[1]]');
        expect(await save('Demo', 'Hi', overwrite: true), isFalse);
        final invalid = jsonDecode(badge.replaceFirst('aa', 'zz'));
        expect(await helper.importBadgeFromJson(invalid), isFalse);
        await expectLater(
            helper.importBadgeFile(file, 'Demo.json'), throwsFormatException);
        expect(await file.readAsString(), '[[1]]');
        expect(dir.listSync(), hasLength(1));
      });
    });

    test('QR import preserves fields and avoids case-insensitive collisions',
        () async {
      await withTempDir((dir) async {
        final original = File('${dir.path}/Demo.json');
        await original.writeAsString('original');
        final helper = FileHelper();
        final result = await helper.importBadgeFromJson({
          'name': ' demo ',
          'badge': jsonDecode(badge),
        });
        expect(result, isTrue);
        expect(await original.readAsString(), 'original');
        final copy = File('${dir.path}/demo (1).json');
        expect(jsonDecode(await copy.readAsString()), jsonDecode(badge));
      });
    });

    test('rename and QR import reject unsafe and reserved names', () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        final original = File('${dir.path}/Demo.json');
        await original.writeAsString(badge);
        for (final name in ['27/12 talk', r'a\b', 'Badge_Original_Texts']) {
          expect(await helper.renameBadge('Demo.json', name), isFalse);
          expect(
              await helper.importBadgeFromJson({
                'name': name,
                'badge': jsonDecode(badge),
              }),
              isFalse);
        }
        expect(await original.readAsString(), badge);
        expect(dir.listSync(), hasLength(1));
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
