import 'dart:async';

import 'package:badgemagic/others/clipart_prompt.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/clipart_model_download.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/view/draw_badge_screen.dart';
import 'package:badgemagic/view/widgets/badge_paint.dart';
import 'package:badgemagic/view/widgets/draw_badge.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _LocalModel extends ClipartModelDownload {
  @override
  ModelStatus status = ModelStatus.ready;

  @override
  String? get modelPath =>
      status == ModelStatus.ready ? '/private/fixture.gguf' : null;

  @override
  Future<void> setEnabled(bool enabled) async {
    status = enabled ? ModelStatus.ready : ModelStatus.idle;
    notifyListeners();
  }
}

class _Inference implements ClipartInference {
  _Inference(this.replies);

  final List<FutureOr<ClipartReply>> replies;
  final requests = <ClipartPrompt>[];
  bool disposed = false;

  @override
  Future<ClipartReply> generate(String modelPath, ClipartPrompt request) async {
    expect(modelPath, '/private/fixture.gguf');
    expect(disposed, isFalse);
    requests.add(request);
    return replies[requests.length - 1];
  }

  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  final input = find.byType(TextField);
  final send = find.widgetWithIcon(IconButton, Icons.send_rounded);
  const complete = Duration(seconds: 4);
  const finish = ClipartReply('Drawing complete.');
  const stroke = ClipartReply('', calls: [
    (
      name: 'add_lines',
      arguments: {
        'args': [
          [21, 0, 21, 10],
          [14, 9, 28, 9]
        ]
      }
    )
  ]);
  const sides = ClipartReply('', calls: [
    (
      name: 'add_pixels',
      arguments: {
        'args': [
          [7, 1],
          [37, 1]
        ]
      }
    )
  ]);
  const stripes = ClipartReply('', calls: [
    (
      name: 'add_lines',
      arguments: {
        'args': [
          [0, 0, 43, 0],
          [0, 1, 43, 1]
        ]
      }
    )
  ]);

  List<String> captureLogs() {
    final previous = debugPrint;
    final lines = <String>[];
    debugPrint = (message, {wrapWidth}) {
      if (message != null && message.startsWith('[PaintModel]')) {
        lines.add(message);
      } else {
        previous(message, wrapWidth: wrapWidth);
      }
    };
    addTearDown(() => debugPrint = previous);
    return lines;
  }

