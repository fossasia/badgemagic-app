import 'package:badgemagic/communication/connect_state.dart';
import 'package:badgemagic/communication/datagenerator.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/badge_message_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_ble/universal_ble.dart';

/// Simulates a Bluetooth adapter that is off until [enableBluetooth] succeeds.
class _FakeBluetooth extends UniversalBlePlatform {
  _FakeBluetooth({required this.onEnable, this.isOn = false});

  final Future<bool> Function() onEnable;
  bool isOn;

  /// Whether the adapter is still off when it answers.
  bool isSlow = false;
  int enableRequests = 0;
  int scans = 0;

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async =>
      isOn ? AvailabilityState.poweredOn : AvailabilityState.poweredOff;

  @override
  Future<bool> enableBluetooth() async {
    enableRequests++;
    final accepted = await onEnable();
    if (!isSlow) isOn = accepted;
    return accepted;
  }

  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async {
    if (!isOn) throw StateError('Bluetooth is off');
    scans++;
  }

  @override
  Future<void> stopScan() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BleDialogController dialog;
  late LocalizationService localization;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    localization = LocalizationService();
    await localization.init(const Locale('en'));
    GetIt.instance.registerSingleton(localization);
    GetIt.instance.registerSingleton(InlineImageProvider());
    dialog = GetIt.instance.registerSingleton(BleDialogController());
  });

  tearDown(() async {
    UniversalBle.clearQueue();
    await GetIt.instance.reset();
  });

  _FakeBluetooth useBluetooth(Future<bool> Function() onEnable,
      {bool isOn = false}) {
    final bluetooth = _FakeBluetooth(onEnable: onEnable, isOn: isOn);
    UniversalBle.setInstance(bluetooth);
    return bluetooth;
  }

  group('checkAdapterState', () {
    test('continues once Bluetooth has been turned on', () async {
      useBluetooth(() async => true);

      expect(await checkAdapterState(), isTrue);
      expect(dialog.status.value, BleDialogStatus.searching);
    });

    for (final accepted in [true, false]) {
      testWidgets('waits for a slow adapter that answers $accepted',
          (tester) async {
        final bluetooth = useBluetooth(() async => accepted)..isSlow = true;

        bool? result;
        checkAdapterState().then((value) => result = value).ignore();
        await tester.pump(const Duration(milliseconds: 500));
        expect(result, isNull);
        bluetooth.isOn = true;
        await tester.pump(const Duration(milliseconds: 500));

        expect(result, isTrue);
        expect(dialog.status.value, BleDialogStatus.searching);
      });
    }

    testWidgets('stops when the person cancels before Bluetooth is on',
        (tester) async {
      useBluetooth(
          () => Future.delayed(const Duration(seconds: 2), () => true));

      final result = checkAdapterState();
      await tester.pump(const Duration(seconds: 1));
      ConnectState.stopAllBleOperations().ignore();
      await tester.pump(const Duration(seconds: 2));

      expect(await result, isFalse);
      expect(dialog.status.value, BleDialogStatus.searching);
    });

    testWidgets('says that Bluetooth is off when the person declines',
        (tester) async {
      useBluetooth(() async => false);

      final result = checkAdapterState();
      await tester.pump(const Duration(seconds: 3));

      expect(await result, isFalse);
      expect(dialog.status.value, BleDialogStatus.error);
      expect(dialog.message.value, localization.l10n.turnOnBluetoothMessage);
    });

    test('says that Bluetooth is off when it cannot be turned on', () async {
      useBluetooth(() async => throw UnsupportedError('not supported'));

      expect(await checkAdapterState(), isFalse);
      expect(dialog.status.value, BleDialogStatus.error);
      expect(dialog.message.value, localization.l10n.turnOnBluetoothMessage);
    });

    test('does not ask when Bluetooth is already on', () async {
      final bluetooth = useBluetooth(() async => true, isOn: true);

      expect(await checkAdapterState(), isTrue);
      expect(bluetooth.enableRequests, 0);
    });
  });

  testWidgets('a transfer searches for a badge after Bluetooth is turned on',
      (tester) async {
    final bluetooth = useBluetooth(() async => true);
    late BuildContext context;
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => BadgeScanProvider(),
      child: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      }),
    ));
    final savedBadge = {
      'messages': [
        {
          'text': ['00'],
          'flash': false,
          'marquee': false,
          'speed': '0x70',
          'mode': '0x00',
        }
      ]
    };

    BadgeMessageProvider()
        .checkAndTransfer(
            null, null, null, null, null, null, savedBadge, true, context)
        .ignore();
    await tester.pump(const Duration(seconds: 1));

    expect(bluetooth.enableRequests, 1);
    expect(bluetooth.scans, 1);
    expect(dialog.status.value, BleDialogStatus.searching);

    // No badge is nearby, so the search ends with an error in the dialog.
    await tester.pump(const Duration(seconds: 15));
    expect(dialog.message.value, localization.l10n.noBadgesFound);
  });
}
