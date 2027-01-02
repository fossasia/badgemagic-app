import 'package:material_ui/material_ui.dart';
import 'package:badgemagic/badge_animation/ani_left.dart';
import 'package:badgemagic/badge_animation/animation_abstract.dart';
import 'package:badgemagic/others/clipart_drawing_tools.dart';

enum DrawShape { freehand, square, rectangle, circle, triangle }

class DrawBadgeProvider extends ChangeNotifier {
  final int rows = ClipartDrawingTools.height;
  final int cols = ClipartDrawingTools.width;

  late List<List<bool>> _drawViewGrid =
      List.generate(rows, (_) => List.filled(cols, false));
  late final List<List<bool?>> _previewGrid =
      List.generate(rows, (_) => List<bool?>.filled(cols, null));
  bool _manualStroke = false;
  final List<List<List<bool>>> _undoStack = [];
  final List<List<List<bool>>> _redoStack = [];

  bool isDrawing = true;
  DrawShape _selectedShape = DrawShape.freehand;
  BadgeAnimation currentAnimation = LeftAnimation();

  List<List<bool>> getDrawViewGrid() {
    return List.generate(
      rows,
      (i) => List.generate(
        cols,
        (j) {
          final preview = _previewGrid[i][j];
          return preview ?? _drawViewGrid[i][j];
        },
      ),
    );
  }

  DrawShape get selectedShape => _selectedShape;
  bool getIsDrawing() => isDrawing;
  bool get strokeInProgress => _manualStroke;
  bool get canUndo => _undoStack.isNotEmpty && !hasPendingPreview;
  bool get canRedo => _redoStack.isNotEmpty && !hasPendingPreview;
  bool get hasPendingPreview =>
      !_manualStroke &&
      _previewGrid.any((row) => row.any((value) => value != null));

  /// Consecutive calls build on the visible canvas without touching history.
  bool previewTool(String tool, Object? args) {
    if (_manualStroke) return false;
    final changes = ClipartDrawingTools(getDrawViewGrid()).resolve(tool, args);
    return applyPreviewDelta(changes);
  }

  /// A toggle can preview an addition or an erasure. A second toggle
  /// restores the committed value, so a net-zero edit creates no undo step.
  bool applyPreviewDelta(Iterable<ClipartPixel> changes) {
    if (_manualStroke) return false;
    var changed = false;
    for (final pixel in changes) {
      final row = _previewGrid[pixel.y];
      row[pixel.x] =
          row[pixel.x] == null ? !_drawViewGrid[pixel.y][pixel.x] : null;
      changed = true;
    }
    if (changed) notifyListeners();
    return changed;
  }

  void cancelPreview() {
    if (!hasPendingPreview) return;
    clearPreviewGrid();
    notifyListeners();
  }

  void toggleIsDrawing(bool drawing) {
    isDrawing = drawing;
    notifyListeners();
  }

  void setShape(DrawShape shape) {
    _selectedShape = shape;
    notifyListeners();
  }

  void setCell(int row, int col, bool value, {bool preview = false}) {
    if (row >= 0 && row < rows && col >= 0 && col < cols) {
      if (preview) {
        _previewGrid[row][col] =
            value == _drawViewGrid[row][col] ? null : value;
      } else {
        _drawViewGrid[row][col] = value;
        notifyListeners();
      }
    }
  }

  void refreshPreviewGrid() {
    notifyListeners();
  }

  void clearPreviewGrid() {
    for (int i = 0; i < rows; i++) {
      for (int j = 0; j < cols; j++) {
        _previewGrid[i][j] = null;
      }
    }
  }

  void commitGridUpdate() {
    if (!hasPendingPreview) return;
    _pushToUndoStack();
    for (int i = 0; i < rows; i++) {
      for (int j = 0; j < cols; j++) {
        if (_previewGrid[i][j] != null) {
          _drawViewGrid[i][j] = _previewGrid[i][j]!;
        }
      }
    }

    clearPreviewGrid();
    notifyListeners();
  }

  void resetDrawViewGrid() {
    clearPreviewGrid();
    _pushToUndoStack();
    _drawViewGrid =
        List.generate(rows, (_) => List.generate(cols, (_) => false));
    notifyListeners();
  }

  void updateDrawViewGrid(List<List<bool>> badgeData) {
    clearPreviewGrid();
    _pushToUndoStack();
    for (int i = 0; i < rows; i++) {
      for (int j = 0; j < cols; j++) {
        _drawViewGrid[i][j] =
            (j < badgeData[0].length) ? badgeData[i][j] : false;
      }
    }
    notifyListeners();
  }

  GridPosition getGridPosition(Offset position, double cellSize) {
    final row = (position.dy / cellSize).floor();
    final col = (position.dx / cellSize).floor();
    return GridPosition(row, col);
  }

  void _pushToUndoStack() {
    _undoStack.add(_copyGrid(_drawViewGrid));
    _redoStack.clear();
  }

  // Finger shapes and tool calls share the same preview layer.
  bool beginStroke() {
    if (_manualStroke || hasPendingPreview) return false;
    _manualStroke = true;
    if (_selectedShape == DrawShape.freehand) _pushToUndoStack();
    return true;
  }

  void endStroke({bool cancelled = false}) {
    if (!_manualStroke) return;
    _manualStroke = false;
    if (_selectedShape == DrawShape.freehand) return;
    if (cancelled) {
      cancelPreview();
    } else {
      commitGridUpdate();
    }
  }

  void undo() {
    if (canUndo) {
      _redoStack.add(_copyGrid(_drawViewGrid));
      _drawViewGrid = _undoStack.removeLast();
      notifyListeners();
    }
  }

  void redo() {
    if (canRedo) {
      _undoStack.add(_copyGrid(_drawViewGrid));
      _drawViewGrid = _redoStack.removeLast();
      notifyListeners();
    }
  }

  List<List<bool>> _copyGrid(List<List<bool>> grid) {
    return grid.map((row) => List<bool>.from(row)).toList();
  }
}

class GridPosition {
  final int x;
  final int y;

  GridPosition(this.x, this.y);
}
