import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/about_us_screen.dart';
import 'package:badgemagic/view/draw_badge_screen.dart';
import 'package:badgemagic/view/save_badge_screen.dart';
import 'package:badgemagic/view/saved_clipart_screen.dart';
import 'package:badgemagic/view/widgets/navigation_drawer.dart';
import 'package:badgemagic/view/widgets/save_badge_card.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

const double _systemBarHeight = 48;
const Size _screenSize = Size(360, 780);
const double _visibleBottom = 780 - _systemBarHeight;

void main() {
  late InlineImageProvider images;

  setUp(() async {
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    images = GetIt.instance<InlineImageProvider>();
  });

  tearDown(() => GetIt.instance.reset());

  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = _screenSize * 3;
    tester.view.padding =
        const FakeViewPadding(top: 24 * 3, bottom: _systemBarHeight * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(value: images),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: screen,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Map<String, dynamic> badge() => {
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

  testWidgets('Transfer button stays above the system navigation bar',
      (tester) async {
    images.savedBadgeCache = [
      for (var i = 0; i < 6; i++) MapEntry('badge$i.json', badge()),
    ];
    await pumpScreen(tester, const SaveBadgeScreen());
    await tester.longPress(find.byType(SaveBadgeCard).first);
    await tester.pump(const Duration(milliseconds: 300));

    final button = find.widgetWithText(TextButton, 'Transfer');
    expect(tester.getRect(button).bottom, lessThanOrEqualTo(_visibleBottom));

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(find.byType(SaveBadgeCard).last).bottom,
        lessThanOrEqualTo(tester.getRect(button).top));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Shape options stay above the system navigation bar',
      (tester) async {
    await pumpScreen(tester, const DrawBadge());
    await tester.tap(find.text('Shapes'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.getRect(find.widgetWithText(ElevatedButton, 'Circle')).bottom,
        lessThanOrEqualTo(_visibleBottom));
  });

  testWidgets('Last saved clipart scrolls above the system navigation bar',
      (tester) async {
    images.clipartsCache = {
      for (var i = 0; i < 8; i++)
        'clip$i.json': List.generate(11, (_) => List.filled(11, 1)),
    };
    await pumpScreen(tester, const SavedClipartScreen());
    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pump(const Duration(seconds: 1));

    expect(
        tester
            .getRect(find
                .widgetWithIcon(IconButton, Icons.delete_outline_rounded)
                .last)
            .bottom,
        lessThanOrEqualTo(_visibleBottom));
  });

  testWidgets('About page scrolls above the system navigation bar',
      (tester) async {
    await pumpScreen(tester, const AboutUsScreen());
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -3000));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.getRect(find.byType(ListTile).last).bottom,
        lessThanOrEqualTo(_visibleBottom));
  });

  testWidgets('Last drawer entry scrolls above the system navigation bar',
      (tester) async {
    await pumpScreen(tester, const Scaffold(body: BMDrawer(selectedIndex: 0)));
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.getRect(find.byType(ListTile).last).bottom,
        lessThanOrEqualTo(_visibleBottom));
  });
}
