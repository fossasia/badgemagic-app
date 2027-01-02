/// One LED position. The origin is at the top left of the badge.
///
/// x increases to the right (0–43), y increases downwards (0–10).
/// The editor stores that position at `grid[y][x]`.
typedef ClipartPixel = ({int x, int y});

/// Validates each call before returning the LEDs that must change state.
/// Overlapping strokes visit each LED once, in drawing order.
class ClipartDrawingTools {
  static const width = 44;
  static const height = 11;

  ClipartDrawingTools(this._grid) {
    if (_grid.length != height || _grid.any((row) => row.length != width)) {
      throw ArgumentError('Expected a 44 × 11 canvas');
    }
  }

  final List<List<bool>> _grid;

  /// Both endpoints of a line are included. Redrawing a lit pixel or
  /// erasing an unlit one is a no-op, even across calls in one reply.
  Set<ClipartPixel> resolve(String tool, Object? args) {
    if (args is! List || args.isEmpty) {
      throw const FormatException('Expected a non-empty list of coordinates');
    }
    final pixels = switch (tool) {
      'add_pixels' || 'erase_pixels' => _pixels(args),
      'add_lines' || 'erase_lines' => _lines(args),
      _ => throw const FormatException('Unknown drawing tool'),
    };
    final target = tool.startsWith('add_');
    pixels.removeWhere((pixel) => _grid[pixel.y][pixel.x] == target);
    return pixels;
  }

  static Set<ClipartPixel> _pixels(List<Object?> points) {
    final pixels = <ClipartPixel>{};
    for (final point in points) {
      if (point case [int x, int y]) {
        final pixel = (x: x, y: y);
        _checkBounds(pixel);
        pixels.add(pixel);
      } else {
        throw const FormatException('Expected integers [x, y]');
      }
    }
    return pixels;
  }

  static Set<ClipartPixel> _lines(List<Object?> segments) {
    final pixels = <ClipartPixel>{};
    for (final segment in segments) {
      if (segment case [int x1, int y1, int x2, int y2]) {
        pixels.addAll(line((x: x1, y: y1), (x: x2, y: y2)));
      } else {
        throw const FormatException('Expected integers [x1, y1, x2, y2]');
      }
    }
    return pixels;
  }

  static void _checkBounds(ClipartPixel p) {
    if (p.x < 0 || p.x >= width || p.y < 0 || p.y >= height) {
      throw const FormatException('Expected x = 0..43 and y = 0..10');
    }
  }

  /// Traces a straight line including both endpoints. A zero-length line
  /// visits one pixel. Finger strokes use the same Bresenham algorithm.
  static Iterable<ClipartPixel> line(
      ClipartPixel start, ClipartPixel end) sync* {
    _checkBounds(start);
    _checkBounds(end);
    var x = start.x, y = start.y;
    final dx = (end.x - x).abs(), dy = (end.y - y).abs();
    final sx = x < end.x ? 1 : -1, sy = y < end.y ? 1 : -1;
    var error = dx - dy;
    while (true) {
      yield (x: x, y: y);
      if (x == end.x && y == end.y) break;
      // Use the same error for both decisions so a step can be diagonal.
      final twice = 2 * error;
      if (twice > -dy) {
        error -= dy;
        x += sx;
      }
      if (twice < dx) {
        error += dx;
        y += sy;
      }
    }
  }
}