  Future<void> open(WidgetTester tester,
      {List<List<int>>? grid, List<_Inference> sessions = const []}) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final desktop = isDesktop;
    isDesktop = false;
    addTearDown(() => isDesktop = desktop);
    setupLocator();
    addTearDown(() => getIt.reset());
    await getIt<LocalizationService>().init(const Locale('en'));
    await getIt.unregister<ClipartModelDownload>();
    getIt.registerSingleton<ClipartModelDownload>(_LocalModel());
    await getIt.unregister<ClipartInference>();
    var session = 0;
    getIt.registerFactory<ClipartInference>(() => sessions[session++]);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AnimationBadgeProvider(),
        child: ScreenUtilInit(
          builder: (_, __) => MaterialApp(home: DrawBadge(badgeGrid: grid)),
        ),
      ),
    );
    await tester.pump();
  }

  List<List<bool>> painted(WidgetTester tester) {
    final canvas = find.descendant(
        of: find.byType(BMBadge), matching: find.byType(CustomPaint));
    return (tester.widget<CustomPaint>(canvas).painter! as BadgePaint).grid;
  }

  int count(WidgetTester tester) =>
      painted(tester).expand((row) => row).where((on) => on).length;

  Future<void> submit(WidgetTester tester, String text,
      {bool keyboard = false}) async {
    await tester.enterText(input, text);
    await tester.pump();
    if (keyboard) {
      await tester.testTextInput.receiveAction(TextInputAction.send);
    } else {
      await tester.tap(send);
    }
    await tester.pump();
  }

  testWidgets('a complete scene is one response, one preview and one undo',
      (tester) async {
    final original = List.generate(11, (_) => List.filled(44, 0));
    original[1][2] = 1;
    final engine = _Inference([
      ClipartReply.scene({(x: 2, y: 1), (x: 15, y: 4), (x: 41, y: 9)}),
      finish,
    ]);
    await open(tester, sessions: [engine], grid: original);
    await submit(tester, 'Two apples');
    await tester.pump();
    expect(engine.requests.single.pixelTools, isFalse);
    expect(engine.requests.single.text, 'Two apples');
    expect(engine.requests.single.grid[1][2], isTrue);
    expect(count(tester), 3);
    await tester.tap(find.text('Keep'));
    await tester.pump();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(count(tester), 1);
    expect(painted(tester)[1][2], isTrue);
    await tester.tap(find.byTooltip('Drawing mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(
        CheckedPopupMenuItem<bool>, 'Edit pixels and lines'));
    await tester.pumpAndSettle();
    await submit(tester, 'Draw one pixel');
    expect(engine.requests.last.pixelTools, isTrue);
  });

  testWidgets(
      'Send paints in batches, Keep groups a prompt and Undo preserves previous work',
      (tester) async {
    final engine = _Inference([stroke, finish, sides, finish, sides, finish]);
    await open(tester, sessions: [engine]);
    await tester.enterText(input, '   ');
    await tester.pump();
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    await submit(tester, 'Draw a sailboat in the center.');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(find.text('Keep'), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    final partial = count(tester);
    expect(partial, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(count(tester), greaterThan(partial));
    await tester.pump(complete);
    expect(find.text('Keep'), findsOneWidget);
    final boat = painted(tester);
    expect(boat[0][21], isTrue);
    await tester.tap(find.text('Keep'));
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await submit(tester, 'sun left, birds right', keyboard: true);
    await tester.pump(complete);
    final scene = painted(tester);
    expect(scene[0][21] && scene[1][7] && scene[1][37], isTrue);
    await tester.tap(find.text('Keep'));
    await tester.pump();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(painted(tester), boat);
    await tester.tap(find.text('Redo'));
    await tester.pump();
    expect(painted(tester), scene);
    await submit(tester, 'sun left');
    expect(find.text('No change. Check the placement or try a smaller design.'),
        findsOneWidget);
    expect(engine.requests, hasLength(6));
    expect(engine.requests.last.recent.map((turn) => turn.user), [
      contains('Draw a sailboat in the center.'),
      contains('sun left, birds right')
    ]);
    expect(engine.requests[4].turn.batches, isEmpty);
    expect(engine.requests.last.turn.batches.single.calls.single.result,
        contains('Added 0 pixels'));
    expect(engine.requests.first.user, contains('Lit pixels: none'));
    expect(engine.requests.last.user, contains('y=0 x=21'));
    expect(painted(tester), scene);
    expect(find.text('Keep'), findsNothing);
  });

  testWidgets(
      'Stop, Cancel, Back and disabling the model roll back only the preview',
      (tester) async {
    final grid = List.generate(11, (_) => List.filled(44, 0));
    grid[10][43] = 1;
    final engine = _Inference([
      ClipartReply('', calls: [...stripes.calls, ...sides.calls]),
      stripes,
      finish,
      stroke,
      stripes
    ]);
    await open(tester, grid: grid, sessions: [engine]);
    final original = painted(tester);
    const command = 'sun left, sailboat center, birds right';
    await submit(tester, command);
    await tester.pump(const Duration(milliseconds: 900));
    expect(count(tester), greaterThan(20));
    await tester.tap(find.text('Stop'));
    await tester.pump(complete);
    expect(engine.requests, hasLength(1));
    expect(painted(tester), original);
    expect(tester.widget<TextField>(input).controller!.text, command);
    await tester.tap(send);
    await tester.pump(complete);
    await tester.dragFrom(
        tester.getCenter(find.byType(BMBadge)), const Offset(100, 0));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(painted(tester), original);
    await submit(tester, 'heart');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.binding.handlePopRoute();
    await tester.pump(complete);
    expect(painted(tester), original);
    await submit(tester, 'add a house on the right');
    await tester.pump(const Duration(milliseconds: 180));
    await tester.tap(find.byType(Checkbox));
    await tester.pump(complete);
    expect(painted(tester), original);
    expect(input, findsNothing);
    expect(send, findsNothing);
    expect(find.text('Draw Clipart'), findsOneWidget);
    expect(engine.disposed, isTrue);
    expect(find.text('Stop'), findsNothing);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(input, findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text,
        'add a house on the right');
    expect(painted(tester), original);
  });

  testWidgets('Stop rejects a late answer and retry preserves existing artwork',
      (tester) async {
    final pending = Completer<ClipartReply>();
    final first = _Inference([pending.future]);
    final second = _Inference([
      const ClipartReply('', calls: [
        (
          name: 'add_pixels',
          arguments: {
            'args': [
              [42, 10]
            ]
          }
        )
      ]),
      finish
    ]);
    final grid = List.generate(11, (_) => List.filled(44, 0));
    grid[10][43] = 1;
    await open(tester, grid: grid, sessions: [first, second]);
    await submit(tester, 'draw love');
    expect(find.text('Thinking on device…'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(first.disposed, isTrue);
    await submit(tester, 'add a pixel next to the last pixel');
    pending.complete(stroke);
    await tester.pump(complete);
    expect(count(tester), 2);
    expect(painted(tester)[10].sublist(42), [true, true]);
    await tester.tap(find.text('Keep'));
    await tester.pump();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(painted(tester)[10][43], isTrue);
    expect(count(tester), 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(second.disposed, isTrue);
  });

  testWidgets(
      'calls in one reply paint sequentially and Keep creates one undo step',
      (tester) async {
    const reply = ClipartReply('', calls: [
      (
        name: 'add_pixels',
        arguments: {
          'args': [
            [3, 5],
            [11, 5]
          ]
        }
      ),
      (
        name: 'add_lines',
        arguments: {
          'args': [
            [3, 5, 11, 5]
          ]
        }
      )
    ]);
    final last = Completer<ClipartReply>();
    final engine = _Inference([reply, last.future, finish]);
    await open(tester, sessions: [engine]);
    const text = 'Add two dots and connect them';
    await submit(tester, text);
    await tester.pump(const Duration(milliseconds: 60));
    expect(count(tester), 1);
    expect(engine.requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 60));
    expect(painted(tester)[5].sublist(3, 12),
        [true, false, false, false, false, false, false, false, true]);
    expect(engine.requests, hasLength(1));
    expect(find.textContaining('/6'), findsNothing);
    await tester.pump(complete);
    expect(engine.requests, hasLength(2));
    final calls = engine.requests.last.turn.batches.single.calls;
    expect(calls.map((entry) => entry.call.name), ['add_pixels', 'add_lines']);
    expect(calls.first.result, 'Added 2 pixels.');
    expect(calls.last.result, contains('y=5 x=3..11'));
    expect(count(tester), 9);
    expect(find.text('Keep'), findsNothing);
    last.complete(finish);
    await tester.pump();
    await tester.tap(find.text('Keep'));
    await tester.pump();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(count(tester), 0);
    await submit(tester, 'light a dot');
    expect(engine.requests.last.recent, isEmpty);
    expect(engine.requests.last.user, contains('Lit pixels: none'));
  });

  testWidgets(
      'Stop during a correction rolls back the whole turn and ignores late replies',
      (tester) async {
    final pending = Completer<ClipartReply>();
    final engine = _Inference([stroke, stroke, pending.future]);
    final retry = _Inference([
      const ClipartReply('', calls: [
        (
          name: 'add_pixels',
          arguments: {
            'args': [
              [36, 1]
            ]
          }
        )
      ]),
      finish
    ]);
    await open(tester, sessions: [engine, retry]);
    await submit(tester, 'make a scene');
    await tester.pump(complete);
    expect(engine.requests, hasLength(3));
    expect(engine.requests.last.turn.batches.last.calls.last.result,
        contains('Added 0 pixels'));
    expect(count(tester), greaterThan(0));
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(engine.disposed, isTrue);
    expect(count(tester), 0);
    await submit(tester, 'add the sun');
    pending.complete(stroke);
    await tester.pump(complete);
    expect(retry.requests.first.recent, isEmpty);
    expect(retry.requests, hasLength(2));
    expect(retry.requests.first.turn.batches, isEmpty);
    expect(painted(tester)[1][36], isTrue);
    expect(find.text('Keep'), findsOneWidget);
  });

  testWidgets(
      'a rejected tool leaves the preview intact and Cancel restores the original',
      (tester) async {
    final engine = _Inference([
      stroke,
      const ClipartReply('', calls: [
        (
          name: 'draw_outline',
          arguments: {
            'args': [
              [43, 10]
            ]
          }
        )
      ]),
      finish,
    ]);
    final grid = List.generate(11, (_) => List.filled(44, 0));
    grid[10][43] = 1;
    await open(tester, grid: grid, sessions: [engine]);
    await submit(tester, 'change the drawing');
    await tester.pump(complete);
    await tester.pumpAndSettle();
    expect(painted(tester)[10][43], isTrue);
    expect(count(tester), 26);
    expect(engine.requests.last.turn.batches.last.calls.single.result,
        contains('Unknown drawing tool'));
    expect(find.text('Drawing commands'), findsNothing);
    expect(find.text('Keep'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(count(tester), 1);
    expect(painted(tester)[10][43], isTrue);
  });

  testWidgets('erasing a kept LED is previewed, cancellable and undoable',
      (tester) async {
    const erase = ClipartReply('', calls: [
      (
        name: 'erase_pixels',
        arguments: {
          'args': [
            [43, 10]
          ]
        }
      ),
    ]);
    final engine = _Inference([erase, finish, erase, finish]);
    final grid = List.generate(11, (_) => List.filled(44, 0));
    grid[10][43] = 1;
    await open(tester, grid: grid, sessions: [engine]);
    await submit(tester, 'erase the dot');
    await tester.pump(complete);
    expect(count(tester), 0);
    expect(engine.requests.last.turn.batches.single.calls.single.result,
        contains('Lit pixels: none'));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(painted(tester)[10][43], isTrue);
    await submit(tester, 'erase the dot');
    await tester.pump(complete);
    await tester.tap(find.text('Keep'));
    await tester.pump();
    expect(count(tester), 0);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(painted(tester)[10][43], isTrue);
  });

  testWidgets(
      'a failed call between valid siblings can be corrected and undone',
      (tester) async {
    final logs = captureLogs();
    final engine = _Inference([
      ClipartReply('', calls: [
        ...stroke.calls,
        (
          name: 'add_pixels',
          arguments: {
            'args': [
              [3, 3],
              [44, 1]
            ]
          }
        ),
        ...sides.calls,
      ]),
      const ClipartReply('', calls: [
        (
          name: 'add_pixels',
          arguments: {
            'args': [
              [43, 1]
            ]
          }
        )
      ]),
      finish,
    ]);
    await open(tester, sessions: [engine]);
    await submit(tester, 'make a scene');
    await tester.pump(complete);
    await tester.pumpAndSettle();
    expect(count(tester), 28);
    expect(painted(tester)[3][3], isFalse);
    expect(painted(tester)[1][43], isTrue);
    expect(find.text('Drawing commands'), findsNothing);
    expect(logs.join(), contains('phase=resolve FormatException'));
    expect(logs.join(), contains('ClipartDrawingTools'));
    expect(logs.join(), isNot(contains('make a scene')));
    await tester.tap(find.text('Keep'));
    await tester.pump();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(count(tester), 0);
  });

  testWidgets(
      'a truncated follow-up preserves completed calls for Keep and history',
      (tester) async {
    final pending = Completer<ClipartReply>();
    final first = _Inference([sides, pending.future]);
    final next = _Inference([finish]);
    await open(tester, sessions: [first, next]);
    await submit(tester, 'draw two points');
    await tester.pump(complete);
    pending.completeError(const FormatException('Incomplete drawing response'));
    await tester.pumpAndSettle();
    expect(count(tester), 2);
    expect(find.text('Partial preview'), findsOneWidget);
    expect(find.text('Drawing commands'), findsNothing);
    await tester.tap(find.text('Keep'));
    await tester.pump();
    await submit(tester, 'connect them');
    final kept = next.requests.single.recent.single;
    expect(kept.finish, isNull);
    expect(kept.batches.single.calls.single.result, contains('y=1 x=7,37'));
    await tester.pumpAndSettle();
    await tester.pump(complete); // The unchanged follow-up shows a snackbar.
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(count(tester), 0);
  });

  testWidgets(
      'the two-minute timeout preserves valid strokes and ignores late replies',
      (tester) async {
    final logs = captureLogs();
    final first = Completer<ClipartReply>();
    final second = Completer<ClipartReply>();
    final engine = _Inference([first.future, second.future]);
    await open(tester, sessions: [engine]);
    await submit(tester, 'make a scene');
    await tester.pump(const Duration(seconds: 100));
    first.complete(stroke);
    await tester.pump();
    await tester.pump(complete);
    expect(count(tester), greaterThan(0));
    expect(engine.requests, hasLength(2));
    await tester.pump(const Duration(seconds: 16));
    second.complete(sides);
    await tester.pump();
    expect(count(tester), 25);
    expect(engine.disposed, isTrue);
    expect(find.text('Partial preview'), findsOneWidget);
    expect(find.text('Keep'), findsOneWidget);
    expect(logs.join(), contains('phase=inference TimeoutException'));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(count(tester), 0);
  });

  testWidgets('an incomplete first reply allows retry without a dialog',
      (tester) async {
    final pending = Completer<ClipartReply>();
    await open(tester, sessions: [
      _Inference([pending.future]),
      _Inference([sides, finish]),
    ]);
    expect(find.byTooltip('Drawing commands'), findsNothing);
    await submit(tester, 'draw two points');
    pending.completeError(const FormatException('Incomplete drawing response'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('No change.'), findsOneWidget);
    expect(count(tester), 0);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(count(tester), 2);
    expect(find.text('Keep'), findsOneWidget);
  });

  testWidgets('a failed or stalled model leaves the manual editor usable',
      (tester) async {
    final logs = captureLogs();
    final error = Completer<ClipartReply>();
    final stalled = Completer<ClipartReply>();
    final first = _Inference([error.future]);
    final second = _Inference([stalled.future]);
    await open(tester, sessions: [first, second]);
    await submit(tester, 'connect my dots');
    error.completeError(StateError('Cannot load'));
    await tester.pumpAndSettle();
    expect(first.disposed, isTrue);
    expect(find.textContaining('Couldn’t run'), findsOneWidget);
    expect(logs.join(), contains('phase=inference StateError'));
    expect(logs.join(), contains('Cannot load'));
    await submit(tester, 'draw a sun');
    await tester.pump(const Duration(minutes: 2));
    await tester.pump();
    expect(second.disposed, isTrue);
    stalled.complete(stroke);
    await tester.pump(complete);
    expect(count(tester), 0);
    expect(find.text('Save'), findsOneWidget);
    await tester.tap(find.byType(BMBadge));
    await tester.pump();
    expect(count(tester), greaterThan(0));
  });

  testWidgets(
      'invalid commands paint nothing and closing the editor cancels a running prompt',
      (tester) async {
    final engine = _Inference([
      const ClipartReply('', calls: [
        (name: 'stamp', arguments: {'args': []})
      ]),
      finish,
      stroke
    ]);
    await open(tester, sessions: [engine]);
    await submit(tester, 'sun left, unknown right');
    await tester.pumpAndSettle();
    expect(find.text('Drawing commands'), findsNothing);
    expect(find.text('Keep'), findsNothing);
    expect(engine.requests, hasLength(2));
    expect(count(tester), 0);
    await submit(tester, 'heart and sun left');
    await tester.pump(const Duration(milliseconds: 120));
    expect(count(tester), greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(complete);
    expect(tester.takeException(), isNull);
  });
}
