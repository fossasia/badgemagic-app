import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/save_badge_screen.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:badgemagic/view/widgets/rename_badge_dialog.dart';
import 'package:badgemagic/view/widgets/save_badge_card.dart';

void main() {
  late InlineImageProvider images;

  setUp(() async {
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    images = GetIt.instance<InlineImageProvider>();
  });

  tearDown(() => GetIt.instance.reset());

  Map<String, dynamic> sampleBadge() => {
        'messages': [
          {
            'text': ['00386CC6C6FEC6C6C6C600'],
            'flash': false,
            'marquee': false,
            'speed': '0x70',
            'mode': '0x04',
            'invert': false,
          }
        ],
      };

  testWidgets(
      'SaveBadgeCard gives long badge names full width and distinct rename/edit icons',
      (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360, 690) * 3;
    addTearDown(tester.view.reset);

    const shortName = 'My first workshop badge';
    const wrappingName =
        'My first workshop badge with a very long conference title that wraps across lines';

    images.savedBadgeCache = [
      MapEntry('$shortName.json', sampleBadge()),
      MapEntry('$wrappingName.json', sampleBadge()),
    ];

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(value: images),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: SaveBadgeScreen(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    void expectFullWidthNameBox(Finder card) {
      final nameBoxWidth = tester
          .getSize(
            find.descendant(
              of: card,
              matching: find.byKey(const Key('badge_name_box')),
            ),
          )
          .width;
      final actionRowWidth = tester
          .getSize(
            find.descendant(
              of: card,
              matching: find.byKey(const Key('badge_action_row')),
            ),
          )
          .width;
      expect(nameBoxWidth, equals(actionRowWidth));
    }

    double measurePaintedHeight(Finder target) {
      final textWidget = tester.widget<Text>(target);
      expect(textWidget.maxLines, isNull);
      expect(textWidget.overflow, isNull);
      final effectiveStyle = DefaultTextStyle.of(tester.element(target))
          .style
          .merge(textWidget.style);
      final textPainter = TextPainter(
        text: TextSpan(text: textWidget.data, style: effectiveStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: tester.getSize(target).width);
      final height = textPainter.height;
      textPainter.dispose();
      return height;
    }

    final nameFinder = find.text(shortName);
    expect(nameFinder, findsOneWidget);
    final shortCard = find.ancestor(
      of: nameFinder,
      matching: find.byType(SaveBadgeCard),
    );
    expectFullWidthNameBox(shortCard);

    final singleLineHeight = measurePaintedHeight(nameFinder);
    expect(
      tester.getSize(nameFinder).height,
      greaterThanOrEqualTo(singleLineHeight - 0.1),
    );

    // Verify a 60+ character badge name wraps onto multiple lines.
    final wrappingNameFinder = find.text(wrappingName);
    expect(wrappingNameFinder, findsOneWidget);
    final wrappingCard = find.ancestor(
      of: wrappingNameFinder,
      matching: find.byType(SaveBadgeCard),
    );
    expectFullWidthNameBox(wrappingCard);

    final wrappedPaintedHeight = measurePaintedHeight(wrappingNameFinder);
    expect(
      tester.getSize(wrappingNameFinder).height,
      greaterThan(singleLineHeight * 1.5),
    );
    expect(
      tester.getSize(wrappingNameFinder).height,
      greaterThanOrEqualTo(wrappedPaintedHeight - 0.1),
    );

    expect(
      find.descendant(
        of: shortCard,
        matching: find.byIcon(Icons.drive_file_rename_outline),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shortCard, matching: find.byIcon(Icons.edit)),
      findsOneWidget,
    );
    expect(
      find.descendant(
          of: shortCard, matching: find.byIcon(Icons.edit_outlined)),
      findsNothing,
    );

    // Tapping the name box still opens RenameBadgeDialog even when selected.
    await tester.longPress(shortCard);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<SaveBadgeCard>(shortCard).isSelected, isTrue);
    await tester.tap(
      find.descendant(
        of: shortCard,
        matching: find.byKey(const Key('badge_name_box')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RenameBadgeDialog), findsOneWidget);
    expect(tester.widget<SaveBadgeCard>(shortCard).isSelected, isTrue);

    await tester.pumpWidget(const SizedBox());
  });
}
