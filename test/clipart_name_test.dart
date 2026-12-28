import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/widgets/clipart_list_view.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  group('clipartNameFromFileName', () {
    test('reads the name given when saving', () {
      expect(clipartNameFromFileName('data_Heart_1735390000000.json'), 'Heart');
      expect(clipartNameFromFileName('data_my_logo_1735390000000.json'),
          'my_logo');
    });

    test('returns null for cliparts saved without a name', () {
      expect(clipartNameFromFileName('data_1735390000000.json'), isNull);
      expect(clipartNameFromFileName('badge.json'), isNull);
    });
  });

  testWidgets('Saved clipart list shows each name', (tester) async {
    setupLocator();
    await GetIt.instance<LocalizationService>().init(const Locale('en'));
    addTearDown(GetIt.instance.reset);
    final grid = List.generate(11, (_) => List.filled(11, 1));

    await tester.pumpWidget(
      ChangeNotifierProvider<InlineImageProvider>.value(
        value: GetIt.instance<InlineImageProvider>(),
        child: ScreenUtilInit(
          designSize: const Size(360, 690),
          builder: (_, __) => MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SavedClipartListView(
                images: {
                  'data_my_logo_1735390000000.json': grid,
                  'data_1735390000001.json': grid,
                },
                refreshClipartCallback: (_) async {},
                onClipartSelected: (_) async {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('my logo'), findsOneWidget);
  });
}
