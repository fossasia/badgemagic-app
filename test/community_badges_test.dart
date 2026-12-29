import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/models/community_badge.dart';
import 'package:badgemagic/models/speed.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/community_badge_converter.dart';
import 'package:badgemagic/others/community_badge_repository.dart';
import 'package:badgemagic/others/globals.dart' as globals;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/community_badge_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/community_badges_screen.dart';
import 'package:badgemagic/view/widgets/badge_frames_preview.dart';
import 'package:badgemagic/view/widgets/community_badge_card.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String path;

  _FakePathProvider(this.path);

  @override
  Future<String?> getApplicationDocumentsPath() async => '$path/documents';

  @override
  Future<String?> getApplicationCachePath() async => '$path/cache';
}

/// Lights the first and the last column, and one more column per frame.
bool _isLit(int frame, int x) => x == 0 || x == 43 || x == 10 + frame;

/// The pixels that are off are transparent white.
Uint8List _png({int width = 44, int height = 11, int frames = 2}) {
  final image =
      img.Image(width: width * frames, height: height, numChannels: 4);
  for (final pixel in image) {
    final lit = _isLit(pixel.x ~/ width, pixel.x % width);
    pixel.setRgba(255, 255, 255, lit ? 255 : 0);
  }
  return img.encodePng(image);
}

Map<String, dynamic> _entry(String id, {String? name, String? file}) => {
      'id': id,
      'name': name ?? 'Design $id',
      'file': file ?? 'designs/test/$id.png',
      'author': 'tester',
      'license': 'Apache-2.0',
      'speed': 5,
    };

