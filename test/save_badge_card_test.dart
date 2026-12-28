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

    images.savedBadgeCache = [
      MapEntry('My first workshop badge.json', sampleBadge()),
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

    final nameFinder = find.text('My first workshop badge');
    expect(nameFinder, findsOneWidget);

    final nameBoxWidth =
        tester.getSize(find.byKey(const Key('badge_name_box'))).width;
    final actionRowWidth =
        tester.getSize(find.byKey(const Key('badge_action_row'))).width;
    expect(nameBoxWidth, equals(actionRowWidth));

    final Text textWidget = tester.widget<Text>(nameFinder);
    expect(textWidget.maxLines, isNull);
    expect(textWidget.overflow, isNull);

    final textPainter = TextPainter(
      text: TextSpan(
        text: textWidget.data,
        style: DefaultTextStyle.of(tester.element(nameFinder))
            .style
            .merge(textWidget.style),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: tester.getSize(nameFinder).width);
    expect(tester.getSize(nameFinder).height,
        greaterThanOrEqualTo(textPainter.height - 0.1));
    textPainter.dispose();

    expect(find.byIcon(Icons.drive_file_rename_outline), findsOneWidget);
    expect(find.byIcon(Icons.edit), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);

    // Enter selection mode via long-press and verify tapping name box toggles selection instead of opening RenameBadgeDialog.
    await tester.longPress(find.byType(SaveBadgeCard));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<SaveBadgeCard>(find.byType(SaveBadgeCard)).isSelected,
        isTrue);
    await tester.tap(find.byKey(const Key('badge_name_box')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RenameBadgeDialog), findsNothing);
    expect(tester.widget<SaveBadgeCard>(find.byType(SaveBadgeCard)).isSelected,
        isFalse);

    await tester.pumpWidget(const SizedBox());
  });
}
