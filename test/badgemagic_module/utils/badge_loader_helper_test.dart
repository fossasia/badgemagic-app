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

    test('a failed operation cannot block a later edit or undo it', () async {
      await withTempDir((dir) async {
        expect(await save('Demo', 'Start'), isTrue);
        final failed = FileStorage.transaction<void>(
            (_) async => throw StateError('failed write'));
        final saves = Future.wait([
          save('Demo', 'First', overwrite: true),
          save('Demo', 'Last', overwrite: true),
        ]);
        await expectLater(failed, throwsStateError);
        expect(await saves, [true, true]);
        final helper = FileHelper();
        final data = await helper.readFromFile('Demo.json');
        expect(data['messages'][0]['text'],
            await SavedBadgeProvider().converters.messageTohex('Last', false));
        expect(await BadgeTextStorage.getOriginalText('Demo.json'), 'Last');
        expect(helper.imageCacheProvider.savedBadgeCache.single.value, data);
        expect(
            await Future.wait(
                [helper.deleteFile('Demo.json'), save('Demo', 'Again')]),
            [true, true]);
        expect(await BadgeTextStorage.getOriginalText('Demo.json'), 'Again');
      });
    });

    test('reopening rolls back only the interrupted parts of a save', () async {
      await withTempDir((dir) async {
        final file = File('${dir.path}/Demo.json');
        final changed = badge.replaceFirst('aa', 'bb');
        await file.writeAsString(changed);
        final index = File('${dir.path}/badge_original_texts.json');
        const old = '{"Demo.json":"old"}';
        await index.writeAsString(old);
        final orphan = File('${dir.path}/data_partial.json');
        await orphan.writeAsString('[[1]]');
        final other = File('${dir.path}/Other.json');
        await other.writeAsString(badge);
        final journal = File('${dir.path}/.badge-undo');
        await journal.writeAsString(jsonEncode({
          'Demo.json': [badge, changed],
          'badge_original_texts.json': [old, '{"Demo.json":"new"}'],
          'data_partial.json': [null, '[[1]]'],
          'Other.json': [null, changed],
        }));
        final helper = FileHelper();
        await helper.loadImageCacheFromFiles();
        expect(await file.readAsString(), badge);
        expect(await index.readAsString(), old);
        expect(await other.readAsString(), badge);
        expect(await orphan.exists(), isFalse);
        expect(await journal.exists(), isFalse);
        expect(helper.imageCacheProvider.clipartsCache, isEmpty);
        expect(helper.imageCacheProvider.savedBadgeCache, hasLength(2));
      });
    });

    test('overlapping imports keep both data_ badges visible', () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        expect(
            await Future.wait([
              for (final name in ['data_trip', 'DATA_TRIP'])
                FileHelper().importBadgeFromJson(
                    {'name': name, 'badge': jsonDecode(badge)}),
            ]),
            [true, true]);
        await helper.getBadgeDataFiles();
        expect(helper.imageCacheProvider.savedBadgeCache.map((e) => e.key),
            unorderedEquals(['data_trip.json', 'DATA_TRIP (1).json']));
      });
    });

    test('rejects empty message lists and invalid invert flags', () async {
      await withTempDir((dir) async {
        final helper = FileHelper();
        expect(await helper.importBadgeFromJson({'messages': []}), isFalse);
        final malformed = jsonDecode(badge);
        malformed['messages'][0]['invert'] = 1;
        expect(await helper.importBadgeFromJson(malformed), isFalse);
        expect(dir.listSync(), isEmpty);
      });
    });

    test('renames cannot overwrite a competing badge or remove the source',
        () async {
      await withTempDir((dir) async {
        expect(await save('One', 'A'), isTrue);
        expect(await save('Two', 'B'), isTrue);
        final helper = FileHelper();
        expect(await helper.renameBadge('One.json', 'One'), isFalse);
        expect(
            await Future.wait([
              helper.renameBadge('One.json', 'Demo'),
              FileHelper().renameBadge('Two.json', 'Demo'),
            ]),
            [true, false]);
        expect(await helper.readFromFile('Two.json'), isNotNull);
        expect(await BadgeTextStorage.getOriginalText('Demo.json'), 'A');
        expect(await BadgeTextStorage.getOriginalText('Two.json'), 'B');
        expect(await BadgeTextStorage.getOriginalText('One.json'), isEmpty);
      });
    });

    test('edits retain animation metadata and blank slots', () async {
      await withTempDir((dir) async {
        final data = jsonDecode(badge)..['extra'] = 'preserve';
        data['messages'][0]['animationIndex'] = 2;
        data['messages'][0]['customFlag'] = true;
        final blank = {'text': [], 'mode': '0x00', 'speed': '0x10'};
        data['messages'].add(blank);
        final helper = FileHelper();
        expect(
            await helper.importBadgeFromJson({'name': 'Demo', 'badge': data}),
            isTrue);
        expect(await save('Demo', '', overwrite: true), isTrue);
        final edited = await helper.readFromFile('Demo.json');
        expect(edited['extra'], 'preserve');
        expect(edited['messages'][0]['animationIndex'], 2);
        expect(edited['messages'][0]['customFlag'], isTrue);
        expect(edited['messages'][0]['text'], isEmpty);
        expect(edited['messages'][1], blank);
      });
    });

    test('existing timestamp names and legacy messages remain editable',
        () async {
      await withTempDir((dir) async {
        final name = Platform.isWindows ? 'Demo' : 'Demo 12:34';
        final file = File('${dir.path}/$name.json');
        const content = '{"text":["aa"]}';
        await file.writeAsString(content);
        await File('${dir.path}/invalid.json').writeAsString('[[0,2]]');
        final helper = FileHelper();
        await helper.loadImageCacheFromFiles();
        expect(helper.imageCacheProvider.clipartsCache, isEmpty);
        expect(
            helper.imageCacheProvider.savedBadgeCache.single.key, '$name.json');
        expect(await file.readAsString(), content);
        expect(await save(name, 'Edit', overwrite: true), isTrue);
      });
    });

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
          'a:b',
          'bad?',
          'CON',
          'a|b',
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
        expect(await helper.deleteFile('Demo.json'), isFalse);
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
