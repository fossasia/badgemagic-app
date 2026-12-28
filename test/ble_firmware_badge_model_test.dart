import 'dart:convert';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/models/hardware_variant.dart';
import 'package:badgemagic/others/globals.dart' as globals;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/firmware_update_ble.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/settings_screen.dart';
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

  group('Flash via BLE', () {
    setUp(() async {
      setupLocator();
      await GetIt.instance<LocalizationService>().init(const Locale('en'));
    });

    tearDown(() => GetIt.instance.reset());

    for (final (variant, offered) in [
      (HardwareVariant.usbC4Key, true),
      (HardwareVariant.usbC2Key, false),
    ]) {
      testWidgets('is ${offered ? '' : 'not '}offered for ${variant.label}',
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

        expect(find.text('New Firmware Available'), findsOneWidget);
        expect(find.text('Flash via BLE'),
            offered ? findsOneWidget : findsNothing);

        // Switching developer mode off and on again must not change that.
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.text('Developer Mode'));
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(find.text('New Firmware Available'), findsOneWidget);
        expect(find.text('Flash via BLE'),
            offered ? findsOneWidget : findsNothing);
      });
    }
  });
}
