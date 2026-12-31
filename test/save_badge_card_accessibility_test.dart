import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_slot_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/view/widgets/rename_badge_dialog.dart';
import 'package:badgemagic/view/widgets/save_badge_card.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

MapEntry<String, Map<String, dynamic>> _createBadgeData(String filename) {
  return MapEntry<String, Map<String, dynamic>>(
    filename,
    {
      'messages': [
        {
          'text': ['00'],
          'flash': false,
          'marquee': false,
          'mode': '0x00',
          'speed': '0x00',
          'invert': false,
        }
      ],
    },
  );
}

void main() {
  group('SaveBadgeCard Accessibility Tests', () {
    late InlineImageProvider inlineImageProvider;

    setUp(() async {
      inlineImageProvider = InlineImageProvider();
      GetIt.instance
          .registerSingleton<InlineImageProvider>(inlineImageProvider);
      final localizationService = LocalizationService();
      await localizationService.init(const Locale('en'));
      GetIt.instance
          .registerSingleton<LocalizationService>(localizationService);
    });

    tearDown(() async {
      await GetIt.instance.reset();
    });

    Widget buildTestWidget(
      MapEntry<String, Map<String, dynamic>> badgeData, {
      VoidCallback? onLongPress,
    }) {
      return ScreenUtilInit(
        designSize: const Size(360, 690),
        builder: (context, child) => MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
            ChangeNotifierProvider(create: (_) => BadgeSlotProvider()),
            ChangeNotifierProvider.value(value: inlineImageProvider),
            ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SaveBadgeCard(
                badgeData: badgeData,
                onLongPress: onLongPress,
                refreshBadgesCallback: (_) async {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('Badge name box has semantic label for screen readers',
        (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      try {
        final testBadgeData = _createBadgeData('Test Badge.json');
        await tester.pumpWidget(buildTestWidget(testBadgeData));
        await tester.pumpAndSettle();

        final semanticsFinder =
            find.bySemanticsLabel('Rename badge: Test Badge');
        expect(semanticsFinder, findsOneWidget);
        expect(
          tester.getSemantics(semanticsFinder),
          isSemantics(
            label: 'Rename badge: Test Badge',
            isButton: true,
            hasTapAction: true,
          ),
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('Rename icon has tooltip and does not block tap or long press',
        (WidgetTester tester) async {
      bool longPressed = false;
      final testBadgeData = _createBadgeData('Test Badge.json');

      await tester.pumpWidget(
        buildTestWidget(
          testBadgeData,
          onLongPress: () => longPressed = true,
        ),
      );
      await tester.pumpAndSettle();

      final iconFinder = find.byIcon(Icons.drive_file_rename_outline);
      expect(iconFinder, findsOneWidget);

      final renameTooltipFinder = find.ancestor(
        of: iconFinder,
        matching: find.byType(Tooltip),
      );
      expect(renameTooltipFinder, findsOneWidget);
      final renameTooltip = tester.widget<Tooltip>(renameTooltipFinder);
      expect(renameTooltip.message, equals('Rename badge'));
      expect(renameTooltip.triggerMode, equals(TooltipTriggerMode.manual));

      // Long press on the rename icon reaches the card's selection callback
      await tester.longPress(iconFinder);
      await tester.pumpAndSettle();
      expect(longPressed, isTrue);

      // Tapping the rename icon opens RenameBadgeDialog
      await tester.tap(iconFinder);
      await tester.pumpAndSettle();
      expect(find.byType(RenameBadgeDialog), findsOneWidget);
    });

    testWidgets('Badge name displays correctly without .json extension',
        (WidgetTester tester) async {
      final testBadgeData = _createBadgeData('My Test Badge.json');
      await tester.pumpWidget(buildTestWidget(testBadgeData));
      await tester.pumpAndSettle();

      expect(find.text('My Test Badge'), findsOneWidget);
      expect(find.textContaining('.json'), findsNothing);
    });

    testWidgets('Badge name with .json substring displays correctly',
        (WidgetTester tester) async {
      final testBadgeData = _createBadgeData('my.json.file.json');
      await tester.pumpWidget(buildTestWidget(testBadgeData));
      await tester.pumpAndSettle();

      expect(find.text('my.json.file'), findsOneWidget);
    });

    testWidgets('Long badge name truncates to 2 lines with full-name tooltip',
        (WidgetTester tester) async {
      const displayName =
          'This is a very long badge name that should wrap to multiple lines and then truncate';
      final testBadgeData = _createBadgeData('$displayName.json');
      await tester.pumpWidget(buildTestWidget(testBadgeData));
      await tester.pumpAndSettle();

      final textFinder = find.text(displayName);
      expect(textFinder, findsOneWidget);
      final textWidget = tester.widget<Text>(textFinder);
      expect(textWidget.maxLines, equals(2));
      expect(textWidget.overflow, equals(TextOverflow.ellipsis));

      final nameTooltipFinder = find.ancestor(
        of: textFinder,
        matching: find.byType(Tooltip),
      );
      expect(nameTooltipFinder, findsOneWidget);
      final nameTooltip = tester.widget<Tooltip>(nameTooltipFinder);
      expect(nameTooltip.message, equals(displayName));
      expect(nameTooltip.triggerMode, equals(TooltipTriggerMode.manual));
    });

    testWidgets('Badge name without .json extension displays fully',
        (WidgetTester tester) async {
      final testBadgeData = _createBadgeData('My Custom Badge Name');
      await tester.pumpWidget(buildTestWidget(testBadgeData));
      await tester.pumpAndSettle();

      expect(find.text('My Custom Badge Name'), findsOneWidget);
    });
  });
}
