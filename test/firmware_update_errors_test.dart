import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/models/hardware_variant.dart';
import 'package:badgemagic/others/globals.dart' as globals;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/firmware_update_usb.dart';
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

const String _checkFailed = 'Firmware update check failed, please retry';
const String _noNewVersion = 'No new firmware versions found';
const String _downloadFailed = 'Error: Firmware download failed, please retry';

http.Response _release(List<String> assetNames) => http.Response(
      json.encode({
        'tag_name': 'v1.0',
        'published_at': '2026-12-01T00:00:00Z',
        'assets': [
          for (final name in assetNames)
            {
              'name': name,
              'browser_download_url': 'https://example.com/$name',
            },
        ],
      }),
      200,
    );

MockClient _client(http.Response Function(http.Request) handler) =>
    MockClient((request) async => handler(request));

Never _offline() => throw const SocketException('Failed host lookup');

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'developer_mode': true,
      'firmware_hardware_variant': HardwareVariant.usbC4Key.name,
    });
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
  });

  tearDown(() => GetIt.instance.reset());

  group('checkForUpdates', () {
    Future<Map<String, dynamic>?> check(MockClient client) =>
        http.runWithClient(
          () => WchUsbIspFlasher().checkForUpdates(HardwareVariant.usbC4Key),
          () => client,
        );

    test('throws without an internet connection', () {
      expect(
          check(_client((_) => _offline())), throwsA(isA<SocketException>()));
    });

    test('throws when the server returns an error', () {
      expect(check(_client((_) => http.Response('rate limited', 403))),
          throwsA(isA<HttpException>()));
    });

    test('throws when the release has no version or no asset list', () {
      for (final release in [
        {'assets': []},
        {'tag_name': '', 'assets': []},
        {'tag_name': 'v1.0'},
      ]) {
        expect(check(_client((_) => http.Response(json.encode(release), 200))),
            throwsFormatException);
      }
    });

    test('returns null when no firmware matches the badge', () async {
      expect(
          await check(
              _client((_) => _release(['badgemagic-ch582-micro-b-2key.bin']))),
          isNull);
    });

    test('returns the matching firmware', () async {
      final update = await check(
          _client((_) => _release(['badgemagic-ch582-usb-c-4key.bin'])));
      expect(update?['version'], 'v1.0');
      expect(update?['downloadUrl'],
          'https://example.com/badgemagic-ch582-usb-c-4key.bin');
    });
  });

  group('Settings screen', () {
    Future<void> pumpSettings(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 2400);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => BadgeScanProvider()),
            ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
          ],
          child: ScreenUtilInit(
            designSize: const Size(360, 690),
            builder: (_, __) => MaterialApp(
              scaffoldMessengerKey: globals.scaffoldMessengerKey,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: const SettingsScreen(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> tapAndWait(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('reports a failed update check and allows a retry',
        (tester) async {
      var online = false;
      await http.runWithClient(() async {
        await pumpSettings(tester);
        await tapAndWait(tester, 'Check for Updates');
        expect(find.text(_checkFailed), findsOneWidget);
        expect(find.text(_noNewVersion), findsNothing);

        online = true;
        await tapAndWait(tester, 'Check for Updates');
        expect(find.text(_checkFailed), findsNothing);
        expect(find.text('New Firmware Available'), findsOneWidget);
      },
          () => _client((_) => online
              ? _release(['badgemagic-ch582-usb-c-4key.bin'])
              : _offline()));
    });

    testWidgets('reports a check that never gets an answer', (tester) async {
      await http.runWithClient(() async {
        await pumpSettings(tester);
        await tapAndWait(tester, 'Check for Updates');
        expect(find.text(_checkFailed), findsNothing);

        await tester.pump(const Duration(seconds: 15));
        await tester.pump();
        expect(find.text(_checkFailed), findsOneWidget);
      }, () => MockClient((_) => Completer<http.Response>().future));
    });

    for (final online in [true, false]) {
      testWidgets(
          'ignores a ${online ? 'successful' : 'failed'} check after the badge '
          'model was changed', (tester) async {
        final gate = Completer<void>();
        await http.runWithClient(() async {
          await pumpSettings(tester);
          await tapAndWait(tester, 'Check for Updates');

          await tapAndWait(tester, HardwareVariant.usbC4Key.label);
          await tester.tap(find.text(HardwareVariant.microUsb2Key.label).last);
          await tester.pump(const Duration(milliseconds: 500));

          gate.complete();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.text('New Firmware Available'), findsNothing);
          expect(find.text(_checkFailed), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsNothing);
        },
            () => MockClient((_) async {
                  await gate.future;
                  return online
                      ? _release(['badgemagic-ch582-usb-c-4key.bin'])
                      : _offline();
                }));
      });
    }

    testWidgets('still says when there is no new firmware', (tester) async {
      await http.runWithClient(() async {
        await pumpSettings(tester);
        await tapAndWait(tester, 'Check for Updates');
        expect(find.text(_noNewVersion), findsOneWidget);
        expect(find.text(_checkFailed), findsNothing);
      }, () => _client((_) => _release([])));
    });

    testWidgets('reports a failed firmware download and allows a retry',
        (tester) async {
      var downloads = 0;
      await http.runWithClient(() async {
        await pumpSettings(tester);
        await tapAndWait(tester, 'Check for Updates');
        await tapAndWait(tester, 'Flash via USB');
        await tapAndWait(tester, 'Start Flash');

        expect(find.text(_downloadFailed), findsOneWidget);
        expect(downloads, 1);

        await tapAndWait(tester, 'Flash via USB');
        await tapAndWait(tester, 'Start Flash');
        expect(downloads, 2);
      },
          () => _client((request) {
                if (request.url.host != 'example.com') {
                  return _release(['badgemagic-ch582-usb-c-4key.bin']);
                }
                downloads++;
                return _offline();
              }));
    }, skip: !Platform.isLinux);

    testWidgets('reports a download that never gets an answer', (tester) async {
      await http.runWithClient(() async {
        await pumpSettings(tester);
        await tapAndWait(tester, 'Check for Updates');
        await tapAndWait(tester, 'Flash via USB');
        await tapAndWait(tester, 'Start Flash');
        expect(find.text(_downloadFailed), findsNothing);

        await tester.pump(const Duration(minutes: 1));
        await tester.pump();
        expect(find.text(_downloadFailed), findsOneWidget);
      },
          () => MockClient((request) async => request.url.host == 'example.com'
              ? await Completer<http.Response>().future
              : _release(['badgemagic-ch582-usb-c-4key.bin'])));
    }, skip: !Platform.isLinux);

    testWidgets('reports a release without a download link', (tester) async {
      final release = json.encode({
        'tag_name': 'v1.0',
        'assets': [
          {'name': 'badgemagic-ch582-usb-c-4key.bin'},
        ],
      });
      await http.runWithClient(() async {
        await pumpSettings(tester);
        await tapAndWait(tester, 'Check for Updates');
        await tapAndWait(tester, 'Flash via USB');
        await tapAndWait(tester, 'Start Flash');
        expect(find.text(_downloadFailed), findsOneWidget);
      }, () => _client((_) => http.Response(release, 200)));
    }, skip: !Platform.isLinux);
  });
}
