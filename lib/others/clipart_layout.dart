import 'dart:math';

/// Describes the occupied area and free columns for the drawing prompt.
class ClipartLayout {
  ClipartLayout(this.grid);

  final List<List<bool>> grid;
  int get _width => grid.first.length;
  int get _height => grid.length;

  late final _occupied = [
    for (var y = 0; y < _height; y++)
      for (var x = 0; x < _width; x++)
        if (grid[y][x]) Point(x, y)
  ];

  late final _bounds = _occupied.isEmpty
      ? null
      : _occupied
          .map((p) => Rectangle(p.x, p.y, 1, 1))
          .reduce((a, b) => a.boundingBox(b));

  // Report the actual free columns, including gaps of just one pixel.
  late final _spaces = _freeColumns().toList()
    ..sort((a, b) {
      final order = b.width.compareTo(a.width);
      return order != 0 ? order : a.left.compareTo(b.left);
    });

  Iterable<Rectangle<int>> _freeColumns() sync* {
    final used = _occupied.map((p) => p.x).toSet();
    var start = 0;
    for (var x = 0; x <= _width; x++) {
      if (x != _width && !used.contains(x)) continue;
      if (x > start) yield Rectangle(start, 0, x - start, _height);
      start = x + 1;
    }
  }

  String get description {
    final b = _bounds;
    if (b == null) return 'Empty badge.';
    final free = _spaces.map((s) => '${s.left}..${s.right - 1}').join(', ');
    return 'Artwork x=${b.left}..${b.right - 1}, y=${b.top}..${b.bottom - 1}. '
        'Free columns: ${free.isEmpty ? "none" : free}.';
  }
}
