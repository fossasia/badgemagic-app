import 'dart:math';
import 'dart:typed_data';

import 'package:badgemagic/others/clipart_drawing_tools.dart';

const _width = ClipartDrawingTools.width, _height = ClipartDrawingTools.height;

class Sprite {
  Sprite(this.subject, this.x, this.y, this.height) {
    if (subject.trim().isEmpty ||
        subject.length > 64 ||
        x < 0 ||
        x >= _width ||
        y < 0 ||
        y >= _height ||
        height < 1 ||
        height > _height) {
      throw const FormatException('Invalid sprite');
    }
  }

  factory Sprite.fromJson(Map<String, dynamic> item) => Sprite(
      (item['subject'] as String).trim().toLowerCase(),
      item['x'] as int,
      item['y'] as int,
      item['height'] as int);

  final String subject;
  final int x, y, height;
}

/// A tile's pixels are relative to its upper left corner. Repositioning
/// never resamples the sprite.
class Tile {
  Tile(this.left, this.top, this.width, this.height, this._ink);
  final int left, top, width, height;
  final List<ClipartPixel> _ink;
  int get end => left + width;

  Tile at(int column) => Tile(column, top, width, height, _ink);
  Iterable<ClipartPixel> get points =>
      _ink.map((p) => (x: left + p.x, y: top + p.y));

  bool intersects(Tile b) =>
      left < b.end &&
      b.left < end &&
      top < b.top + b.height &&
      b.top < top + height;

  bool covers(List<List<bool>> grid) {
    for (var y = top; y < top + height; y++) {
      for (var x = left; x < end; x++) {
        if (grid[y][x]) return true;
      }
    }
    return false;
  }
}

// Area sampling in integer units. Each source pixel spans 'target' units
// and each destination LED spans 'source' units, so half coverage is exact.
int _overlap(int src, int dst, int source, int target) => max(
    0,
    min((src + 1) * target, (dst + 1) * source) -
        max(src * target, dst * source));

Tile? renderSprite(Uint8List pixels, Sprite item, int height) {
  if (pixels.length != 256) {
    throw const FormatException('Expected a 16x16 sprite');
  }
  int l = 16, r = -1, t = 16, b = -1;
  for (var i = 0; i < pixels.length; i++) {
    if (pixels[i] == 0) continue;
    l = min(l, i % 16);
    r = max(r, i % 16);
    t = min(t, i ~/ 16);
    b = max(b, i ~/ 16);
  }
  if (r < l) return null;
  final w = r - l + 1, h = b - t + 1;
  final scale = min(height / h, _width / w);
  final cols = max(1, (w * scale).round()), rows = max(1, (h * scale).round());
  final stride = cols + 2;
  final covered = List.filled((rows + 2) * stride, false);
  final dark = List.filled(covered.length, false);
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < cols; x++) {
      var alpha = 0, ink = 0;
      for (var sy = y * h ~/ rows; sy * rows < (y + 1) * h; sy++) {
        final dy = _overlap(sy, y, h, rows);
        for (var sx = x * w ~/ cols; sx * cols < (x + 1) * w; sx++) {
          final color = pixels[(sy + t) * 16 + sx + l];
          if (color == 0) continue;
          final area = dy * _overlap(sx, x, w, cols);
          alpha += area;
          if (color == 1) ink += area;
        }
      }
      final i = (y + 1) * stride + x + 1;
      covered[i] = 2 * alpha >= w * h;
      dark[i] = 2 * ink >= w * h;
    }
  }
  final ink = <ClipartPixel>[];
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < cols; x++) {
      final i = (y + 1) * stride + x + 1;
      if (covered[i] &&
          (dark[i] ||
              !covered[i - 1] ||
              !covered[i + 1] ||
              !covered[i - stride] ||
              !covered[i + stride])) {
        ink.add((x: x, y: y));
      }
    }
  }
  if (ink.isEmpty) return null;
  return Tile((item.x - cols ~/ 2).clamp(0, _width - cols),
      (item.y - rows ~/ 2).clamp(0, _height - rows), cols, rows, ink);
}

typedef _Cost = ({int loss, int touching, int movement});

bool _better(_Cost a, _Cost b) {
  if (a.touching != b.touching) return a.touching < b.touching;
  if (a.loss != b.loss) return a.loss < b.loss;
  return a.movement < b.movement;
}

typedef _Row = ({_Cost cost, List<Tile> tiles});

/// Preserve non-intersecting placements. Otherwise keep the least costly
/// prefix for each possible right edge. Existing artwork is never overwritten.
List<Tile> layoutSprites(List<Sprite> plan, Map<String, Uint8List> sources,
    List<List<bool>> canvas) {
  final original = <Tile>[];
  for (final item in plan) {
    final tile = renderSprite(sources[item.subject]!, item, item.height);
    if (tile == null) throw const FormatException('Sprite has no visible LEDs');
    if (tile.covers(canvas) || original.any(tile.intersects)) break;
    original.add(tile);
  }
  if (original.length == plan.length) return original;

  final order = List.generate(plan.length, (i) => i)
    ..sort((a, b) {
      final cmp = plan[a].x.compareTo(plan[b].x);
      return cmp == 0 ? a.compareTo(b) : cmp;
    });
  // Keep the requested heights if they fit. In a crowded row, leave a
  // dark column between neighbours where possible so outlines stay distinct.
  final best = _pack(plan, order, sources, canvas, shrink: false) ??
      _pack(plan, order, sources, canvas, shrink: true);
  if (best == null) throw const FormatException('No space for the scene');
  return [for (var i = 0; i < plan.length; i++) best.tiles[order.indexOf(i)]];
}

_Row? _pack(List<Sprite> plan, List<int> order, Map<String, Uint8List> sources,
    List<List<bool>> canvas,
    {required bool shrink}) {
  var prefixes = <int, _Row>{
    0: (cost: (loss: 0, touching: 0, movement: 0), tiles: [])
  };
  for (final i in order) {
    final item = plan[i];
    final next = <int, _Row>{};
    final minimum = shrink ? 1 : item.height;
    for (var h = item.height; h >= minimum; h--) {
      final tile = renderSprite(sources[item.subject]!, item, h);
      if (tile == null) continue;
      for (var x = 0; x + tile.width <= _width; x++) {
        final candidate = tile.at(x);
        if (candidate.covers(canvas)) continue;
        final dx = x + tile.width ~/ 2 - item.x, dh = item.height - h;
        for (final entry in prefixes.entries) {
          if (entry.key > x) continue;
          final prev = entry.value;
          final cost = (
            loss: prev.cost.loss + dh * dh,
            touching: prev.cost.touching + (x > 0 && x == entry.key ? 1 : 0),
            movement: prev.cost.movement + dx * dx,
          );
          final other = next[candidate.end];
          if (other == null || _better(cost, other.cost)) {
            next[candidate.end] =
                (cost: cost, tiles: [...prev.tiles, candidate]);
          }
        }
      }
    }
    if (next.isEmpty) return null;
    prefixes = next;
  }
  return prefixes.values.reduce((a, b) => _better(b.cost, a.cost) ? b : a);
}
