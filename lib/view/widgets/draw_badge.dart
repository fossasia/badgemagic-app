import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:badgemagic/others/draw_shapes.dart';
import 'package:badgemagic/providers/draw_badge_provider.dart';
import 'package:badgemagic/view/widgets/badge_paint.dart';
import 'package:badgemagic/utils/badge_utils.dart';

class BMBadge extends StatefulWidget {
  final void Function(DrawBadgeProvider provider)? providerInit;
  final List<List<bool>>? badgeGrid;

  const BMBadge({super.key, this.providerInit, this.badgeGrid});

  @override
  State<BMBadge> createState() => _BMBadgeState();
}

class _BMBadgeState extends State<BMBadge> {
  final drawProvider = DrawBadgeProvider();
  final badgeUtils = BadgeUtils();
  Offset? dragStart;

  static const int gridWidth = 44;
  static const int gridHeight = 11;

  @override
  void initState() {
    super.initState();
    if (widget.providerInit != null) widget.providerInit!(drawProvider);
    if (widget.badgeGrid != null) {
      drawProvider.updateDrawViewGrid(widget.badgeGrid!);
    }
  }

  Size _getBadgeRenderSize() {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return Size.zero;
    return renderBox.size;
  }

  Offset _getLocalPosition(Offset globalPosition) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return Offset.zero;
    return renderBox.globalToLocal(globalPosition);
  }

  ({int x, int y}) _localToGrid(Offset localPosition) {
    final size = _getBadgeRenderSize();
    if (size == Size.zero) return (x: 0, y: 0);

    MapEntry<double, double> badgeOffsetBackground =
        badgeUtils.getBadgeOffsetBackground(size);
    double offsetHeightBadgeBackground = badgeOffsetBackground.key;
    double offsetWidthBadgeBackground = badgeOffsetBackground.value;

    MapEntry<double, double> badgeSize = badgeUtils.getBadgeSize(
        offsetHeightBadgeBackground, offsetWidthBadgeBackground, size);
    double badgeHeight = badgeSize.key;
    double badgeWidth = badgeSize.value;

    var cellSize = badgeWidth / gridWidth;

    MapEntry<double, double> cellStartCoordinate =
        badgeUtils.getCellStartCoordinate(offsetWidthBadgeBackground,
            offsetHeightBadgeBackground, badgeWidth, badgeHeight);
    double cellStartX = cellStartCoordinate.key;
    double cellStartY = cellStartCoordinate.value;

    double relativeX = localPosition.dx - cellStartX;
    double relativeY = localPosition.dy - cellStartY;

    int col = (relativeX / (cellSize * 0.93)).floor().clamp(0, gridWidth - 1);
    int row = (relativeY / cellSize).floor().clamp(0, gridHeight - 1);

    return (x: row, y: col);
  }

  void _handlePanStart(DragStartDetails details) {
    dragStart = _getLocalPosition(details.globalPosition);
    drawProvider.pushToUndoStack();

    if (drawProvider.selectedShape == DrawShape.freehand && dragStart != null) {
      final gridPos = _localToGrid(dragStart!);
      drawProvider.setCell(gridPos.x, gridPos.y, drawProvider.getIsDrawing(),
          preview: false);
    }
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (dragStart == null) return;

    final localPosition = _getLocalPosition(details.globalPosition);
    final shape = drawProvider.selectedShape;

    final start = _localToGrid(dragStart!);
    final end = _localToGrid(localPosition);

    drawProvider.clearPreviewGrid();

    switch (shape) {
      case DrawShape.freehand:
        _drawLine(start.x, start.y, end.x, end.y, preview: false);
        dragStart = localPosition;
        break;
      case DrawShape.square:
        _previewCells(squareCells(_cell(start), _cell(end)));
        break;
      case DrawShape.rectangle:
        _previewCells(rectangleCells(_cell(start), _cell(end)));
        break;
      case DrawShape.circle:
        _previewCells(circleCells(_cell(start), _cell(end)));
        break;
      case DrawShape.triangle:
        int height = (end.x - start.x).abs();
        _drawTriangle(start.x, start.y, height, preview: true);
        break;
    }

    if (shape != DrawShape.freehand) {
      drawProvider.refreshPreviewGrid();
    }
  }

  void _handlePanEnd(DragEndDetails details) {
    if (drawProvider.selectedShape != DrawShape.freehand) {
      drawProvider.commitGridUpdate();
    }
    dragStart = null;
  }

  void _drawLine(int r1, int c1, int r2, int c2, {bool preview = false}) {
    int dx = (c2 - c1).abs(), dy = (r2 - r1).abs();
    int sx = c1 < c2 ? 1 : -1;
    int sy = r1 < r2 ? 1 : -1;
    int err = dx - dy, x = c1, y = r1;

    while (true) {
      drawProvider.setCell(y, x, drawProvider.getIsDrawing(), preview: preview);
      if (x == c2 && y == r2) break;
      int e2 = 2 * err;
      if (e2 > -dy) {
        err -= dy;
        x += sx;
      }
      if (e2 < dx) {
        err += dx;
        y += sy;
      }
    }
  }

  GridCell _cell(({int x, int y}) position) =>
      (row: position.x, col: position.y);

  void _previewCells(Iterable<GridCell> cells) {
    for (final cell in cells) {
      drawProvider.setCell(cell.row, cell.col, drawProvider.getIsDrawing(),
          preview: true);
    }
  }

  void _drawTriangle(int row, int col, int height, {bool preview = false}) {
    for (int i = 0; i <= height; i++) {
      for (int j = -i; j <= i; j++) {
        drawProvider.setCell(row + i, col + j, drawProvider.getIsDrawing(),
            preview: preview);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;

    return ChangeNotifierProvider.value(
      value: drawProvider,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: _handlePanStart,
        onPanUpdate: _handlePanUpdate,
        onPanEnd: _handlePanEnd,
        child: AspectRatio(
          aspectRatio: 4.0,
          child: Consumer<DrawBadgeProvider>(
            builder: (_, value, __) => CustomPaint(
              painter: BadgePaint(grid: value.getDrawViewGrid()),
              size: Size(width, width / 4.0),
            ),
          ),
        ),
      ),
    );
  }
}
