/// Grid cells covered by the shapes in Draw Clipart. A shape fills the area
/// between the cell where the drag started and the cell under the finger.
typedef GridCell = ({int row, int col});

/// Every cell of the box with corners [start] and [end].
Iterable<GridCell> rectangleCells(GridCell start, GridCell end) sync* {
  final top = start.row < end.row ? start.row : end.row;
  final bottom = start.row < end.row ? end.row : start.row;
  final left = start.col < end.col ? start.col : end.col;
  final right = start.col < end.col ? end.col : start.col;
  for (var row = top; row <= bottom; row++) {
    for (var col = left; col <= right; col++) {
      yield (row: row, col: col);
    }
  }
}

/// The square that starts at [start], grows toward [end] and has the longer
/// side of their box.
({GridCell start, GridCell end}) squareCorners(GridCell start, GridCell end) {
  final rows = (end.row - start.row).abs();
  final cols = (end.col - start.col).abs();
  final side = rows > cols ? rows : cols;
  return (
    start: start,
    end: (
      row: start.row + (end.row < start.row ? -side : side),
      col: start.col + (end.col < start.col ? -side : side),
    ),
  );
}

/// Every cell of the square from [squareCorners].
Iterable<GridCell> squareCells(GridCell start, GridCell end) {
  final square = squareCorners(start, end);
  return rectangleCells(square.start, square.end);
}

/// The filled circle that fits in the square from [squareCorners].
Iterable<GridCell> circleCells(GridCell start, GridCell end) sync* {
  final square = squareCorners(start, end);
  final radius = (square.end.row - square.start.row).abs() / 2;
  final centerRow = (square.start.row + square.end.row) / 2;
  final centerCol = (square.start.col + square.end.col) / 2;
  final limit = radius * radius + radius / 2;
  for (final cell in rectangleCells(square.start, square.end)) {
    final dr = cell.row - centerRow;
    final dc = cell.col - centerCol;
    if (dr * dr + dc * dc <= limit) yield cell;
  }
}
