import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/globals.dart' show scaffoldMessengerKey;
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/providers/usb_transfer_provider.dart';
import 'package:badgemagic/storage/badge_text_storage.dart';
import 'package:badgemagic/view/home_screen.dart';
import 'package:badgemagic/view/save_badge_screen.dart';
import 'package:badgemagic/view/widgets/badge_text_input_field.dart';
import 'package:badgemagic/view/widgets/save_badge_card.dart';
import 'package:badgemagic/view/widgets/save_badge_dialog.dart';
import 'package:badgemagic/view/widgets/save_changes_dialog.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_localizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String path;
  _FakePathProvider(this.path);

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  late Directory documents;
  late PathProviderPlatform previousPathProvider;
  late InlineImageProvider images;

  setUp(() async {
    documents = Directory.systemTemp.createTempSync('save_as_badge_test_');
    previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    SharedPreferences.setMockInitialValues({});
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    images = GetIt.instance<InlineImageProvider>();
  });

  tearDown(() async {
    PathProviderPlatform.instance = previousPathProvider;
    await GetIt.instance.reset();
    if (documents.existsSync()) {
      try {
        documents.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  /// Lets real file I/O and frame animations progress cleanly under fakeAsync.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Waits for async disk I/O + navigation transitions under fakeAsync.
  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue);
  }

  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> seedSavedBadge(String name, String text) async {
    final saved = await SavedBadgeProvider()
        .saveBadgeData(name, text, false, false, false, 1, 1);
    expect(saved, isTrue);
  }

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360, 780) * 3;
    addTearDown(tester.view.reset);

    await tester.runAsync(() => images.generateImageCache());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InlineImageProvider>.value(value: images),
          ChangeNotifierProvider<FontProvider>.value(
              value: GetIt.instance<FontProvider>()),
          ChangeNotifierProvider<BadgeScanProvider>.value(
              value: GetIt.instance<BadgeScanProvider>()),
          ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
          ChangeNotifierProvider(
            create: (ctx) =>
                SpeedDialProvider(ctx.read<AnimationBadgeProvider>()),
          ),
          ChangeNotifierProvider(create: (_) => UsbTransferProvider()),
        ],
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            scaffoldMessengerKey: scaffoldMessengerKey,
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              flutter_localizations.GlobalMaterialLocalizations.delegate,
            ],
            home: home,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  TextEditingController editorController(WidgetTester tester) {
    return tester
        .widget<BadgeTextInputField>(find.byType(BadgeTextInputField))
        .controller;
  }

  group('FileHelper.suggestCopyName', () {
    test('appends 2 when creating first copy', () {
      expect(
        FileHelper.suggestCopyName('Greeting.json', ['Greeting.json']),
        'Greeting 2',
      );
      expect(
        FileHelper.suggestCopyName('Heart.json', ['Heart.json']),
        'Heart 2',
      );
    });

    test('increments existing copy number and skips taken names', () {
      expect(
        FileHelper.suggestCopyName(
          'Greeting.json',
          ['Greeting.json', 'Greeting 2.json'],
        ),
        'Greeting 3',
      );
      expect(
        FileHelper.suggestCopyName(
          'Greeting 2.json',
          ['Greeting.json', 'Greeting 2.json'],
        ),
        'Greeting 3',
      );
      expect(
        FileHelper.suggestCopyName('Heart.json', ['heart 2.json']),
        'Heart 3',
      );
    });

    test('does not increment year-like numbers and clamps to maxLength', () {
      expect(
        FileHelper.suggestCopyName(
          'Workshop 2026.json',
          ['Workshop 2026.json'],
        ),
        'Workshop 2026 2',
      );
      final longName = 'A' * 200;
      final suggested =
          FileHelper.suggestCopyName('$longName.json', [longName]);
      expect(suggested.length, lessThanOrEqualTo(200));
      expect(suggested, endsWith(' 2'));

      final splitEmojiName = '${'A' * 197}😀';
      expect(
        FileHelper.suggestCopyName('$splitEmojiName.json', [splitEmojiName]),
        '${'A' * 197} 2',
      );
      final fittingEmojiName = '${'A' * 196}😀';
      expect(
        FileHelper.suggestCopyName(
            '$fittingEmojiName.json', [fittingEmojiName]),
        '${'A' * 196}😀 2',
      );

      final multiByteName = 'é' * 125;
      final byteLimited =
          FileHelper.suggestCopyName('$multiByteName.json', [multiByteName]);
      expect(utf8.encode('$byteLimited.json').length, lessThanOrEqualTo(255));
      expect(byteLimited, '${'é' * 124} 2');

      final hugeGrapheme = 'a${'\u0301' * 124}';
      expect(
        FileHelper.suggestCopyName('$hugeGrapheme.json', [hugeGrapheme, '2']),
        '3',
      );
    });

    test('suggestSaveAsName reads existing files on disk', () async {
      await File('${documents.path}/Heart.json').writeAsString('{}');
      await File('${documents.path}/Heart 2.json').writeAsString('{}');
      expect(
        await FileHelper().suggestSaveAsName('Heart.json'),
        'Heart 3',
      );
    });
  });

  group('Saved badge Save and Save as flow', () {
    testWidgets(
        'tapping edit on SaveBadgeCard opens editor without confirmation dialog',
        (tester) async {
      await tester.runAsync(() => seedSavedBadge('Greeting', 'Hello'));
      await pumpApp(tester, const SaveBadgeScreen());

      await tester.tap(find.byIcon(Icons.edit));
      await settle(tester);

      expect(find.text('Do you want to edit this badge?'), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);

      await closeApp(tester);
    });

    testWidgets(
        'editing a saved badge shows Save changes without filename and Save as creates a copy',
        (tester) async {
      const longOriginalName = 'My very long conference greeting badge';
      await tester.runAsync(() => seedSavedBadge(longOriginalName, 'Hello'));
      final originalFile = File('${documents.path}/$longOriginalName.json');
      final originalJsonBefore = originalFile.readAsStringSync();
      await pumpApp(tester, const SaveBadgeScreen());

      await tester.tap(find.byIcon(Icons.edit));
      await settle(tester);
      await waitFor(tester, () => editorController(tester).text == 'Hello');

      editorController(tester).text = 'HI 40C3';
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);

      expect(find.byType(SaveChangesDialog), findsOneWidget);
      expect(find.text('Save changes'), findsOneWidget);
      expect(find.text('Replaces the original'), findsOneWidget);
      expect(find.text('Keeps the original, adds a new one'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SaveChangesDialog),
          matching: find.textContaining(longOriginalName),
        ),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('save_changes_save_as_option')));
      await settle(tester);

      expect(find.byType(SaveBadgeDialog), findsOneWidget);
      expect(find.text('Save as'), findsOneWidget);
      expect(find.text('Badge name'), findsOneWidget);

      final nameField = tester.widget<TextField>(
        find.descendant(
          of: find.byType(SaveBadgeDialog),
          matching: find.byType(TextField),
        ),
      );
      expect(nameField.controller?.text, '$longOriginalName 2');

      await tester.tap(
        find.descendant(
          of: find.byType(SaveBadgeDialog),
          matching: find.text('Save'),
        ),
      );
      await waitFor(
          tester, () => find.byType(SaveBadgeScreen).evaluate().isNotEmpty);
      await settle(tester);

      expect(find.byType(SaveBadgeScreen), findsOneWidget);
      expect(originalFile.existsSync(), isTrue);
      expect(originalFile.readAsStringSync(), originalJsonBefore);
      final copyFile = File('${documents.path}/$longOriginalName 2.json');
      expect(copyFile.existsSync(), isTrue);
      expect(copyFile.readAsStringSync(), isNot(originalJsonBefore));
      final copyJson =
          jsonDecode(copyFile.readAsStringSync()) as Map<String, dynamic>;
      expect((copyJson['messages'] as List).isNotEmpty, isTrue);
      await tester.runAsync(() async {
        expect(
          await BadgeTextStorage.getOriginalText('$longOriginalName.json'),
          'Hello',
        );
        expect(
          await BadgeTextStorage.getOriginalText('$longOriginalName 2.json'),
          'HI 40C3',
        );
      });
      expect(find.byType(SaveBadgeCard), findsNWidgets(2));

      await closeApp(tester);
    });

    testWidgets('Save as refuses to overwrite the original source badge',
        (tester) async {
      await tester.runAsync(() => seedSavedBadge('Heart', 'Hello'));
      final originalFile = File('${documents.path}/Heart.json');
      final originalJsonBefore = originalFile.readAsStringSync();
      await pumpApp(tester, const SaveBadgeScreen());

      await tester.tap(find.byIcon(Icons.edit));
      await settle(tester);
      await waitFor(tester, () => editorController(tester).text == 'Hello');

      editorController(tester).text = 'Changed';
      await tester.pump();

      await tester.tap(find.text('Save'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('save_changes_save_as_option')));
      await settle(tester);

      for (final candidate in ['Heart', 'heart']) {
        await tester.enterText(
          find.descendant(
            of: find.byType(SaveBadgeDialog),
            matching: find.byType(TextField),
          ),
          candidate,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(SaveBadgeDialog),
            matching: find.text('Save'),
          ),
        );
        await settle(tester);

        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Overwrite'), findsNothing);
        expect(find.byType(SaveBadgeDialog), findsOneWidget);
        expect(originalFile.readAsStringSync(), originalJsonBefore);
      }

      await closeApp(tester);
    });

    testWidgets(
        'choosing Save in Save changes replaces only the original badge',
        (tester) async {
      await tester.runAsync(() => seedSavedBadge('Greeting', 'Hello'));
      await pumpApp(tester, const SaveBadgeScreen());

      await tester.tap(find.byIcon(Icons.edit));
      await settle(tester);
      await waitFor(tester, () => editorController(tester).text == 'Hello');

      editorController(tester).text = 'Updated Greeting';
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);

      expect(find.byType(SaveChangesDialog), findsOneWidget);
      await tester.tap(find.byKey(const Key('save_changes_overwrite_option')));
      await waitFor(
          tester, () => find.byType(SaveBadgeScreen).evaluate().isNotEmpty);
      await settle(tester);

      expect(find.byType(SaveBadgeScreen), findsOneWidget);
      expect(find.byType(SaveBadgeCard), findsOneWidget);
      expect(File('${documents.path}/Greeting 2.json').existsSync(), isFalse);
      await tester.runAsync(() async {
        expect(
          await BadgeTextStorage.getOriginalText('Greeting.json'),
          'Updated Greeting',
        );
      });

      await closeApp(tester);
    });

    testWidgets('canceling Save changes keeps edits in the editor',
        (tester) async {
      await tester.runAsync(() => seedSavedBadge('Greeting', 'Hello'));
      await pumpApp(tester, const SaveBadgeScreen());

      await tester.tap(find.byIcon(Icons.edit));
      await settle(tester);
      await waitFor(tester, () => editorController(tester).text == 'Hello');

      editorController(tester).text = 'Draft';
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);

      expect(find.byType(SaveChangesDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(SaveChangesDialog),
          matching: find.text('Cancel'),
        ),
      );
      await settle(tester);

      expect(find.byType(SaveChangesDialog), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(editorController(tester).text, 'Draft');

      await closeApp(tester);
    });

    testWidgets(
        'new badge goes straight to SaveBadgeDialog without Save changes',
        (tester) async {
      await pumpApp(tester, const HomeScreen());

      editorController(tester).text = 'Fresh Badge';
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);

      expect(find.byType(SaveChangesDialog), findsNothing);
      expect(find.byType(SaveBadgeDialog), findsOneWidget);
      expect(find.text('Save Badge'), findsOneWidget);

      await closeApp(tester);
    });
  });
}
