import 'package:badgemagic/others/clipart_layout.dart';
import 'package:badgemagic/others/clipart_prompt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<List<bool>> grid;
  setUp(() => grid = List.generate(11, (_) => List.filled(44, false)));

  test('an empty badge has no occupied area', () {
    expect(ClipartLayout(grid).description, 'Empty badge.');
  });

  test('the prompt reports available columns right up to existing work', () {
    grid[3][10] = grid[7][33] = true;
    final request = ClipartPrompt('Add a line', grid);
    expect(request.user, contains('Artwork x=10..33, y=3..7.'));
    expect(request.user, contains('Free columns: 11..32, 0..9, 34..43.'));
    grid[3][12] = true;
    expect(ClipartLayout(grid).description, contains('11..11'));
  });

  test('a full-width stroke leaves no free columns', () {
    grid[0].fillRange(0, 44, true);
    expect(ClipartLayout(grid).description, contains('Free columns: none.'));
  });
}
