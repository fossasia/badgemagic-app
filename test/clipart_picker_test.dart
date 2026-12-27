import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/providers/usb_transfer_provider.dart';
import 'package:badgemagic/view/home_screen.dart';
import 'package:badgemagic/view/widgets/badge_clipart_picker.dart';
import 'package:badgemagic/view/widgets/badge_text_input_field.dart';
import 'package:badgemagic/view/widgets/speed_dial.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_localizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const double _navigationBar = 48;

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
    documents = Directory.systemTemp.createTempSync('clipart_picker_test');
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

  Future<void> pumpHome(WidgetTester tester,
      {Size screen = const Size(360, 780)}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = screen * 3;
    tester.view.padding =
        const FakeViewPadding(top: 24 * 3, bottom: _navigationBar * 3);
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

  Future<void> openPicker(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.tag_faces_outlined));
    await settle(tester);
    expect(find.byType(BadgeClipartPicker), findsOneWidget);
  }

  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('Picker leaves the dial and the text field untouched',
      (tester) async {
    await pumpHome(tester);
    final dial = tester.getRect(find.byType(RadialDial));
    await openPicker(tester);

    expect(tester.getRect(find.byType(RadialDial)), dial);
    final picker = tester.getRect(find.byType(BadgeClipartPicker));
    expect(
        picker.top,
        moreOrLessEquals(
            tester.getRect(find.byType(BadgeTextInputField)).bottom,
            epsilon: 0.01));
    expect(picker.bottom, lessThanOrEqualTo(780 - _navigationBar));
    await closeApp(tester);
  });

  testWidgets('Picker closes with X, smiley, tap outside and back button',
      (tester) async {
    await pumpHome(tester);
    final closers = <Future<void> Function()>[
      () => tester.tap(find.byIcon(Icons.close)),
      () => tester.tap(find.byIcon(Icons.tag_faces_outlined),
          warnIfMissed: false),
      () => tester.tapAt(const Offset(180, 130)),
      () => tester.binding.handlePopRoute(),
    ];
    for (final close in closers) {
      await openPicker(tester);
      await close();
      await settle(tester);
      expect(find.byType(BadgeClipartPicker), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
    }
    await closeApp(tester);
  });

  testWidgets('Picker stays open while several cliparts are added',
      (tester) async {
    await pumpHome(tester);
    await openPicker(tester);
    final tiles = find.descendant(
        of: find.byType(BadgeClipartPicker), matching: find.byType(Image));
    await tester.tap(tiles.at(0));
    await tester.tap(tiles.at(1));
    await settle(tester);

    expect(RegExp(r'<<\d+>>').allMatches(images.getController().text),
        hasLength(2));
    expect(find.byType(BadgeClipartPicker), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('Picker fits on a small screen', (tester) async {
    await pumpHome(tester, screen: const Size(320, 480));
    await openPicker(tester);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });
}
