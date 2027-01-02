import 'package:badgemagic/providers/draw_badge_provider.dart';
import 'package:badgemagic/view/widgets/badge_paint.dart';
import 'package:badgemagic/view/widgets/draw_badge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

List<String> _rows(DrawBadgeProvider editor) => [
      for (final row in editor.getDrawViewGrid())
        row.map((pixel) => pixel ? '#' : '.').join()
    ];

void main() {
  test('three tool calls preview and undo as a single drawing', () {
    final editor = DrawBadgeProvider();
    final initial = _rows(editor);
    var paints = 0;
    editor.addListener(() => paints++);
    expect(
        editor.previewTool('add_lines', [
          [3, 5, 7, 5]
        ]),
        isTrue);
    expect(
        editor.previewTool('add_pixels', [
          [3, 4],
          [7, 4]
        ]),
        isTrue);
    expect(
        editor.previewTool('add_pixels', [
          [5, 4]
        ]),
        isTrue);
    expect(
        editor.previewTool('add_pixels', [
          [5, 4]
        ]),
        isFalse);
    expect(paints, 3);
    expect(editor.hasPendingPreview, isTrue);
    expect(editor.canUndo, isFalse);
    final expected = [...initial];
    expected[4] = '...#.#.#....................................';
    expected[5] = '...#####....................................';
    expect(_rows(editor), expected);
    editor.commitGridUpdate();
    expect(editor.hasPendingPreview, isFalse);
    expect(_rows(editor), expected);
    editor.undo();
    expect(editor.canUndo, isFalse);
    expect(_rows(editor), initial);
    editor.redo();
    expect(_rows(editor), expected);
  });

  test('invalid batches leave the previous preview and history intact', () {
    final editor = DrawBadgeProvider();
    editor.previewTool('add_pixels', [
      [3, 5],
      [6, 5]
    ]);
    editor.previewTool('add_lines', [
      [3, 5, 6, 5]
    ]);
    final before = _rows(editor);
    expect(before[5].substring(3, 7), '####');
    var paints = 0;
    editor.addListener(() => paints++);
    expect(
        () => editor.previewTool('add_lines', [
              [3, 5, 6, 5],
              [0, 0, 44, 0]
            ]),
        throwsFormatException);
    expect(
        () => editor.previewTool('add_bitmap', {
              'rows': ['###', '..?'],
              'position': [0, 0]
            }),
        throwsFormatException);
    expect(
        () => editor.previewTool('erase_pixels', [
              [3, 5],
              [44, 5]
            ]),
        throwsFormatException);
    expect(paints, 0);
    expect(_rows(editor), before);
    expect(editor.canUndo, isFalse);
  });

  test('erasures can be cancelled, reversed, committed and undone', () {
    final editor = DrawBadgeProvider();
    editor.setCell(4, 2, true);
    editor.setCell(4, 3, true);
    final original = _rows(editor);
    const line = [
      [1, 4, 4, 4]
    ];
    expect(editor.previewTool('erase_lines', line), isTrue);
    expect(editor.previewTool('erase_lines', line), isFalse);
    expect(_rows(editor)[4].substring(1, 5), '....');
    editor.cancelPreview();
    expect(_rows(editor), original);
    editor.previewTool('erase_pixels', [
      [2, 4]
    ]);
    editor.previewTool('add_pixels', [
      [2, 4]
    ]);
    expect(editor.hasPendingPreview, isFalse);
    editor.commitGridUpdate();
    expect(editor.canUndo, isFalse);
    editor.previewTool('erase_lines', line);
    editor.previewTool('add_pixels', [
      [1, 4],
      [3, 4]
    ]);
    final edited = _rows(editor);
    expect(edited[4].substring(1, 5), '#.#.');
    editor.commitGridUpdate();
    expect(_rows(editor), edited);
    editor.undo();
    expect(_rows(editor), original);
    editor.redo();
    expect(_rows(editor), edited);
  });

  test('cancellation and repeated pixels preserve the original redo branch',
      () {
    final editor = DrawBadgeProvider();
    editor.setCell(2, 41, true);
    final original = _rows(editor);
    editor.previewTool('add_pixels', [
      [0, 0]
    ]);
    editor.commitGridUpdate();
    editor.undo();
    editor.previewTool('add_pixels', [
      [43, 10]
    ]);
    expect(editor.getDrawViewGrid()[10][43], isTrue);
    editor.cancelPreview();
    expect(_rows(editor), original);
    expect(
        editor.previewTool('add_pixels', [
          [41, 2]
        ]),
        isFalse);
    expect(editor.hasPendingPreview, isFalse);
    editor.commitGridUpdate();
    expect(editor.canUndo, isFalse);
    expect(editor.canRedo, isTrue);
    editor.redo();
    expect(editor.getDrawViewGrid()[0][0], isTrue);
    editor.undo();
    editor.previewTool('add_pixels', [
      [42, 2]
    ]);
    editor.commitGridUpdate();
    expect(editor.canRedo, isFalse);
    expect(editor.getDrawViewGrid()[2][42], isTrue);
  });

  test('replacing the canvas discards pending edits without saving them', () {
    final editor = DrawBadgeProvider();
    final empty = editor.getDrawViewGrid();
    const points = [
      [43, 10]
    ];
    editor.previewTool('add_pixels', points);
    editor.resetDrawViewGrid();
    expect(editor.getDrawViewGrid(), empty);
    editor.previewTool('add_pixels', points);
    editor.updateDrawViewGrid(empty);
    expect(editor.hasPendingPreview, isFalse);
    editor.undo();
    expect(editor.getDrawViewGrid(), empty);
  });

  testWidgets('manual strokes and tools share the painter and cannot overlap',
      (tester) async {
    final editor = DrawBadgeProvider();
    await tester.pumpWidget(MaterialApp(
        home: Center(
      child:
          SizedBox(width: 800, height: 200, child: BMBadge(provider: editor)),
    )));
    List<List<bool>> painted() {
      final paint = tester.widget<CustomPaint>(find.descendant(
          of: find.byType(BMBadge), matching: find.byType(CustomPaint)));
      return (paint.painter! as BadgePaint).grid;
    }

    final topLeft = tester.getTopLeft(find.byType(BMBadge));
    // Centers of 44 columns and 11 rows inside this widget's 720 × 180 badge.
    const pitch = 720 / 44;
    Offset cell(int x, int y) =>
        topLeft + Offset(68.8 + (x + .5) * pitch * .93, 10 + (y + .5) * pitch);
    Future<TestGesture> start(int x, int y) => tester.startGesture(cell(x, y));

    final finger = await start(9, 8);
    await finger.moveTo(cell(31, 2));
    expect(
        editor.previewTool('add_pixels', [
          [0, 0]
        ]),
        isFalse);
    await finger.up();
    await tester.pump();
    final manual = painted();
    expect(manual[8][9] && manual[2][31], isTrue);
    editor.toggleIsDrawing(false);
    final eraser = await start(9, 8);
    await eraser.moveTo(cell(31, 2));
    await eraser.up();
    await tester.pump();
    expect(painted().expand((row) => row), everyElement(isFalse));
    editor.toggleIsDrawing(true);
    editor.undo();
    expect(editor.getDrawViewGrid(), manual);
    editor.undo();
    editor.previewTool('add_lines', [
      [9, 8, 31, 2]
    ]);
    await tester.pump();
    expect(painted(), manual);
    final blocked = await start(17, 5);
    await blocked.moveTo(cell(43, 10));
    await blocked.up();
    expect(editor.getDrawViewGrid(), manual);
    editor.cancelPreview();
    await tester.pump();
    expect(painted().expand((row) => row), everyElement(isFalse));

    editor.setShape(DrawShape.rectangle);
    final shape = await start(29, 4);
    await shape.moveTo(cell(35, 8));
    expect(editor.hasPendingPreview, isFalse);
    expect(
        editor.previewTool('add_pixels', [
          [29, 4]
        ]),
        isFalse);
    await shape.up();
    await tester.pump();
    expect(painted(), [
      for (var y = 0; y < 11; y++)
        [
          for (var x = 0; x < 44; x++) x >= 26 && x <= 32 && y >= 2 && y <= 6,
        ]
    ]);
    editor.undo();
    final cancelled = await start(24, 5);
    await cancelled.moveTo(cell(28, 7));
    await cancelled.cancel();
    expect(editor.hasPendingPreview, isFalse);
    expect(editor.canRedo, isTrue);
    expect(
        editor.getDrawViewGrid().expand((row) => row), everyElement(isFalse));
    for (final (kind, expected) in [
      (DrawShape.square, ['#####', '#####', '#####', '#####', '#####']),
      (DrawShape.circle, ['..#..', '.###.', '#####', '.###.', '..#..']),
      (DrawShape.triangle, ['.....', '.....', '..#..', '.###.', '#####']),
    ]) {
      editor.setShape(kind);
      final stroke = await start(30, 4);
      await stroke.moveTo(cell(32, 6));
      await stroke.up();
      await tester.pump();
      final rows = _rows(editor);
      expect(rows.sublist(2, 7).map((r) => r.substring(28, 33)), expected,
          reason: kind.name);
      expect(
          rows.join().replaceAll('.', ''), expected.join().replaceAll('.', ''));
      editor.undo();
    }
    expect(
        editor.previewTool('add_pixels', [
          [30, 6]
        ]),
        isTrue);
    await tester.pump();
    expect(painted()[6][30], isTrue);
  });
}
