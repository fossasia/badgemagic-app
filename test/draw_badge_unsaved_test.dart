import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/draw_badge_screen.dart';
import 'package:badgemagic/view/widgets/draw_badge.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  setUp(() async {
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
  });

  tearDown(() => GetIt.instance.reset());

  Future<void> openDrawScreen(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(780, 360) * 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(
              value: GetIt.instance<InlineImageProvider>()),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const DrawBadge())),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(DrawBadge), findsOneWidget);
  }

  Future<void> drawStroke(WidgetTester tester) async {
    final badge = find.byType(BMBadge);
    await tester.dragFrom(
        tester.getCenter(badge) - const Offset(40, 0), const Offset(80, 0));
    await tester.pump();
  }

  Future<void> pressBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('back closes the screen when nothing was drawn', (tester) async {
    await openDrawScreen(tester);
    await pressBack(tester);
    expect(find.byType(DrawBadge), findsNothing);
  });

  testWidgets('back asks before discarding a drawing', (tester) async {
    await openDrawScreen(tester);
    await drawStroke(tester);

    await pressBack(tester);
    expect(find.text('Discard drawing?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(DrawBadge), findsOneWidget);

    await pressBack(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(DrawBadge), findsNothing);
  });
}
