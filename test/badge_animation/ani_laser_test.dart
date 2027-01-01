import 'package:badgemagic/badge_animation/ani_laser.dart';
import 'package:flutter_test/flutter_test.dart';

const int _badgeHeight = 11;
const int _badgeWidth = 44;

/// The laser needs one badge width to draw a page and one to wipe it out.
const int _stepsPerPage = _badgeWidth * 2;

/// Builds a text of [pages] full pages, where page `n` is a line in row `n`.
List<List<bool>> _textWithPages(int pages) => List.generate(
      _badgeHeight,
      (row) => List.generate(
        pages * _badgeWidth,
        (col) => col ~/ _badgeWidth == row,
      ),
    );

List<List<bool>> _render(List<List<bool>> text, int step) {
  final canvas = List.generate(
    _badgeHeight,
    (_) => List.filled(_badgeWidth, false),
  );
  LaserAnimation()
      .processAnimation(_badgeHeight, _badgeWidth, step, text, canvas);
  return canvas;
}

/// Returns the pages that have at least one lit LED at [step].
Set<int> _visiblePages(List<List<bool>> text, int step) {
  final canvas = _render(text, step);
  return {
    for (int row = 0; row < _badgeHeight; row++)
      if (canvas[row].contains(true)) row,
  };
}

void main() {
  for (final pages in [1, 2, 3]) {
    test('draws and wipes each page before the next one ($pages pages)', () {
      final text = _textWithPages(pages);

      // Two rounds, to cover the return from the last page to the first.
      for (int step = 0; step < 2 * pages * _stepsPerPage; step++) {
        final page = (step ~/ _stepsPerPage) % pages;
        expect(_visiblePages(text, step), {page}, reason: 'step $step');
      }
    });
  }

  test('shows every page completely before wiping it out', () {
    const pages = 3;
    final text = _textWithPages(pages);

    for (int page = 0; page < pages; page++) {
      final canvas = _render(text, page * _stepsPerPage + _badgeWidth);
      expect(canvas[page], everyElement(isTrue), reason: 'page $page');
    }
  });

  test('draws and wipes a last page that is narrower than the badge', () {
    const pages = 2;
    const lastPageWidth = 6;
    final text = [
      for (final row in _textWithPages(pages))
        row.sublist(0, _badgeWidth + lastPageWidth),
    ];

    // The badge stays dark after the last column, until the first page returns.
    const darkFrom = _stepsPerPage + _badgeWidth + lastPageWidth;
    for (int step = 0; step < 2 * pages * _stepsPerPage; step++) {
      final stepInRound = step % (pages * _stepsPerPage);
      final expected =
          stepInRound < darkFrom ? {stepInRound ~/ _stepsPerPage} : <int>{};
      expect(_visiblePages(text, step), expected, reason: 'step $step');
    }

    final canvas = _render(text, _stepsPerPage + _badgeWidth);
    expect(canvas[1], List.generate(_badgeWidth, (col) => col < lastPageWidth));
  });
}
