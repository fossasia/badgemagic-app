import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/providers/usb_transfer_provider.dart';
import 'package:badgemagic/storage/badge_loader_helper.dart';
import 'package:badgemagic/view/home_screen.dart';
import 'package:badgemagic/view/widgets/save_badge_dialog.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_localizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String path;
  _FakePathProvider(this.path);

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  late Directory documents;
  late InlineImageProvider images;

  setUp(() async {
    documents =
        Directory.systemTemp.createTempSync('save_ready_made_animation_test');
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    SharedPreferences.setMockInitialValues({});
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    images = GetIt.instance<InlineImageProvider>();
  });

  tearDown(() async {
    await GetIt.instance.reset();
    documents.deleteSync(recursive: true);
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360, 780) * 3;
    tester.view.padding = const FakeViewPadding(top: 24 * 3, bottom: 48 * 3);
    addTearDown(tester.view.reset);

    await tester.runAsync(images.generateImageCache);
    images.isCacheInitialized = true;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(value: images),
          ChangeNotifierProvider<FontProvider>.value(
              value: GetIt.instance<FontProvider>()),
          ChangeNotifierProvider<BadgeScanProvider>.value(
              value: GetIt.instance<BadgeScanProvider>()),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
          ChangeNotifierProvider(
              create: (context) =>
                  SpeedDialProvider(context.read<AnimationBadgeProvider>())),
          ChangeNotifierProvider(create: (_) => UsbTransferProvider()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => const MaterialApp(
            localizationsDelegates: [
              ...AppLocalizations.localizationsDelegates,
              flutter_localizations.GlobalMaterialLocalizations.delegate,
            ],
            home: HomeScreen(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets(
      'Save button stays visible and opens dialog for ready-made animation',
      (tester) async {
    await pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('tab_animation')));
    await settle(tester);

    final heartsTile = find.byKey(const ValueKey('ani_18'));
    await tester.ensureVisible(heartsTile);
    await tester.tap(heartsTile);
    await settle(tester);

    expect(find.text('Save'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(find.byType(SaveBadgeDialog), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  test('SavedBadgeProvider saves and restores Beating Hearts animation',
      () async {
    final aniProvider = AnimationBadgeProvider();
    addTearDown(aniProvider.stopAnimation);
    aniProvider.setAnimationMode(animationMap[18]);

    final savedProvider = SavedBadgeProvider();
    await savedProvider.saveBadgeData(
      'MyHearts',
      '',
      false,
      false,
      false,
      4,
      18,
      animationProvider: aniProvider,
    );

    final file = File('${documents.path}/MyHearts.json');
    expect(await file.exists(), isTrue);

    final decoded =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final messages = decoded['messages'] as List;
    expect(messages.length, 8);
    expect(messages[0]['animationIndex'], 18);

    final (loadedText, _, _) =
        await BadgeLoaderHelper.loadBadgeDataAndText('MyHearts.json');
    expect(loadedText, isEmpty);

    final previewProvider = AnimationBadgeProvider();
    addTearDown(previewProvider.stopAnimation);
    savedProvider.savedBadgeAnimation(decoded, previewProvider);
    expect(previewProvider.getAnimationIndex(), 18);
  });

  test('SavedBadgeProvider saves and restores preset GIF frames', () async {
    final aniProvider = AnimationBadgeProvider();
    addTearDown(aniProvider.stopAnimation);
    final frames = List.generate(
      2,
      (f) =>
          List.generate(11, (_) => List.generate(44, (c) => (c + f) % 2 == 0)),
    );
    aniProvider.playGif(frames);

    final savedProvider = SavedBadgeProvider();
    await savedProvider.saveBadgeData(
      'MyGif',
      '',
      false,
      false,
      false,
      4,
      0,
      animationProvider: aniProvider,
    );

    final file = File('${documents.path}/MyGif.json');
    expect(await file.exists(), isTrue);

    final decoded =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final messages = decoded['messages'] as List;
    expect(messages.length, 2);
    expect(messages[0]['animationIndex'], isNull);

    final previewProvider = AnimationBadgeProvider();
    addTearDown(previewProvider.stopAnimation);
    savedProvider.savedBadgeAnimation(decoded, previewProvider);
    expect(previewProvider.isGifActive, isTrue);
    expect(previewProvider.gifFrames?.length, 2);
  });
}
