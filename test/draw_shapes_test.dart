import 'package:badgemagic/others/draw_shapes.dart';
import 'package:badgemagic/providers/draw_badge_provider.dart';
import 'package:badgemagic/view/widgets/draw_badge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Set<GridCell> cells(Iterable<GridCell> shape) => shape.toSet();

void main() {
  test('rectangle fills the box between start and end', () {
    final shape = cells(rectangleCells((row: 1, col: 2), (row: 3, col: 6)));
    expect(shape.length, 3 * 5);
    expect(shape, contains((row: 1, col: 2)));
    expect(shape, contains((row: 3, col: 6)));
    expect(shape, isNot(contains((row: 0, col: 2))));
    expect(shape, isNot(contains((row: 1, col: 1))));
  });

  test('rectangle works when dragging up and to the left', () {
    expect(cells(rectangleCells((row: 3, col: 6), (row: 1, col: 2))),
        cells(rectangleCells((row: 1, col: 2), (row: 3, col: 6))));
  });

  test('square starts at the first touch and uses the longer side', () {
    final shape = cells(squareCells((row: 2, col: 10), (row: 4, col: 5)));
    expect(shape.length, 6 * 6);
    expect(shape, contains((row: 2, col: 10)));
    expect(shape, contains((row: 7, col: 5)));
    expect(shape, isNot(contains((row: 1, col: 10))));
    expect(shape, isNot(contains((row: 2, col: 11))));
  });

  test('circle stays inside the square and keeps its middle row', () {
    final square = cells(squareCells((row: 0, col: 0), (row: 4, col: 4)));
    final circle = cells(circleCells((row: 0, col: 0), (row: 4, col: 4)));
    expect(square.containsAll(circle), isTrue);
    for (var col = 0; col <= 4; col++) {
      expect(circle, contains((row: 2, col: col)));
    }
    expect(circle, isNot(contains((row: 0, col: 0))));
    expect(circle, isNot(contains((row: 4, col: 4))));
  });

  test('a tap without dragging gives one cell', () {
    for (final shape in [rectangleCells, squareCells, circleCells]) {
      expect(
          cells(shape((row: 5, col: 5), (row: 5, col: 5))), {(row: 5, col: 5)});
    }
  });

  testWidgets('dragging a rectangle starts it at the first touch',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(880, 400);
    addTearDown(tester.view.reset);
    late DrawBadgeProvider provider;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(child: BMBadge(providerInit: (p) => provider = p)),
      ),
    ));

    final badge = tester.getRect(find.byType(BMBadge));
    final from = badge.topLeft + Offset(badge.width * 0.3, badge.height * 0.3);
    final to = badge.topLeft + Offset(badge.width * 0.6, badge.height * 0.7);

    Set<GridCell> drawn() {
      final grid = provider.getDrawViewGrid();
      return {
        for (var r = 0; r < grid.length; r++)
          for (var c = 0; c < grid[r].length; c++)
            if (grid[r][c]) (row: r, col: c),
      };
    }

    await tester.tapAt(from);
    await tester.pump();
    final first = drawn().single;
    provider.resetDrawViewGrid();

    provider.setShape(DrawShape.rectangle);
    final gesture = await tester.startGesture(from);
    await gesture.moveTo(from + const Offset(5, 0));
    await gesture.moveTo(to);
    await gesture.up();
    await tester.pump();

    final rect = drawn();
    final top = rect.map((c) => c.row).reduce((a, b) => a < b ? a : b);
    final left = rect.map((c) => c.col).reduce((a, b) => a < b ? a : b);
    expect((row: top, col: left), first);
    expect(rect.length, greaterThan(4));
  });
}
