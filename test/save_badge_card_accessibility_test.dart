import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_slot_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/view/widgets/save_badge_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  group('SaveBadgeCard Accessibility Tests', () {
    testWidgets('Badge name box has semantic label for screen readers',
        (WidgetTester tester) async {
      tester.ensureSemantics();

      final testBadgeData = MapEntry<String, Map<String, dynamic>>(
        'Test Badge.json',
        {
          'messages': [
            {
              'text': 'Hello World',
              'flash': false,
              'marquee': false,
              'mode': 'left',
              'speed': 1,
              'invert': false,
            }
          ],
        },
      );

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (context, child) => MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
              ChangeNotifierProvider(create: (_) => BadgeSlotProvider()),
              ChangeNotifierProvider(create: (_) => InlineImageProvider()),
              ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SaveBadgeCard(
                  badgeData: testBadgeData,
                  refreshBadgesCallback: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify semantic label exists for accessibility
      final semanticsFinder = find.bySemanticsLabel('Rename badge');
      expect(semanticsFinder, findsOneWidget);
    });

    testWidgets('Rename icon has tooltip', (WidgetTester tester) async {
      final testBadgeData = MapEntry<String, Map<String, dynamic>>(
        'Test Badge.json',
        {
          'messages': [
            {
              'text': 'Hello World',
              'flash': false,
              'marquee': false,
              'mode': 'left',
              'speed': 1,
              'invert': false,
            }
          ],
        },
      );

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (context, child) => MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
              ChangeNotifierProvider(create: (_) => BadgeSlotProvider()),
              ChangeNotifierProvider(create: (_) => InlineImageProvider()),
              ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SaveBadgeCard(
                  badgeData: testBadgeData,
                  refreshBadgesCallback: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Find the tooltip widget
      final tooltipFinder = find.byType(Tooltip);
      expect(tooltipFinder, findsWidgets);

      // Long press to show tooltip
      await tester.longPress(tooltipFinder.first);
      await tester.pump(const Duration(milliseconds: 500));

      // Verify tooltip message
      expect(find.text('Rename badge'), findsOneWidget);
    });

    testWidgets('Badge name displays correctly without .json extension',
        (WidgetTester tester) async {
      final testBadgeData = MapEntry<String, Map<String, dynamic>>(
        'My Test Badge.json',
        {
          'messages': [
            {
              'text': 'Hello World',
              'flash': false,
              'marquee': false,
              'mode': 'left',
              'speed': 1,
              'invert': false,
            }
          ],
        },
      );

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (context, child) => MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
              ChangeNotifierProvider(create: (_) => BadgeSlotProvider()),
              ChangeNotifierProvider(create: (_) => InlineImageProvider()),
              ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SaveBadgeCard(
                  badgeData: testBadgeData,
                  refreshBadgesCallback: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify name is displayed without .json
      expect(find.text('My Test Badge'), findsOneWidget);
      expect(find.textContaining('.json'), findsNothing);
    });

    testWidgets('Badge name with .json substring displays correctly',
        (WidgetTester tester) async {
      final testBadgeData = MapEntry<String, Map<String, dynamic>>(
        'my.json.file.json',
        {
          'messages': [
            {
              'text': 'Hello World',
              'flash': false,
              'marquee': false,
              'mode': 'left',
              'speed': 1,
              'invert': false,
            }
          ],
        },
      );

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (context, child) => MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
              ChangeNotifierProvider(create: (_) => BadgeSlotProvider()),
              ChangeNotifierProvider(create: (_) => InlineImageProvider()),
              ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SaveBadgeCard(
                  badgeData: testBadgeData,
                  refreshBadgesCallback: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify only the trailing .json is removed
      expect(find.text('my.json.file'), findsOneWidget);
    });

    testWidgets('Long badge name truncates to 2 lines',
        (WidgetTester tester) async {
      final testBadgeData = MapEntry<String, Map<String, dynamic>>(
        'This is a very long badge name that should wrap to multiple lines and then truncate.json',
        {
          'messages': [
            {
              'text': 'Hello World',
              'flash': false,
              'marquee': false,
              'mode': 'left',
              'speed': 1,
              'invert': false,
            }
          ],
        },
      );

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (context, child) => MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
              ChangeNotifierProvider(create: (_) => BadgeSlotProvider()),
              ChangeNotifierProvider(create: (_) => InlineImageProvider()),
              ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SaveBadgeCard(
                  badgeData: testBadgeData,
                  refreshBadgesCallback: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Find the Text widget displaying the badge name
      final textFinder = find.descendant(
        of: find.byType(InkWell),
        matching: find.byType(Text),
      );

      // Verify Text widget exists and has maxLines: 2
      expect(textFinder, findsWidgets);
      final textWidget = tester.widget<Text>(textFinder.first);
      expect(textWidget.maxLines, equals(2));
      expect(textWidget.overflow, equals(TextOverflow.ellipsis));
    });

    testWidgets('Badge name without .json extension displays fully',
        (WidgetTester tester) async {
      final testBadgeData = MapEntry<String, Map<String, dynamic>>(
        'My Custom Badge Name',
        {
          'messages': [
            {
              'text': 'Hello World',
              'flash': false,
              'marquee': false,
              'mode': 'left',
              'speed': 1,
              'invert': false,
            }
          ],
        },
      );

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (context, child) => MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SavedBadgeProvider()),
              ChangeNotifierProvider(create: (_) => BadgeSlotProvider()),
              ChangeNotifierProvider(create: (_) => InlineImageProvider()),
              ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SaveBadgeCard(
                  badgeData: testBadgeData,
                  refreshBadgesCallback: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify full name is displayed (no truncation since no .json)
      expect(find.text('My Custom Badge Name'), findsOneWidget);
    });
  });
}
