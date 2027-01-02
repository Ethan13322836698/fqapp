part of '../comic_reader_page.dart';

/// A chapter request can be promoted to foreground without starting another
/// whole-chapter download. No signed resource URLs are persisted.
class _ComicFlight {
  _ComicFlight(this.epoch, {Stopwatch? age})
    : age = age ?? (Stopwatch()..start());
  final int epoch;
  final request = BackendRequest();
  final Stopwatch age;
  late final Future<List<ComicImage>> pages;
  bool done = false;
  bool failed = false;
}

extension _ComicReaderPrefetch on _ComicReaderPageState {
  void _updateWindow(int chapter, int page) {
    final now = _pace.elapsedMilliseconds;
    final last = _lastTurn;
    _lastTurn = now;
    if (last != null && now - last < 110 ||
        (page - _visiblePage).abs() > 3 ||
        _fast) {
      _fast = true;
      _pool.setFast(true);
      _settlePace?.cancel();
      _settlePace = Timer(const Duration(milliseconds: 220), () {
        if (!mounted) return;
        _pool.setFast(false);
        _setState(() => _fast = false);
        _warmNext();
      });
    }
    if (chapter == _chapterIndex) return;
    _pool.moveTo(chapter);
    _readyImages.removeWhere(
      (i) => i != _lastReadPage && (_spanAt(i).chapter - chapter).abs() > 1,
    );
    AppLog.d('comic-memory', 'chapter=$chapter ${_pool.stats}');
  }

  void _clearAhead() {
    for (final flight in _ahead.values) {
      flight.request.cancel();
    }
    _ahead.clear();
  }

  bool _reusable(_ComicFlight flight) =>
      !flight.request.isCancelled &&
      flight.epoch == _epoch &&
      (!flight.done || flight.age.elapsed < const Duration(minutes: 2));

  // Completed manifests (including denials) survive brief interruptions. Only
  // cancel in-flight work in the background or outside the requested window.
  void _trimAhead() {
    _ahead.removeWhere((chapter, flight) {
      if (chapter > _chapterIndex &&
          chapter <= _chapterIndex + _preload &&
          (_appActive || flight.done) &&
          _reusable(flight)) {
        return false;
      }
      flight.request.cancel();
      return true;
    });
  }

  void _setPreload(int count) {
    _preload = count;
    _memoryPressureChapter = null;
    _trimAhead();
    _warmNext();
  }

  void _warmNext() {
    if (!mounted ||
        !_appActive ||
        _preload == 0 ||
        _fast ||
        _memoryPressureChapter == _chapterIndex ||
        _spans.isEmpty ||
        _loading ||
        widget.offlineOnly ||
        _joining != null ||
        _nextChapterError != null) {
      return;
    }
    _memoryPressureChapter = null;
    final end = math.min(widget.chapters.length - 1, _chapterIndex + _preload);
    // Only one speculative chapter in flight. Core-backed chapters may
    // already contain hundreds of requests, so don't fan out across books.
    if (_ahead.values.any((f) => !f.done)) return;
    for (var i = _spans.last.chapter + 1; i <= end; i++) {
      final existing = _ahead[i];
      if (existing != null) {
        if (existing.failed) break;
        continue;
      }
      final chapter = widget.chapters[i];
      if (chapter.disabled) break;
      _ahead[i] = _startFlight(i);
      break;
    }
  }

  int get _epoch => widget.chapterLoader != null || widget.offlineOnly
      ? 0
      : BackendService.instance.transport.routeEpoch;

  _ComicFlight _startFlight(int index) {
    final flight = _ComicFlight(_epoch);
    flight.pages = _requestChapterImages(
      widget.chapters[index],
      flight.request,
    );
    // Observe speculative errors without consuming them. A foreground
    // waiter sees the same result and can offer an explicit retry.
    unawaited(
      flight.pages.then<void>(
        (_) {
          flight.done = true;
          flight.age.reset();
          if (mounted && identical(_ahead[index], flight)) _warmNext();
        },
        onError: (Object _) {
          flight.done = true;
          flight.failed = true;
        },
      ),
    );
    return flight;
  }

  _ComicFlight _takeChapter(int index) {
    final flight = _ahead.remove(index);
    if (flight != null) {
      if (_reusable(flight)) return flight;
      flight.request.cancel();
    }
    return _startFlight(index);
  }

  // Preserve only the requested window when detaching joined chapters.
  void _retainWindow(int index, {required bool includeCurrent}) {
    final first = includeCurrent ? index : index + 1;
    final end = index + (widget.offlineOnly ? 0 : _preload);
    _ahead.removeWhere((chapter, flight) {
      if (chapter >= first && chapter <= end) return false;
      flight.request.cancel();
      return true;
    });
    if (_joining != null && _spans.isNotEmpty) {
      final chapter = _spans.last.chapter + 1;
      if (chapter >= first && chapter <= end) {
        _ahead[chapter] = _joining!;
        _joining = null;
      }
    }
    for (final span in _spans) {
      if (span.chapter < first || span.chapter > end || span.epoch != _epoch) {
        continue;
      }
      _ahead[span.chapter] = _ComicFlight(span.epoch, age: span.age)
        ..done = true
        ..pages = Future.value(
          _images.sublist(span.start, span.start + span.length),
        );
    }
  }

  void _setContinuous(bool value) {
    _continuous = value;
    if (value) {
      _scheduleRestore();
      return;
    }
    _retainWindow(_chapterIndex, includeCurrent: false);
    _joining?.request.cancel();
    _joining = null;
    _nextChapterError = null;
    if (_spans.length <= 1) return;
    // Detach joined chapters without a network round trip or losing the
    // current page. All indices in the reader now refer to this chapter.
    final span = _spanAt(_visiblePage);
    final end = span.start + span.length;
    final position = (_logicalPosition() - span.start).clamp(
      0.0,
      span.length.toDouble(),
    );
    final ready = [
      for (final page in _readyImages)
        if (page >= span.start && page < end) page - span.start,
    ];
    _cancelRefreshes();
    ++_loadGeneration;
    _images = _images.sublist(span.start, end);
    _ratios = _ratios.sublist(span.start, end);
    _readyImages
      ..clear()
      ..addAll(ready);
    _spans
      ..clear()
      ..add((
        chapter: span.chapter,
        start: 0,
        length: span.length,
        epoch: span.epoch,
        age: span.age,
      ));
    _spreads = null;
    _visiblePage -= span.start;
    _lastReadPage = _visiblePage;
    _lastPosition = position;
    _progressReady = _readyImages.contains(_visiblePage);
    if (_stripAnchor != null) _stripAnchor = position;
    _resetComicLayout(position);
    _warmNext();
  }

  void _resetComicLayout(double position) {
    _pageController?.dispose();
    _pageController = null;
    _layout = null;
    _previousLayout = null;
    _restoring = true;
    _restoreAnchor = _pagedMode ? null : position;
    ++_layoutRevision;
    ++_restoreTicket;
  }

  void _syncSpreads() {
    final dual =
        _autoDual && _wide && _chosenMode != ComicReadingMode.pageVertical;
    if (dual == _dualActive) return;
    final position = _images.isEmpty
        ? 0.0
        : _restoreAnchor ?? _logicalPosition();
    _dualActive = dual;
    _stripAnchor = dual && !_chosenMode.isPaged ? position : null;
    if (_images.isNotEmpty) _resetComicLayout(position);
  }
}
