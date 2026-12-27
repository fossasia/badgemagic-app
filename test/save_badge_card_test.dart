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

    final Text textWidget = tester.widget<Text>(nameFinder);
    final textPainter = TextPainter(
      text: TextSpan(text: textWidget.data, style: textWidget.style),
      maxLines: textWidget.maxLines,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: tester.getSize(nameFinder).width);
    expect(textPainter.didExceedMaxLines, isFalse);
    textPainter.dispose();

    expect(find.byIcon(Icons.drive_file_rename_outline), findsOneWidget);
    expect(find.byIcon(Icons.edit), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
