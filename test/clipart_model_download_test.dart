import 'dart:async';
import 'dart:io';

import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/clipart_model_download.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/draw_badge_screen.dart';
import 'package:badgemagic/view/widgets/draw_badge.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final Directory root;

  @override
  Future<String> getApplicationSupportPath() async => root.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const data = [1, 2, 3, 4, 5, 6];
  late Directory root;
  late PathProviderPlatform previous;
  late List<http.BaseRequest> requests;
  late http.StreamedResponse Function() respond;

  ClipartModelFile spec(String name) => ClipartModelFile(name,
      'https://example.test', data.length, sha256.convert(data).toString());
  ClipartModelDownload makeDownload({List<ClipartModelFile>? files}) =>
      ClipartModelDownload(
        files: files ?? [spec('model.gguf')],
        createClient: () => MockClient.streaming((request, _) async {
          requests.add(request);
          return respond();
        }),
      );

  setUp(() {
    previous = PathProviderPlatform.instance;
    root = Directory.systemTemp.createTempSync('clipart_model');
    PathProviderPlatform.instance = _Paths(root);
    SharedPreferences.setMockInitialValues({});
    requests = [];
    respond = () => http.StreamedResponse(Stream.value(data), 200);
  });

  tearDown(() {
    PathProviderPlatform.instance = previous;
    root.deleteSync(recursive: true);
  });

  test('upgrade waits for opt-in, reuses the GGUF, and removes all four files',
      () async {
    final files = ClipartModelDownload.models.map((f) => spec(f.name)).toList();
    await makeDownload(files: [files.first]).setEnabled(true);
    final model = makeDownload(files: files);
    await model.restore();
    expect(model.modelPath, isNull);
    expect(model.canRemoveIncomplete, isTrue);
    expect(requests, hasLength(1));
    final progress = <double>[];
    model.addListener(() => progress.add(model.progress));
    await model.setEnabled(true);
    expect(progress, containsAllInOrder([.25, .5, .75, 1.0]));
    expect(model.status, ModelStatus.ready);
    expect(requests.map((r) => r.url), files.map((f) => f.url));
    final restored = makeDownload(files: files);
    await restored.restore();
    expect(restored.modelPath, model.modelPath);
    expect(requests, hasLength(4));
    final folder = File(restored.modelPath!).parent;
    expect(folder.listSync(), hasLength(4));
    await restored.setEnabled(false);
    expect(folder.listSync(), isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test('a corrupt Pixy file blocks readiness and retry keeps verified files',
      () async {
    final files = [spec('lfm.gguf'), spec('text.onnx'), spec('sprite.onnx')];
    final model = makeDownload(files: files);
    respond = () => http.StreamedResponse(
        Stream.value(requests.length == 2 ? data.reversed.toList() : data),
        200);
    await model.setEnabled(true);
    expect(model.status, ModelStatus.failed);
    expect(model.modelPath, isNull);
    expect(requests, hasLength(2));
    await model.setEnabled(true);
    expect(model.status, ModelStatus.ready);
    expect(requests.map((r) => r.url.path),
        ['/lfm.gguf', '/text.onnx', '/text.onnx', '/sprite.onnx']);
    await File('${File(model.modelPath!).parent.path}/sprite.onnx').delete();
    final missing = makeDownload(files: files);
    await missing.restore();
    expect(missing.modelPath, isNull);
    expect(requests, hasLength(4));
  });

  test(
      'a resumed Pixy range is relative to that file and progress to the full bundle',
      () async {
    final files = [spec('lfm.gguf'), spec('sprite.onnx')];
    final model = makeDownload(files: files);
    respond = () => http.StreamedResponse(
        Stream.value(requests.length == 1 ? data : data.sublist(0, 3)), 200);
    await model.setEnabled(true);
    expect(model.status, ModelStatus.failed);
    expect(model.progress, .75);
    respond = () => http.StreamedResponse(Stream.value(data.sublist(3)), 206,
        headers: {'content-range': 'bytes 3-5/6'});
    await model.setEnabled(true);
    expect(requests.last.headers['Range'], 'bytes=3-');
    expect(requests.last.url, files.last.url);
    expect(model.progress, 1);
    expect(model.status, ModelStatus.ready);
  });

  test('only opt-in downloads, then a verified model works offline', () async {
    final model = makeDownload();
    await model.restore();
    expect(model.status, ModelStatus.idle);
    expect(model.modelPath, isNull);
    expect(requests, isEmpty);
    await model.setEnabled(true);
    expect(model.status, ModelStatus.ready);
    final file = File(model.modelPath!);
    expect(await file.readAsBytes(), data);
    final reopened = makeDownload();
    final states = <ModelStatus>[];
    reopened.addListener(() => states.add(reopened.status));
    await reopened.restore();
    expect(reopened.modelPath, file.path);
    expect(states, isNot(contains(ModelStatus.verifying)));
    expect(requests, hasLength(1));
  });

  test('removal deletes only this model and a new activation downloads again',
      () async {
    final model = makeDownload();
    await model.setEnabled(true);
    final file = File(model.modelPath!);
    final partial = await File('${file.path}.part').writeAsBytes([1]);
    final other =
        await File('${file.parent.path}/other.gguf').writeAsBytes(data);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('clipartModelVerified'), isTrue);
    final reopened = makeDownload();
    await reopened.restore();
    await reopened.setEnabled(false);
    expect(reopened.status, ModelStatus.idle);
    expect(reopened.modelPath, isNull);
    expect(reopened.progress, 0);
    expect(await file.exists(), isFalse);
    expect(await partial.exists(), isFalse);
    expect(await other.readAsBytes(), data);
    expect(prefs.containsKey('clipartModelEnabled'), isFalse);
    expect(prefs.containsKey('clipartModelVerified'), isFalse);
    final disabled = makeDownload();
    await disabled.restore();
    expect(disabled.status, ModelStatus.idle);
    expect(requests, hasLength(1));
    await disabled.setEnabled(true);
    expect(disabled.modelPath, file.path);
    expect(requests, hasLength(2));
    expect(requests.last.headers['Range'], isNull);
    expect(await file.readAsBytes(), data);
  });

  test('interruption resumes at the last byte, with no duplicate transfer',
      () async {
    final model = makeDownload();
    respond =
        () => http.StreamedResponse(Stream.value(data.sublist(0, 3)), 200);
    await Future.wait([model.setEnabled(true), model.setEnabled(true)]);
    expect(requests, hasLength(1));
    expect(model.progress, .5);
    expect(model.status, ModelStatus.failed);
    expect(model.modelPath, isNull);
    respond = () => http.StreamedResponse(Stream.value(data.sublist(3)), 206,
        headers: {'content-range': 'bytes 3-5/6'});
    await model.setEnabled(true);
    expect(requests.last.headers['Range'], 'bytes=3-');
    expect(model.status, ModelStatus.ready);
    expect(await File(model.modelPath!).readAsBytes(), data);
  });

  test('unchecking a stalled download removes all partial data', () async {
    final model = makeDownload();
    final stream = StreamController<List<int>>();
    final half = Completer<void>();
    model.addListener(() {
      if (!half.isCompleted && model.progress == .5) half.complete();
    });
    respond = () => http.StreamedResponse(stream.stream, 200);
    final pending = model.setEnabled(true);
    stream.add(data.sublist(0, 3));
    await half.future;
    await model.setEnabled(false).timeout(const Duration(seconds: 2));
    expect(model.progress, 0);
    expect(stream.hasListener, isFalse);
    expect(Directory('${root.path}/models').listSync(), isEmpty);
    await stream.close();
    await pending;
    expect(model.status, ModelStatus.idle);
    expect(model.modelPath, isNull);
    respond = () => http.StreamedResponse(Stream.value(data), 200);
    await model.setEnabled(true);
    expect(requests.last.headers['Range'], isNull);
    expect(await File(model.modelPath!).readAsBytes(), data);
  });

  test('removing while verifying prevents late installation', () async {
    final model = makeDownload();
    final verifying = Completer<void>();
    model.addListener(() {
      if (!verifying.isCompleted && model.status == ModelStatus.verifying) {
        verifying.complete();
      }
    });
    final pending = model.setEnabled(true);
    await verifying.future;
    await model.setEnabled(false);
    await pending;
    expect(model.status, ModelStatus.idle);
    expect(model.modelPath, isNull);
    expect(Directory('${root.path}/models').listSync(), isEmpty);
    final reopened = makeDownload();
    await reopened.restore();
    expect(reopened.status, ModelStatus.idle);
    expect(requests, hasLength(1));
  });

  test('a server ignoring Range restarts safely after a network failure',
      () async {
    final model = makeDownload();
    respond =
        () => http.StreamedResponse(Stream.value(data.sublist(0, 3)), 200);
    await model.setEnabled(true);
    expect(model.status, ModelStatus.failed);
    respond = () => http.StreamedResponse(Stream.value(data), 200);
    await model.setEnabled(true);
    expect(requests.last.headers['Range'], 'bytes=3-');
    expect(await File(model.modelPath!).readAsBytes(), data);
  });

  test('HTTP errors and corrupt files cannot unlock the prompt', () async {
    final model = makeDownload();
    for (final status in [503, 206, 200]) {
      respond = () =>
          http.StreamedResponse(Stream.value(data.reversed.toList()), status);
      await model.setEnabled(true);
      expect(model.status, ModelStatus.failed);
      expect(model.modelPath, isNull);
    }
    respond = () => http.StreamedResponse(Stream.value(data), 200);
    await model.setEnabled(true);
    expect(requests.last.headers['Range'], isNull);
    final file = File(model.modelPath!);
    await file.writeAsBytes(data.reversed.toList());
    await file.setLastModified(DateTime(2020));
    final reopened = makeDownload();
    await reopened.restore();
    expect(reopened.status, ModelStatus.failed);
    expect(reopened.modelPath, isNull);
    expect(requests, hasLength(4));
  });

  test('an oversized response stops before writing the extra data', () async {
    final model = makeDownload();
    respond = () => http.StreamedResponse(
        Stream.fromIterable([data.sublist(0, 3), data]), 200);
    await model.setEnabled(true);
    expect(model.status, ModelStatus.failed);
    expect(model.modelPath, isNull);
    expect(model.progress, .5);
    respond = () => http.StreamedResponse(Stream.value(data.sublist(3)), 206,
        headers: {'content-range': 'bytes 3-5/6'});
    await model.setEnabled(true);
    expect(requests.last.headers['Range'], 'bytes=3-');
    expect(model.status, ModelStatus.ready);
  });

  testWidgets('Draw Clipart shows progress and gates the prompt until verified',
      (tester) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final wasDesktop = isDesktop;
    isDesktop = false;
    addTearDown(() => isDesktop = wasDesktop);
    setupLocator();
    addTearDown(() => getIt.reset());
    await getIt<LocalizationService>().init(const Locale('en'));
    await getIt.unregister<ClipartModelDownload>();
    final model = makeDownload();
    getIt.registerSingleton(model);
    final stream = StreamController<List<int>>();
    respond = () => http.StreamedResponse(stream.stream, 200);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AnimationBadgeProvider(),
        child: ScreenUtilInit(
          builder: (_, __) => const MaterialApp(home: DrawBadge()),
        ),
      ),
    );
    await tester.pump();
    final box = find.byType(Checkbox);
    final input = find.byType(TextField);
    final activate = find.text('Activate Paint Model (1.31 GB Download)');
    final remove = find.text('Remove Paint Model');
    expect(activate, findsOneWidget);
    expect(remove, findsNothing);
    expect(input, findsNothing);
    expect(find.byType(BMBadge), findsOneWidget);
    expect(requests, isEmpty);
    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 100 && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(condition(), isTrue, reason: model.status.name);
    }

    await tester.tap(box);
    stream.add(data.sublist(0, 3));
    await waitFor(() => model.progress == .5);
    expect(remove, findsOneWidget);
    expect(activate, findsNothing);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        .5);
    expect(input, findsNothing);
    stream.add(data.sublist(3));
    unawaited(stream.close());
    await waitFor(() => model.status == ModelStatus.ready);
    expect(remove, findsOneWidget);
    final file = File(model.modelPath!);
    expect(input, findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.enterText(input, 'A little boat');
    await tester.tap(remove);
    await tester.pump();
    expect(input, findsNothing);
    await waitFor(() => model.status == ModelStatus.idle);
    expect(activate, findsOneWidget);
    expect(remove, findsNothing);
    expect(file.existsSync(), isFalse);
    expect(requests, hasLength(1));
  });
}
