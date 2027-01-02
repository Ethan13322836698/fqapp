import 'dart:typed_data';

/// Short-lived compressed JPEG sources for Android region decoding. Keys are
/// digests of the complete request, never raw URLs, cookies or local paths.
class ComicRegionBytes {
  ComicRegionBytes(this.onChange);

  final void Function() onChange;
  static const maxPage = 4 * 1024 * 1024;
  static const maxTotal = 6 * 1024 * 1024;
  final _pages = <String, ({Uint8List data, int chapter})>{};
  final _pending = <String, Future<Uint8List>>{};
  int _bytes = 0;
  int get bytes => _bytes;
  int _chapter = 0;
  bool _enabled = true;
  bool _closed = false;

  Uint8List? read(String key) {
    final page = _pages.remove(key);
    if (page == null) return null;
    _pages[key] = page;
    return page.data;
  }

  Future<Uint8List> load(
    String key,
    int chapter,
    Future<Uint8List> Function() download,
  ) {
    if (_closed) return Future.error(StateError('Reader closed'));
    final hit = read(key);
    if (hit != null) return Future.value(hit);
    final active = _pending[key];
    if (active != null) return active;
    late final Future<Uint8List> flight;
    flight = Future.sync(download)
        .then((data) {
          if (_pending[key] == flight &&
              _enabled &&
              (chapter - _chapter).abs() <= 1 &&
              data.length <= maxPage &&
              data.length >= 3 &&
              data[0] == 0xff &&
              data[1] == 0xd8 &&
              data[2] == 0xff) {
            while (_pages.isNotEmpty &&
                (_bytes + data.length > maxTotal || _pages.length >= 8)) {
              discard(_pages.keys.first);
            }
            _pages[key] = (data: data, chapter: chapter);
            _bytes += data.length;
            onChange();
          }
          return data;
        })
        .whenComplete(() {
          if (_pending[key] == flight) _pending.remove(key);
        });
    _pending[key] = flight;
    return flight;
  }

  void discard(String key) {
    _pending.remove(key);
    _bytes -= _pages.remove(key)?.data.length ?? 0;
  }

  void configure(int chapter, {required bool enabled}) {
    _chapter = chapter;
    _enabled = enabled && !_closed;
    if (!_enabled) {
      clear();
      return;
    }
    for (final key in _pages.keys.toList()) {
      if ((_pages[key]!.chapter - chapter).abs() > 1) discard(key);
    }
  }

  void clear() {
    _pages.clear();
    _pending.clear();
    _bytes = 0;
  }

  void close() {
    _closed = true;
    clear();
  }
}