String _index(List<Map<String, dynamic>> designs) =>
    jsonEncode({'version': 1, 'designs': designs});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('community_badges_test');
    Directory('${root.path}/documents').createSync();
    Directory('${root.path}/cache').createSync();
    PathProviderPlatform.instance = _FakePathProvider(root.path);
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
  });

  tearDown(() async {
    await GetIt.instance.reset();
    root.deleteSync(recursive: true);
  });

  MockClient online(String index) =>
      MockClient((request) async => request.url.path.endsWith('index.json')
          ? http.Response(index, 200)
          : http.Response.bytes(_png(), 200));
  final offline =
      MockClient((_) async => throw const SocketException('offline'));

  group('index', () {
    test('the bundled index lists only valid designs', () {
      final source = File('assets/community/index.json').readAsStringSync();
      final entries = (jsonDecode(source) as Map)['designs'] as List;

      expect(entries, isNotEmpty);
      expect(CommunityBadgeRepository.parseIndex(source),
          hasLength(entries.length));
    });

    test('unsafe and duplicate entries are skipped', () {
      final badges = CommunityBadgeRepository.parseIndex(_index([
        _entry('good'),
        _entry('good', name: 'Duplicate'),
        _entry('../escape'),
        _entry('bad-name', name: '../escape'),
        _entry('bad-file', file: 'designs/../../escape.png'),
        _entry('bad-host', file: 'https://example.com/a.png'),
        {'id': 'incomplete'},
      ]));

      expect(badges.map((badge) => badge.name), ['Design good']);
    });

    test('the downloaded index is used again when offline', () async {
      final index = _index([_entry('one')]);
      await CommunityBadgeRepository(client: online(index)).loadIndex();
      final badges =
          await CommunityBadgeRepository(client: offline).loadIndex();

      expect(badges.single.id, 'one');
    });

    test('the bundled index is used without a connection or cache', () async {
      final badges =
          await CommunityBadgeRepository(client: offline).loadIndex();

      expect(badges.map((badge) => badge.id), contains('nyan-cat'));
    });
  });

  group('designs', () {
    test('every pixel survives the conversion to a saved badge', () {
      final frames = CommunityBadgeConverter.decode(_png(frames: 3));
      final message =
          CommunityBadgeConverter.toBadgeData(frames, Speed.five).messages[0];
      final grid = hexStringToBool(message.text.join());

      expect(grid, hasLength(11));
      for (final row in grid) {
        expect(row, [
          for (var f = 0; f < 3; f++)
            for (var x = 0; x < 48; x++) x < 44 && _isLit(f, x),
        ]);
      }
    });

    test('designs for other badge sizes are rejected', () {
      expect(() => CommunityBadgeConverter.decode(_png(width: 48, height: 12)),
          throwsFormatException);
      expect(() => CommunityBadgeConverter.decode(_png(frames: 124)),
          throwsFormatException);
      expect(() => CommunityBadgeConverter.decode(Uint8List(0)),
          throwsA(anything));
    });

    test('a downloaded design is available offline', () async {
      final badge = CommunityBadge.fromJson(_entry('one'));
      await CommunityBadgeRepository(client: online('')).loadFrames(badge);

      expect(await CommunityBadgeRepository(client: offline).loadFrames(badge),
          hasLength(2));
    });
  });

  test('adding a design keeps a saved badge with the same name', () async {
    final existing = File('${root.path}/documents/Design one.json')
      ..writeAsStringSync('{"messages": []}');
    final provider = CommunityBadgeProvider(
        repository:
            CommunityBadgeRepository(client: online(_index([_entry('one')]))));
    await provider.load();

    expect(await provider.save(provider.badges.single), isTrue);
    expect(existing.readAsStringSync(), '{"messages": []}');
    expect(File('${root.path}/documents/Design one (1).json').existsSync(),
        isTrue);
    expect(
        GetIt.instance<InlineImageProvider>()
            .savedBadgeCache
            .map((entry) => entry.key),
        contains('Design one (1).json'));
    provider.dispose();
  });

  test('a saved design is recognized until its badge is deleted', () async {
    final badge = CommunityBadge.fromJson(_entry('one'));
    Future<bool> isSavedAfterRestart() async {
      final provider = CommunityBadgeProvider(
          repository: CommunityBadgeRepository(
              client: online(_index([_entry('one')]))));
      await provider.load();
      await provider.framesOf(badge);
      final isSaved = provider.isSaved(badge);
      if (!isSaved) await provider.save(badge);
      provider.dispose();
      return isSaved;
    }

    expect(await isSavedAfterRestart(), isFalse);
    final file = File('${root.path}/documents/Design one.json');
    final renamed = file.renameSync('${root.path}/documents/My badge.json');
    expect(await isSavedAfterRestart(), isTrue);
    renamed.deleteSync();
    expect(await isSavedAfterRestart(), isFalse);
  });

  Future<void> pumpScreen(WidgetTester tester, http.Client client,
      {Size size = const Size(360, 780), double textScale = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AnimationBadgeProvider(),
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            scaffoldMessengerKey: globals.scaffoldMessengerKey,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: CommunityBadgesScreen(
              createProvider: () => CommunityBadgeProvider(
                  repository: CommunityBadgeRepository(client: client)),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a design can be previewed and added', (tester) async {
    await pumpScreen(tester, online(_index([_entry('one')])));
    await _pumpUntilFound(tester, find.byType(BadgeFramesPreview));
    expect(find.text('2 frames'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add));
    await _pumpUntilFound(tester, find.byIcon(Icons.check));
    await _pumpUntilFound(tester, find.text('Added to Saved Badges'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed preview can be retried', (tester) async {
    var isOnline = false;
    await pumpScreen(
      tester,
      MockClient((request) async {
        if (request.url.path.endsWith('index.json')) {
          return http.Response(_index([_entry('one')]), 200);
        }
        return isOnline
            ? http.Response.bytes(_png(), 200)
            : http.Response('', 500);
      }),
    );
    await _pumpUntilFound(tester, find.byIcon(Icons.refresh));
    expect(find.byType(BadgeFramesPreview), findsNothing);

    isOnline = true;
    await tester.tap(find.byIcon(Icons.refresh));
    await _pumpUntilFound(tester, find.byType(BadgeFramesPreview));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cards share a row on wide screens', (tester) async {
    final client = online(_index([_entry('one'), _entry('two')]));
    await pumpScreen(tester, client, size: const Size(800, 600));

    await _pumpUntilFound(tester, find.byType(BadgeFramesPreview));
    final cards = find.byType(CommunityBadgeCard);
    expect(
        tester.getTopLeft(cards.at(0)).dy, tester.getTopLeft(cards.at(1)).dy);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('large text does not overflow on small phones', (tester) async {
    await pumpScreen(tester, online(_index([_entry('one')])),
        size: const Size(320, 568), textScale: 2);

    await _pumpUntilFound(tester, find.byType(BadgeFramesPreview));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

/// Lets real file access finish between the frames, until [finder] matches.
Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 250 && finder.evaluate().isEmpty; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(finder, findsWidgets);
}
