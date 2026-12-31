import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/globals.dart' as globals;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/save_badge_screen.dart';
import 'package:badgemagic/view/widgets/animated_badge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late InlineImageProvider images;
  late Directory documents;

  Map<String, dynamic> badge(String hex, String mode) => {
        'messages': [
          {
            'text': [hex],
            'flash': false,
            'marquee': false,
            'speed': '0x70',
            'mode': mode,
            'invert': false,
          }
        ],
      };

  List<List<bool>> cloneGrid(List<List<bool>> grid) =>
      [for (final row in grid) List<bool>.from(row)];

  bool hasLitLed(List<List<bool>> grid) =>
      grid.any((row) => row.any((cell) => cell));

  int litCount(List<List<bool>> grid) =>
      grid.fold(0, (sum, row) => sum + row.where((cell) => cell).length);

  List<List<bool>> readPreviewGrid(WidgetTester tester) {
    final provider =
        tester.element(find.byType(AnimationBadge)).read<AnimationBadgeProvider>();
    return cloneGrid(provider.getNewGrid());
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    documents = Directory.systemTemp.createTempSync('saved_badge_preview');
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (_) async => documents.path);
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    images = GetIt.instance<InlineImageProvider>();
    images.savedBadgeCache = [
      MapEntry('a.json', badge('00386CC6C6FEC6C6C6C600', '0x04')),
      MapEntry('b.json', badge('00FE828282828282FE0000', '0x00')),
    ];
  });

  tearDown(() async {
    await GetIt.instance.reset();
    documents.deleteSync(recursive: true);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360, 780) * 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(value: images),
          ChangeNotifierProvider<BadgeScanProvider>.value(
            value: GetIt.instance<BadgeScanProvider>(),
          ),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            scaffoldMessengerKey: globals.scaffoldMessengerKey,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const SaveBadgeScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('updates live preview on long press and card tap selection', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(hasLitLed(readPreviewGrid(tester)), isFalse);

    // Long-press the first card to start selection.
    await tester.longPress(find.text('FIXED'));
    await tester.pump();
    final firstSelected = readPreviewGrid(tester);
    expect(hasLitLed(firstSelected), isTrue);
    final firstLit = litCount(firstSelected);

    // Tap the second card to add it to the selection.
    await tester.tap(find.text('LEFT'));
    await tester.pump();
    final bothSelected = readPreviewGrid(tester);
    expect(litCount(bothSelected), greaterThan(firstLit));

    // Tap the second card again to deselect it, then the first to clear.
    await tester.tap(find.text('LEFT'));
    await tester.pump();
    expect(litCount(readPreviewGrid(tester)), firstLit);

    await tester.tap(find.text('FIXED'));
    await tester.pump();
    expect(hasLitLed(readPreviewGrid(tester)), isFalse);

    await tester.pumpWidget(const SizedBox());
  });
}
