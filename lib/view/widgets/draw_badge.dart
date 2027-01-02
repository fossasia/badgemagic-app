import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:badgemagic/others/clipart_drawing_tools.dart';
import 'package:badgemagic/providers/draw_badge_provider.dart';
import 'package:badgemagic/view/widgets/badge_paint.dart';
import 'package:badgemagic/utils/badge_utils.dart';

class BMBadge extends StatefulWidget {
  final DrawBadgeProvider provider;

  const BMBadge({super.key, required this.provider});

  @override
  State<BMBadge> createState() => _BMBadgeState();
}

class _BMBadgeState extends State<BMBadge> {
  DrawBadgeProvider get drawProvider => widget.provider;
  final badgeUtils = BadgeUtils();
  Offset? dragStart;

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

  ClipartPixel _localToGrid(Offset localPosition) {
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

    var cellSize = badgeWidth / drawProvider.cols;

    MapEntry<double, double> cellStartCoordinate =
        badgeUtils.getCellStartCoordinate(offsetWidthBadgeBackground,
            offsetHeightBadgeBackground, badgeWidth, badgeHeight);
    double cellStartX = cellStartCoordinate.key;
    double cellStartY = cellStartCoordinate.value;

    double relativeX = localPosition.dx - cellStartX;
    double relativeY = localPosition.dy - cellStartY;

    int col =
        (relativeX / (cellSize * 0.93)).floor().clamp(0, drawProvider.cols - 1);
    int row = (relativeY / cellSize).floor().clamp(0, drawProvider.rows - 1);

    return (x: col, y: row);
  }

  void _handlePanStart(DragStartDetails details) {
    if (!drawProvider.beginStroke()) return;
    dragStart = _getLocalPosition(details.globalPosition);

    if (drawProvider.selectedShape == DrawShape.freehand && dragStart != null) {
      final gridPos = _localToGrid(dragStart!);
      drawProvider.setCell(gridPos.y, gridPos.x, drawProvider.getIsDrawing(),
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
        for (final p in ClipartDrawingTools.line(start, end)) {
          drawProvider.setCell(p.y, p.x, drawProvider.getIsDrawing());
        }
        dragStart = localPosition;
        break;
      case DrawShape.square:
        int size = ((end.x - start.x).abs() + (end.y - start.y).abs()) ~/ 2;
        _drawSquare(start.y, start.x, size, preview: true);
        break;
      case DrawShape.rectangle:
        int w = (end.x - start.x).abs() ~/ 2;
        int h = (end.y - start.y).abs() ~/ 2;
        _drawRectangle(start.y, start.x, h, w, preview: true);
        break;
      case DrawShape.circle:
        int radius = ((end.x - start.x).abs() + (end.y - start.y).abs()) ~/ 2;
        _drawCircle(start.y, start.x, radius, preview: true);
        break;
      case DrawShape.triangle:
        int height = (end.y - start.y).abs();
        _drawTriangle(start.y, start.x, height, preview: true);
        break;
    }

    if (shape != DrawShape.freehand) {
      drawProvider.refreshPreviewGrid();
    }
  }

  void _endStroke({bool cancelled = false}) {
    drawProvider.endStroke(cancelled: cancelled);
    dragStart = null;
  }

  void _drawSquare(int row, int col, int radius, {bool preview = false}) {
    for (int i = -radius; i <= radius; i++) {
      for (int j = -radius; j <= radius; j++) {
        drawProvider.setCell(row + i, col + j, drawProvider.getIsDrawing(),
            preview: preview);
      }
    }
  }

  void _drawRectangle(int row, int col, int h, int w, {bool preview = false}) {
    for (int i = -h; i <= h; i++) {
      for (int j = -w; j <= w; j++) {
        drawProvider.setCell(row + i, col + j, drawProvider.getIsDrawing(),
            preview: preview);
      }
    }
  }

  void _drawCircle(int row, int col, int radius, {bool preview = false}) {
    for (int i = -radius; i <= radius; i++) {
      for (int j = -radius; j <= radius; j++) {
        if ((i * i + j * j) <= radius * radius) {
          drawProvider.setCell(row + i, col + j, drawProvider.getIsDrawing(),
              preview: preview);
        }
      }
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
        onPanEnd: (_) => _endStroke(),
        // An accepted pan ends even on pointer cancellation. Drop a shape
        // preview before the recognizer can commit the interrupted drag.
        child: Listener(
          onPointerCancel: (_) => _endStroke(cancelled: true),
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
      ),
    );
  }
}
