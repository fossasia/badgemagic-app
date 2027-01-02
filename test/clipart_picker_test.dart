import 'dart:convert';
import 'dart:io';

import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/view/widgets/save_badge_card.dart';

import 'package:badgemagic/badge_effect/flash_effect.dart';
import 'package:badgemagic/others/globals.dart' show scaffoldMessengerKey;
import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/providers/usb_transfer_provider.dart';
import 'package:badgemagic/view/home_screen.dart';
import 'package:badgemagic/view/save_badge_screen.dart';
import 'package:badgemagic/view/widgets/badge_clipart_picker.dart';
import 'package:badgemagic/view/widgets/badge_text_input_field.dart';
import 'package:badgemagic/view/widgets/speed_dial.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_localizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const double _navigationBar = 48;

class _FakePathProvider extends PathProviderPlatform {
  final String path;

  _FakePathProvider(this.path);

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  late Directory documents;
  late InlineImageProvider images;

  setUp(() async {
    documents = Directory.systemTemp.createTempSync('clipart_picker_test');
    PathProviderPlatform.instance = _FakePathProvider(documents.path);
    SharedPreferences.setMockInitialValues({});
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    images = GetIt.instance<InlineImageProvider>();
  });

  tearDown(() async {
    await GetIt.instance.reset();
    documents.deleteSync(recursive: true);
  });

