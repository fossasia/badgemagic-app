import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/globals.dart' as globals;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/badge_slot_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/save_badge_screen.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog_controller.dart';
import 'package:badgemagic/view/widgets/saved_badge_listview.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_ble/universal_ble.dart';

class _FakeBle extends UniversalBlePlatform {
  int scans = 0;
  bool scanFails = false;

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async =>
      AvailabilityState.poweredOn;

  @override
  Future<void> startScan(
      {ScanFilter? scanFilter, PlatformConfig? platformConfig}) async {
    scans++;
    if (scanFails) throw Exception('scan refused');
  }

  @override
  Future<void> stopScan() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late InlineImageProvider images;
  late _FakeBle ble;
  late Directory documents;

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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    documents = Directory.systemTemp.createTempSync('saved_badge_transfer');
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (_) async => documents.path);
    ble = _FakeBle();
    UniversalBle.setInstance(ble);
    UniversalBle.queueType = QueueType.none;
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    GetIt.instance.registerLazySingleton<BleDialogController>(
        () => BleDialogController());
    images = GetIt.instance<InlineImageProvider>();
    images.savedBadgeCache = [
      for (final name in ['a', 'b', 'c']) MapEntry('$name.json', badge()),
    ];
  });

  tearDown(() async {
    await GetIt.instance.reset();
    documents.deleteSync(recursive: true);
  });

  /// Lets real file access and the fake clock move on together.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360, 780) * 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(value: images),
          ChangeNotifierProvider<BadgeScanProvider>.value(
              value: GetIt.instance<BadgeScanProvider>()),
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
    await settle(tester);
  }

  Future<void> selectFirstTwo(WidgetTester tester) async {
    await tester.tap(find.byType(Switch).at(0));
    await tester.tap(find.byType(Switch).at(1));
    await settle(tester);
  }

  final transferButton = find.widgetWithText(TextButton, 'Transfer');
  final dialog = find.byType(AlertDialog);

  Future<void> expectSearchThenError(WidgetTester tester) async {
    expect(ble.scans, 1);
    expect(dialog, findsOneWidget);
    expect(find.text('Transferring…'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);

    await tester.pump(const Duration(seconds: 16));
    await settle(tester);
    expect(
        find.text('Badge not found. Turn it on, put it in Bluetooth mode '
            'and try again.'),
        findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(dialog, findsNothing);
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('Transfer shows the transfer dialog for several badges',
      (tester) async {
    await pumpScreen(tester);
    await selectFirstTwo(tester);
    await tester.tap(transferButton);
    await settle(tester);
    await expectSearchThenError(tester);
  });

  testWidgets('A failed scan does not say the badge is missing',
      (tester) async {
    ble.scanFails = true;
    await pumpScreen(tester);
    await selectFirstTwo(tester);
    await tester.tap(transferButton);
    await settle(tester);
    expect(find.text('Scan error occurred'), findsOneWidget);
    expect(find.textContaining('Badge not found'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Dialog closes by itself after a successful transfer',
      (tester) async {
    await pumpScreen(tester);
    await selectFirstTwo(tester);
    await tester.tap(transferButton);
    await settle(tester);
    expect(dialog, findsOneWidget);

    GetIt.instance<BleDialogController>()
        .update(BleDialogStatus.success, 'ignored');
    await settle(tester);
    expect(dialog, findsNothing);
    expect(find.text('Transferred successfully'), findsOneWidget);
    expect(find.byType(SaveBadgeScreen), findsOneWidget);

    await tester.pump(const Duration(seconds: 16));
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Late success after Cancel keeps the screen', (tester) async {
    await pumpScreen(tester);
    await selectFirstTwo(tester);
    await tester.tap(transferButton);
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 20));
    GetIt.instance<BleDialogController>()
        .update(BleDialogStatus.success, 'ignored');
    await settle(tester);
    expect(find.byType(SaveBadgeScreen), findsOneWidget);
    expect(find.text('Transferred successfully'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Success leaves a dialog on top open', (tester) async {
    await pumpScreen(tester);
    await selectFirstTwo(tester);
    await tester.tap(transferButton);
    await settle(tester);
    showDialog<void>(
        context: tester.element(find.text('Transferring…')),
        builder: (_) => const SimpleDialog(title: Text('On top')));
    await settle(tester);
    GetIt.instance<BleDialogController>()
        .update(BleDialogStatus.success, 'ignored');
    await settle(tester);
    expect(find.text('On top'), findsOneWidget);
    expect(find.text('Transferring…'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Arrows on a card show the transfer dialog', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find
        .byWidgetPredicate((widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/icons/t_updown.png')
        .first);
    await settle(tester);
    await expectSearchThenError(tester);
  });

  testWidgets('Transfer still works after renaming a selected badge',
      (tester) async {
    File('${documents.path}/a.json').writeAsStringSync('{}');
    await pumpScreen(tester);
    await selectFirstTwo(tester);
    await tester.tap(find.text('a'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'renamed');
    await tester.tap(find.widgetWithText(TextButton, 'Rename'));
    for (var i = 0;
        i < 20 && find.byType(TextField).evaluate().isNotEmpty;
        i++) {
      await settle(tester);
    }
    expect(find.byType(TextField), findsNothing);
    expect(find.text('renamed'), findsOneWidget);
    // The message about the new name covers the button for four seconds.
    for (var i = 0;
        i < 10 && find.byType(SnackBar).evaluate().isNotEmpty;
        i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(SnackBar), findsNothing);
    final selection = tester
        .element(find.byType(BadgeListView))
        .read<BadgeSlotProvider>()
        .selectedBadges;
    expect(selection, hasLength(2));
    expect(selection, contains('renamed.json'));

    await tester.tap(transferButton);
    await settle(tester);
    await expectSearchThenError(tester);
  });
}
