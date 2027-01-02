/// Map physical turns to logical pages. A wide image already contains a
/// spread and gets its own turn. Never pair across a chapter boundary.
class ComicSpreads {
  ComicSpreads(Iterable<int> lengths, {bool Function(int page)? isWide}) {
    var start = 0;
    for (final length in lengths) {
      final end = start + length;
      while (start < end) {
        final first = start++;
        final paired =
            start < end &&
            isWide?.call(first) != true &&
            isWide?.call(start) != true;
        _turns.add(_pages.length);
        if (paired) _turns.add(_pages.length);
        _pages.add((first: first, second: paired ? start++ : null));
      }
    }
  }

  final _pages = <({int first, int? second})>[];
  final _turns = <int>[];
  int get length => _pages.length;
  int turnOf(int page) => _turns[page];
  ({int first, int? second}) operator [](int turn) => _pages[turn];
}
