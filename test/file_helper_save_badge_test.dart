import 'dart:io';

import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/models/messages.dart';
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

  setUpAll(() {
    if (!GetIt.I.isRegistered<InlineImageProvider>()) {
      GetIt.I.registerSingleton<InlineImageProvider>(InlineImageProvider());
    }
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('badgemagic_save_test_');
    oldProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    GetIt.I<InlineImageProvider>().savedBadgeCache.clear();
  });

  tearDown(() async {
    PathProviderPlatform.instance = oldProvider;
    await tempDir.delete(recursive: true);
  });

  Data badge() => Data(messages: [
        Message(text: ['00']),
      ]);

  group('FileHelper.hasPathSeparator', () {
    test('finds a slash or a backslash', () {
      expect(FileHelper.hasPathSeparator('27/12 talk'), isTrue);
      expect(FileHelper.hasPathSeparator(r'27\12 talk'), isTrue);
    });

    test('accepts other names', () {
      expect(FileHelper.hasPathSeparator('27-12 talk'), isFalse);
      expect(FileHelper.hasPathSeparator('Badge 2026-12-27 10:00:00.000'),
          isFalse);
    });
  });

  group('FileHelper.saveBadgeData', () {
    test('returns true and writes the badge', () async {
      final saved =
          await FileHelper().saveBadgeData(badge(), '27-12 talk', false);

      expect(saved, isTrue);
      expect(File('${tempDir.path}/27-12 talk.json').existsSync(), isTrue);
      expect(
        GetIt.I<InlineImageProvider>().savedBadgeCache.map((e) => e.key),
        contains('27-12 talk.json'),
      );
    });

    test('returns false when the file cannot be written', () async {
      final saved =
          await FileHelper().saveBadgeData(badge(), '27/12 talk', false);

      expect(saved, isFalse);
      expect(tempDir.listSync(), isEmpty);
      expect(GetIt.I<InlineImageProvider>().savedBadgeCache, isEmpty);
    });
  });
}
