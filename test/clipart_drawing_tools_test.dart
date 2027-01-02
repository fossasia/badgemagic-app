import 'dart:math';

import 'package:badgemagic/others/clipart_drawing_tools.dart';
import 'package:flutter_test/flutter_test.dart';

List<List<bool>> canvas([List<(int, int)> points = const []]) {
  final grid = List.generate(11, (_) => List.filled(44, false));
  for (final (x, y) in points) {
    grid[y][x] = true;
  }
  return grid;
}

void main() {
  test('pixels use x,y coordinates, deduplicate and leave the input untouched',
      () {
    final grid = canvas([(0, 10)]);
    final tools = ClipartDrawingTools(grid);
    expect(
        tools.resolve('add_pixels', [
          [43, 0],
          [0, 10],
          [43, 0],
          [41, 9]
        ]),
        {(x: 43, y: 0), (x: 41, y: 9)});
    expect(grid, canvas([(0, 10)]));
  });

  test('every directed line matches independent integer interpolation', () {
    // At exact half-steps the manual tool rounds toward the starting pixel.
    for (var a = 0; a < 484; a++) {
      final start = (x: a % 44, y: a ~/ 44);
      for (var b = 0; b < 484; b++) {
        final end = (x: b % 44, y: b ~/ 44);
        final length = max((end.x - start.x).abs(), (end.y - start.y).abs());
        final pixels = ClipartDrawingTools.line(start, end).iterator;
        for (var i = 0; i <= length; i++) {
          int at(int u, int v) {
            if (length == 0) return u;
            final distance = i * (v - u).abs();
            final steps = (2 * distance + length - 1) ~/ (2 * length);
            return u + (v - u).sign * steps;
          }

          final expected = (x: at(start.x, end.x), y: at(start.y, end.y));
          if (!pixels.moveNext() || pixels.current != expected) {
            fail('Line $start to $end should visit $expected at step $i');
          }
        }
        if (pixels.moveNext()) fail('Extra pixel on $start to $end');
      }
    }
  });

  test('line batches include both ends, intersections and single dots', () {
    final tools = ClipartDrawingTools(canvas([(42, 9), (3, 5)]));
    final lines = [
      [41, 9, 43, 9],
      [42, 10, 42, 8],
      [0, 0, 0, 0]
    ];
    expect(
        tools.resolve('add_lines', lines),
        unorderedEquals([
          (x: 41, y: 9),
          (x: 43, y: 9),
          (x: 42, y: 10),
          (x: 42, y: 8),
          (x: 0, y: 0),
        ]));
  });

  test('addition leaves a fully lit canvas untouched', () {
    final grid = List.generate(11, (_) => List.filled(44, true));
    final tools = ClipartDrawingTools(grid);
    expect(
        tools.resolve('add_pixels', [
          [0, 0],
          [43, 10]
        ]),
        isEmpty);
    expect(
        tools.resolve('add_lines', [
          [0, 0, 43, 10]
        ]),
        isEmpty);
    expect(grid.expand((row) => row), everyElement(isTrue));
  });

  test('rejects invalid canvases, coordinates, empty batches and tool names',
      () {
    expect(() => ClipartDrawingTools([]), throwsArgumentError);
    expect(
        () => ClipartDrawingTools(canvas()..first = []), throwsArgumentError);
    final tools = ClipartDrawingTools(canvas());
    for (final item in <Object?>[
      null,
      '1,2',
      [1],
      [1, 2, 3],
      [1.0, 2],
      [1, '2'],
      [true, 2],
      [-1, 0],
      [0, -1],
      [44, 0],
      [0, 11]
    ]) {
      expect(
          () => tools.resolve('add_pixels', [
                [1, 2],
                item
              ]),
          throwsFormatException);
    }
    for (final batch in <Object?>[
      null,
      [],
      [
        for (var y = 0; y < 11; y++) [0, y, 43, y],
        [0, 0]
      ],
      [
        [1, 2]
      ],
      [
        [1, 2, 3, 4, 5]
      ],
      [
        [0, 0, 999999999, 10]
      ],
      [
        [-1, 0, 43, 10]
      ]
    ]) {
      expect(() => tools.resolve('add_lines', batch), throwsFormatException);
    }
    expect(() => tools.resolve('save', []), throwsFormatException);
  });

  test('erasing filters unlit LEDs, duplicates and intersections', () {
    final grid = canvas([(1, 1), (2, 1), (3, 2)]);
    final tools = ClipartDrawingTools(grid);
    expect(
        tools.resolve('erase_pixels', [
          [0, 0],
          [1, 1],
          [1, 1]
        ]),
        {(x: 1, y: 1)});
    expect(
        tools.resolve('erase_lines', [
          [0, 1, 3, 1],
          [2, 0, 2, 3]
        ]),
        {(x: 1, y: 1), (x: 2, y: 1)});
    expect(
        tools.resolve('erase_lines', [
          [0, 0, 0, 10]
        ]),
        isEmpty);
    expect(grid, canvas([(1, 1), (2, 1), (3, 2)]));
  });

  test('removed tools reject even formerly valid requests', () {
    final grid = canvas([(43, 9)]);
    final tools = ClipartDrawingTools(grid);
    final removed = <String, Object?>{
      'draw_outline': {'shape': 'rectangle'},
      'plan_drawing': {'parts': []},
      'place_row': ['@logo', '@logo'],
      'connect_two_dots': null,
      'fill_horizontal_gaps': null,
      'light_right_of_leftmost': null,
      'erase_rightmost': null,
      'finish': null,
      'draw': {
        'position': 'center',
        'parts': [
          ['panel', 'box', 'center', 44, 11]
        ]
      },
      'place_saved': {'icon': '@logo', 'position': 'left'},
      'add_bitmap': {
        'rows': ['#.', '.#'],
        'position': [42, 9]
      },
    };
    for (final entry in removed.entries) {
      expect(
          () => tools.resolve(entry.key, entry.value), throwsFormatException);
    }
    expect(grid, canvas([(43, 9)]));
  });

  test('longer batches work and crossing strokes light each LED once', () {
    final tools = ClipartDrawingTools(canvas());
    final points = List.generate(44, (x) => [x, 0]);
    final lines = [
      [0, 1, 2, 1],
      [1, 0, 1, 2],
      [2, 1, 0, 1],
      [1, 1, 1, 1],
    ];
    expect(tools.resolve('add_pixels', points), hasLength(44));
    expect(tools.resolve('add_lines', lines).toList(),
        [(x: 0, y: 1), (x: 1, y: 1), (x: 2, y: 1), (x: 1, y: 0), (x: 1, y: 2)]);
    expect(tools.resolve('add_lines', List.generate(11, (y) => [0, y, 43, y])),
        hasLength(44 * 11));
  });
}
