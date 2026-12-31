import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/globals.dart' as globals;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/badge_slot_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/save_badge_screen.dart';
import 'package:badgemagic/view/widgets/animated_badge.dart';
import 'package:badgemagic/view/widgets/badge_paint.dart';
import 'package:badgemagic/view/widgets/saved_badge_listview.dart';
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

  List<List<bool>> readNewGrid(WidgetTester tester) {
    final provider = tester
        .element(find.byType(AnimationBadge))
        .read<AnimationBadgeProvider>();
    return cloneGrid(provider.getNewGrid());
  }

  List<List<bool>> readPaintedGrid(WidgetTester tester) {
    final customPaint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(AnimationBadge),
        matching: find.byType(CustomPaint),
      ),
    );
    return cloneGrid((customPaint.painter! as BadgePaint).grid);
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
    expect(hasLitLed(readNewGrid(tester)), isFalse);
    expect(hasLitLed(readPaintedGrid(tester)), isFalse);

    // Long-press the first card to start selection.
    await tester.longPress(find.text('FIXED'));
    await tester.pump(const Duration(milliseconds: 500));
    final firstSelected = readNewGrid(tester);
    expect(hasLitLed(firstSelected), isTrue);
    expect(hasLitLed(readPaintedGrid(tester)), isTrue);
    final firstLit = litCount(firstSelected);

    // Tap the second card to add it to the selection.
    await tester.tap(find.text('LEFT'));
    await tester.pump(const Duration(milliseconds: 500));
    final bothSelected = readNewGrid(tester);
    expect(litCount(bothSelected), greaterThan(firstLit));
    expect(hasLitLed(readPaintedGrid(tester)), isTrue);

    // Tap the second card again to deselect it, then the first to clear.
    await tester.tap(find.text('LEFT'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(litCount(readNewGrid(tester)), firstLit);
    expect(hasLitLed(readPaintedGrid(tester)), isTrue);

    await tester.tap(find.text('FIXED'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(hasLitLed(readNewGrid(tester)), isFalse);
    expect(hasLitLed(readPaintedGrid(tester)), isFalse);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('does not notify selection change when max limit is reached', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360, 780) * 3;
    addTearDown(tester.view.reset);

    final badges = [
      for (var i = 0; i < BadgeSlotProvider.maxSelectedBadges + 1; i++)
        MapEntry('b$i.json', badge('00386CC6C6FEC6C6C6C600', '0x04')),
    ];
    final slotProvider = BadgeSlotProvider();
    for (var i = 0; i < BadgeSlotProvider.maxSelectedBadges; i++) {
      slotProvider.toggleSelection('b$i.json');
    }
    var changes = 0;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BadgeSlotProvider>.value(value: slotProvider),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
          ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
          ChangeNotifierProvider<InlineImageProvider>.value(value: images),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: BadgeListView(
                isTransferEnabled: true,
                badges: badges,
                refreshBadgesCallback: (_) async {},
                onSelectionChanged: () => changes++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final lastBadge = find.text('b${BadgeSlotProvider.maxSelectedBadges}');
    await tester.scrollUntilVisible(lastBadge, 200);
    await tester.pump();
    final lastCardMode = find.text('FIXED').last;
    await tester.tap(lastCardMode);
    await tester.pump();
    await tester.longPress(lastCardMode);
    await tester.pump();

    expect(changes, 0);
    expect(
      slotProvider.isSelected('b${BadgeSlotProvider.maxSelectedBadges}.json'),
      isFalse,
    );
  });
}
