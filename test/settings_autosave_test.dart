import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/providers/usb_transfer_provider.dart';
import 'package:badgemagic/view/settings_screen.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
  });

  tearDown(() => GetIt.instance.reset());

  Future<void> pumpSettings(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360, 800) * 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(
            value: GetIt.instance<InlineImageProvider>(),
          ),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
          ChangeNotifierProvider(create: (_) => BadgeScanProvider()),
          ChangeNotifierProvider(create: (_) => UsbTransferProvider()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: SettingsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Settings changes persist immediately without pressing Save Settings',
      (tester) async {
    await pumpSettings(tester);

    expect(find.text('Save Settings'), findsNothing);

    await tester.tap(find.text('Request PIN before sending'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enable Badge Streaming'));
    await tester.pumpAndSettle();

    final specificFinder =
        find.text('Connect to badges with the following names');
    await tester.scrollUntilVisible(
      specificFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(specificFinder);
    await tester.pumpAndSettle();

    final addMoreFinder = find.text('Add More');
    await tester.scrollUntilVisible(
      addMoreFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(addMoreFinder);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'my_custom_badge');
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('secure_connection_pin'), isTrue);
    expect(prefs.getBool('badge_streaming_mode'), isTrue);
    expect(prefs.getInt('badge_scan_mode'), BadgeScanMode.specific.index);
    expect(prefs.getStringList('badge_names'), contains('my_custom_badge'));

    // Unmount and recreate SettingsScreen with a fresh provider to confirm persistence.
    await tester.pumpWidget(const SizedBox());
    await pumpSettings(tester);

    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches[0].value, isTrue);
    expect(switches[1].value, isTrue);
    final customBadgeFinder = find.text('my_custom_badge');
    await tester.scrollUntilVisible(
      customBadgeFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(customBadgeFinder, findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Removing an empty row preserves other badges and edits keep selection',
      (tester) async {
    await pumpSettings(tester);

    final specificFinder =
        find.text('Connect to badges with the following names');
    await tester.scrollUntilVisible(
      specificFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(specificFinder);
    await tester.pumpAndSettle();

    final firstCheckbox = find.byType(Checkbox).first;
    await tester.scrollUntilVisible(
      firstCheckbox,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(firstCheckbox);
    await tester.pumpAndSettle();

    final secondField = find.byType(TextField).at(1);
    await tester.scrollUntilVisible(
      secondField,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(secondField, 'vblab2');
    await tester.pumpAndSettle();

    expect(tester.widget<Checkbox>(firstCheckbox).value, isTrue);

    await tester.enterText(find.byType(TextField).at(0), '');
    await tester.pumpAndSettle();

    final removeButton = find.text('Remove (1)');
    await tester.ensureVisible(removeButton);
    await tester.tap(removeButton);
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('vblab2'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('badge_names'), ['vblab2']);

    await tester.pumpWidget(const SizedBox());
  });

  test('Explicitly empty badge-name list stays empty across reload', () async {
    final provider = BadgeScanProvider();
    await Future<void>.delayed(Duration.zero);
    provider.setBadgeNames(['', '  ']);
    await Future<void>.delayed(Duration.zero);

    final reloaded = BadgeScanProvider();
    await Future<void>.delayed(Duration.zero);
    expect(reloaded.isLoaded, isTrue);
    expect(reloaded.badgeNames, isEmpty);
  });
}
