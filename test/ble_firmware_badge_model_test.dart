import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/models/hardware_variant.dart';
import 'package:badgemagic/others/globals.dart' as globals;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/firmware_update_ble.dart';
import 'package:badgemagic/providers/firmware_update_usb.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/settings_screen.dart';
import 'package:badgemagic/view/widgets/firmware_update_dialog.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<Map<String, dynamic>> _assets(List<String> names) => [
      for (final name in names)
        {'name': name, 'browser_download_url': 'https://example.com/$name'},
    ];

final _release = _assets([
  'badgemagic-ch582-usb-c-4key.bin',
  'badgemagic-ch582-usb-c-4key_slotA.bin',
  'badgemagic-ch582-usb-c-4key_slotB.bin',
  'badgemagic-ch582-usb-c-2key.bin',
  'badgemagic-ch582-micro-b-2key_slotA.bin',
  'badgemagic-ch582-micro-b-2key_slotB.bin',
]);

void main() {
  group('downloadFirmwareBinaryFromRemote', () {
    Future<List<String>> download(
        HardwareVariant variant, List<Map<String, dynamic>> assets) async {
      final requested = <String>[];
      await http.runWithClient(
        () => FirmwareUpdateService().downloadFirmwareBinaryFromRemote(
          activeSlot: ActiveSlot.slotA,
          releaseAssets: assets,
          hardwareVariant: variant,
        ),
        () => MockClient((request) async {
          requested.add(request.url.pathSegments.last);
          return http.Response('firmware', 200);
        }),
      );
      return requested;
    }

    test('downloads the file for the selected badge model', () async {
      final assets = [
        ..._release,
        ..._assets(['badgemagic-ch582-usb-c-2key_slotB.bin']),
      ];
      expect(await download(HardwareVariant.usbC4Key, assets),
          ['badgemagic-ch582-usb-c-4key_slotB.bin']);
      expect(await download(HardwareVariant.usbC2Key, assets),
          ['badgemagic-ch582-usb-c-2key_slotB.bin']);
    });

    test('fails when there is no file for the selected badge model', () {
      expect(download(HardwareVariant.usbC2Key, _release), throwsException);
    });
  });

  group('Update check', () {
    setUp(() async {
      setupLocator();
      await GetIt.instance<LocalizationService>().init(const Locale('en'));
    });

    tearDown(() => GetIt.instance.reset());

    Future<Map<String, dynamic>?> check(
            HardwareVariant variant, List<String> names) =>
        http.runWithClient(
          () => WchUsbIspFlasher().checkForUpdates(variant),
          () => MockClient((_) async => http.Response(
              json.encode({'tag_name': 'v1.0', 'assets': _assets(names)}),
              200)),
        );

    test('USB flashing never uses an OTA file', () async {
      const otaFiles = [
        'badgemagic-ch582-usb-c-4key_slotA.bin',
        'badgemagic-ch582-usb-c-4key_slotB.bin',
      ];
      const usbFile = 'badgemagic-ch582-usb-c-4key.bin';

      final both =
          await check(HardwareVariant.usbC4Key, [...otaFiles, usbFile]);
      expect(both?['downloadUrl'], endsWith('/$usbFile'));
      expect(both?['hasUsbFirmware'], isTrue);
      expect(both?['hasOtaFirmware'], isTrue);

      final otaOnly = await check(HardwareVariant.usbC4Key, otaFiles);
      expect(otaOnly?['downloadUrl'], isNull);
      expect(otaOnly?['hasUsbFirmware'], isFalse);
      expect(otaOnly?['hasOtaFirmware'], isTrue);

      expect(await check(HardwareVariant.usbC2Key, otaFiles), isNull);
    });

    for (final (usb, ble) in [(true, false), (false, true)]) {
      testWidgets('startup dialog offers only ${usb ? 'USB' : 'BLE'} flashing',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          home: FirmwareUpdateDialog(
            version: 'v1.0',
            date: '',
            releaseAssets: const [],
            service: FirmwareUpdateService(),
            downloadUrl: usb ? 'https://example.com/firmware.bin' : '',
            hasOtaFirmware: ble,
          ),
        ));

        expect(find.text('Flash via USB'),
            usb && Platform.isLinux ? findsOneWidget : findsNothing);
        expect(find.text('Flash via BLE'), ble ? findsOneWidget : findsNothing);
      });
    }

    for (final (variant, usb, ble) in [
      (HardwareVariant.usbC4Key, true, true),
      (HardwareVariant.usbC2Key, true, false),
      (HardwareVariant.microUsb2Key, false, true),
    ]) {
      testWidgets(
          'offers only the available flash options for ${variant.label}',
          (tester) async {
        SharedPreferences.setMockInitialValues({
          'developer_mode': true,
          'firmware_hardware_variant': variant.name,
        });
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 2400);
        addTearDown(tester.view.reset);

        await http.runWithClient(
          () async {
            await tester.pumpWidget(
              MultiProvider(
                providers: [
                  ChangeNotifierProvider(create: (_) => BadgeScanProvider()),
                  ChangeNotifierProvider(
                      create: (_) => AnimationBadgeProvider()),
                ],
                child: ScreenUtilInit(
                  designSize: const Size(360, 690),
                  builder: (_, __) => MaterialApp(
                    scaffoldMessengerKey: globals.scaffoldMessengerKey,
                    localizationsDelegates:
                        AppLocalizations.localizationsDelegates,
                    home: const SettingsScreen(),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(find.text('Check for Updates'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
          },
          () => MockClient((_) async => http.Response(
              json.encode({'tag_name': 'v1.0', 'assets': _release}), 200)),
        );

        void expectOptions() {
          expect(find.text('New Firmware Available'), findsOneWidget);
          expect(find.text('Flash via USB'),
              usb && Platform.isLinux ? findsOneWidget : findsNothing);
          expect(
              find.text('Flash via BLE'), ble ? findsOneWidget : findsNothing);
        }

        expectOptions();

        // Switching developer mode off and on again must not change that.
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.text('Developer Mode'));
          await tester.pump(const Duration(milliseconds: 300));
        }
        expectOptions();
      });
    }
  });
}