  Future<void> pumpHome(WidgetTester tester,
      {Size screen = const Size(360, 780)}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = screen * 3;
    tester.view.padding =
        const FakeViewPadding(top: 24 * 3, bottom: _navigationBar * 3);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final loading = images.generateImageCache();
      expect(images.generateImageCache(), same(loading));
      await loading;
      expect(images.isCacheInitialized, isTrue);
      expect(images.vectors.toSet(), hasLength(images.vectors.length));
    });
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
              create: (context) =>
                  SpeedDialProvider(context.read<AnimationBadgeProvider>())),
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
            home: const HomeScreen(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> openPicker(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.tag_faces_outlined));
    await settle(tester);
    expect(find.byType(BadgeClipartPicker), findsOneWidget);
  }

  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('Editing a saved badge keeps the home draft and its settings',
      (tester) async {
    final file = File('${documents.path}/Card.json');
    const original =
        '{"messages":[{"text":["aa"],"mode":"0x01","speed":"0x60","flash":true}]}';
    file.writeAsStringSync(original);
    final texts = File('${documents.path}/badge_original_texts.json');
    texts.writeAsStringSync('{"Card.json":"Saved"}');
    await pumpHome(tester);
    final field = find.byType(BadgeTextInputField);
    final home = tester.element(field);
    final draft = images.getController();
    draft.value = const TextEditingValue(
        text: 'My draft', selection: TextSelection.collapsed(offset: 2));
    home.read<SpeedDialProvider>().setDialValue(3);
    await tester.pump();
    home.read<AnimationBadgeProvider>().stopAnimation();
    await settle(tester);

    // Let file I/O complete while the animated preview continues to run.
    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ready(), isTrue);
    }

    Navigator.of(home)
        .push(MaterialPageRoute(builder: (_) => const SaveBadgeScreen()));
    await settle(tester);
    for (final save in [false, true]) {
      await tester.tap(find.byIcon(Icons.edit));
      await settle(tester);
      final editor = tester.widget<BadgeTextInputField>(field).controller;
      await waitFor(() => editor.text == 'Saved');
      expect(draft.text, 'My draft');
      final editing = tester.element(field);
      expect(editing.read<SpeedDialProvider>().getOuterValue(), 7);
      expect(
          editing.read<AnimationBadgeProvider>().isEffectActive(FlashEffect()),
          isTrue);

      final local = editing.read<InlineImageProvider>();
      expect(local.imageCache, same(images.imageCache));
      expect(local.vectors, same(images.vectors));
      expect(local.getController(), isNot(same(draft)));
      editor.text = 'Changed';
      if (save) {
        await tester.tap(find.text('Save'));
        await settle(tester);
        await tester
            .tap(find.byKey(const Key('save_changes_overwrite_option')));
        await waitFor(() =>
            find.byType(HomeScreen, skipOffstage: false).evaluate().length ==
            1);
        expect(texts.readAsStringSync(), '{"Card.json":"Changed"}');
        final expected = await Converters().messageTohex('Changed', false);
        final saved = jsonDecode(file.readAsStringSync());
        expect(saved['messages'][0]['text'], expected);
        final card = tester.widget<SaveBadgeCard>(find.byType(SaveBadgeCard));
        expect(card.badgeData.value['messages'][0]['text'], expected);
      } else {
        await openPicker(tester);
        await tester.tap(find
            .descendant(
                of: find.byType(BadgeClipartPicker),
                matching: find.byType(Image))
            .first);
        await settle(tester);
        expect(editor.text, contains('<<'));
        await tester.tap(find.byIcon(Icons.close));
        await settle(tester);
        await tester.binding.handlePopRoute();
        expect(file.readAsStringSync(), original);
      }
      await settle(tester);
      expect(find.byType(SaveBadgeScreen), findsOneWidget);
    }

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(tester.widget<BadgeTextInputField>(field).controller, same(draft));
    expect(draft.text, 'My draft');
    expect(draft.selection.baseOffset, 2);
    expect(home.read<SpeedDialProvider>().getOuterValue(), 3);
    expect(home.read<AnimationBadgeProvider>().isEffectActive(FlashEffect()),
        isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('badge_text'), 'My draft');
    expect(prefs.getInt('badge_speed'), 3);
    await closeApp(tester);
  });

  testWidgets('Picker leaves the dial and the text field untouched',
      (tester) async {
    await pumpHome(tester);
    final dial = tester.getRect(find.byType(RadialDial));
    await openPicker(tester);

    expect(tester.getRect(find.byType(RadialDial)), dial);
    final picker = tester.getRect(find.byType(BadgeClipartPicker));
    expect(
        picker.top,
        moreOrLessEquals(
            tester.getRect(find.byType(BadgeTextInputField)).bottom,
            epsilon: 0.01));
    expect(picker.bottom, lessThanOrEqualTo(780 - _navigationBar));
    await closeApp(tester);
  });

  testWidgets('Picker closes with X, smiley, tap outside and back button',
      (tester) async {
    await pumpHome(tester);
    final closers = <Future<void> Function()>[
      () => tester.tap(find.byIcon(Icons.close)),
      () => tester.tap(find.byIcon(Icons.tag_faces_outlined),
          warnIfMissed: false),
      () => tester.tapAt(const Offset(180, 130)),
      () => tester.binding.handlePopRoute(),
    ];
    for (final close in closers) {
      await openPicker(tester);
      await close();
      await settle(tester);
      expect(find.byType(BadgeClipartPicker), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
    }
    await closeApp(tester);
  });

  testWidgets('Picker stays open while several cliparts are added',
      (tester) async {
    await pumpHome(tester);
    await openPicker(tester);
    final tiles = find.descendant(
        of: find.byType(BadgeClipartPicker), matching: find.byType(Image));
    await tester.tap(tiles.at(0));
    await tester.tap(tiles.at(1));
    await settle(tester);

    expect(RegExp(r'<<\d+>>').allMatches(images.getController().text),
        hasLength(2));
    expect(find.byType(BadgeClipartPicker), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets(
      'Editing a saved clipart refreshes its tile without changing its ID',
      (tester) async {
    const name = 'data_heart.json';
    File('${documents.path}/$name').writeAsStringSync('[[1,0],[0,1]]');
    await pumpHome(tester);
    await openPicker(tester);
    final tile = find
        .descendant(
            of: find.byType(BadgeClipartPicker), matching: find.byType(Image))
        .first;
    final original = tester.widget<Image>(tile).image as MemoryImage;
    final key = images.imageCache.keys.whereType<List>().single;
    const edited = [
      [0, 1],
      [1, 0]
    ];

    final helper = FileHelper();
    await tester.runAsync(() async {
      expect(await helper.updateClipart(name, edited), isTrue);
    });
    await settle(tester);

    expect(images.clipartsCache[name], edited);
    expect(images.imageCache.keys.whereType<List>().single, same(key));
    final updated = tester.widget<Image>(tile).image as MemoryImage;
    expect(updated.bytes, isNot(orderedEquals(original.bytes)));
    expect(updated.bytes, same(images.imageCache[key]));
    await tester.tap(tile);
    expect(images.getController().text, '<<${key[1]}>>');
    await closeApp(tester);
  });

  test('Deleting an icon keeps other placeholders stable in both font modes',
      () async {
    final helper = FileHelper();
    await helper.saveImage([
      [true]
    ]);
    final first = images.imageCache.keys.whereType<List>().single;
    await helper.saveImageWithName([
      [true, true]
    ], 'Second');
    final second = images.imageCache.keys.whereType<List>().last;
    images.insertInlineImage(second);
    final text = images.getController().text;
    final converter = Converters();
    final expected = await converter.messageTohex(text, false);
    expect(expected, isNotEmpty);

    await helper.deleteFile(first.first);
    images.removeFromCache(first.first);
    expect(images.imageCache.containsKey(first), isFalse);
    expect(images.clipartsCache.containsKey(first.first), isFalse);
    await helper.saveImageWithName([
      [true]
    ], 'Third');

    final keys = images.imageCache.keys.whereType<List>();
    expect(images.clipartsCache.keys,
        unorderedEquals(keys.map((key) => key.first)));
    expect(keys, hasLength(2));
    expect(keys.map((key) => key[1]).toSet(), hasLength(2));
    expect(images.clipartKey(second.first), same(second));
    expect(await converter.messageTohex(text, false), expected);
    GetIt.I<FontProvider>().changeFont('Test');
    expect(await converter.messageTohex(text, false), expected);
  });

  test(
      'saving during startup waits for built-ins and publishes complete entries',
      () async {
    final helper = FileHelper();
    await File('${documents.path}/data_existing.json').writeAsString('[[1]]');
    var incomplete = false;
    images.addListener(() {
      incomplete |= images.clipartsCache.keys
          .any((key) => images.clipartKey(key) == null);
    });
    final loading = images.generateImageCache();
    expect(
        await helper.saveImage([
          [true, true]
        ]),
        isTrue);
    await loading;
    expect(incomplete, isFalse);
    expect(images.vectors, isNotEmpty);
    expect(images.imageCache.keys.whereType<List>().map((key) => key[1]),
        [images.vectors.length, images.vectors.length + 1]);
  });

  test('index errors leave existing artwork readable and unchanged', () async {
    final helper = FileHelper();
    final artwork = File('${documents.path}/data_existing.json');
    await artwork.writeAsString('[[1]]');
    final index = File('${documents.path}/.clipart-ids');
    await index.writeAsString('{');
    await helper.loadImageCacheFromFiles();
    expect(images.clipartKey('data_existing.json'), isNotNull);
    expect(await index.readAsString(), '{');
    await index.writeAsString('[null, "data_existing.json"]');
    await Directory('${index.path}.tmp').create();
    await File('${documents.path}/data_new.json').writeAsString('[[1,1]]');
    await helper.loadImageCacheFromFiles();
    expect(images.imageKeyForIndex(1), ['data_existing.json', 1]);
    expect(images.imageKeyForIndex(2), ['data_new.json', 2]);
    expect(await artwork.readAsString(), '[[1]]');
    expect(await index.readAsString(), '[null, "data_existing.json"]');
  });

  test('edits, deletion and reload preserve IDs even past 99', () async {
    final helper = FileHelper();
    Future<void> restart() async {
      images.imageCache = {for (var i = 0; i < 99; i++) i: null};
      images.isCacheInitialized = true;
      await helper.loadImageCacheFromFiles();
    }

    final first = File('${documents.path}/data_first.json');
    final last = File('${documents.path}/data_last.json');
    await first.writeAsString('[[1]]');
    await last.writeAsString('[[1,1]]');
    await last.setLastModified(DateTime(2019));
    await restart();
    expect((images.clipartKey('data_first.json') as List).last, 99);
    final key = images.clipartKey('data_last.json') as List;
    images.insertInlineImage(key);
    expect(images.getController().text, '<<100>>');
    await Future.wait([
      helper.updateClipart('data_last.json', [
        [1, 1, 1]
      ]),
      FileHelper().updateClipart('data_last.json', [
        [1, 0, 1]
      ]),
    ]);
    expect(images.clipartsCache['data_last.json'], [
      [1, 0, 1]
    ]);
    await restart();
    expect(images.imageKeyForIndex(100), ['data_last.json', 100]);
    final converter = Converters();
    for (final font in [null, 'Test']) {
      GetIt.I<FontProvider>().changeFont(font);
      expect(await converter.messageTohex('<<100>>', false),
          ['0000000000500000000000']);
    }
    await Future.wait<void>([
      helper.updateClipart('data_last.json', [
        [1]
      ]).then((_) {}),
      FileHelper().deleteFile('data_last.json'),
    ]);
    expect(images.imageKeyForIndex(100), isNull);
    expect(
        await helper.updateClipart('data_last.json', [
          [1]
        ]),
        isFalse);
    await helper.saveImage([
      [true]
    ]);
    await restart();
    expect(images.imageKeyForIndex(100), isNull);
    expect(images.imageKeyForIndex(101), isNotNull);
    expect(await last.exists(), isFalse);
    expect(await first.readAsString(), '[[1]]');
  });

  testWidgets('Picker fits on a small screen', (tester) async {
    await pumpHome(tester, screen: const Size(320, 480));
    await openPicker(tester);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });
}
