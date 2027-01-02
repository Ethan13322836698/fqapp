import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../services/app_log.dart';
import '../../services/app_theme.dart';
import '../../services/renderer_capabilities.dart';
import 'comic_idle_trim.dart';
import 'comic_region.dart';
import 'comic_region_bytes.dart';

/// Own only comic streams. Loading directly avoids pinning another copy in
/// Flutter's shared ImageCache and leaves book covers and other readers alone.
class ComicDecodePool {
  ComicDecodePool({this.preview = false}) {
    if (!preview) comicIdleTrim.open();
    _trim();
    lowRamDevice.addListener(_trim);
    einkModeNotifier.addListener(clear);
  }
  final bool preview;
  late final regionBytes = ComicRegionBytes(_trim);
  static const mib = 1024 * 1024;
  final _cache = <Object, _Entry>{};
  final _queue = Queue<_Job>();
  final _running = <_Job>{};
  int _bytes = 0, _epoch = 0, _chapter = 0;
  int _peakBytes = 0;
  // UI handles can share pixels with each other and with a cache entry.
  // Report these independently, never add them to the LRU budget.
  int _frames = 0, _frameBytes = 0, _peakFrameBytes = 0, _late = 0;
  int get frames => _frames;
  int get frameBytes => _frameBytes;
  int get lateFrames => _late;
  int get draining => _running.where((job) => job.cancelled).length;

  void retainFrame(ImageInfo info) {
    _frames++;
    _frameBytes += info.sizeBytes;
    if (_frameBytes > _peakFrameBytes) _peakFrameBytes = _frameBytes;
  }

  void releaseFrame(ImageInfo info) {
    _frames--;
    _frameBytes -= info.sizeBytes;
    assert(_frames >= 0 && _frameBytes >= 0);
    info.dispose();
  }

  bool _fast = false;
  int joined = 0, skipped = 0;
  Future<void> _pixels = Future.value();

  void setFast(bool value) {
    if (_fast == value || _closed) return;
    _fast = value;
    _trim();
    _pump();
  }

  int decoded = 0, cancelled = 0, hits = 0;
  bool _paused = false, _closed = false, _pressure = false;
  int get bytes => _bytes;
  int get pending => _queue.length;
  int get active => _running.length;
  int get limit => preview || lowRamDevice.value || _pressure ? 1 : 2;
  int get budget {
    if (_closed || _paused) return 0;
    if (preview) return mib;
    if (_pressure) return 12 * mib;
    if (_fast) return 16 * mib;
    return (lowRamDevice.value ? 24 : 36) * mib;
  }

  String get stats =>
      'bytes=$_bytes encodedBytes=${regionBytes.bytes} peakBytes=$_peakBytes budget=$budget entries=${_cache.length} '
      'active=$active queued=$pending decoded=$decoded hits=$hits cancelled=$cancelled '
      'frames=$frames frameBytes=$frameBytes peakFrameBytes=$_peakFrameBytes '
      'joined=$joined skipped=$skipped fast=$_fast draining=$draining late=$lateFrames '
      'sharedLive=${imageCache.liveImageCount} sharedBytes=${imageCache.currentSizeBytes}';

  void moveTo(int chapter) {
    if (_chapter == chapter) return;
    _chapter = chapter;
    _pressure = false;
    _trim();
  }

  void _trim() {
    regionBytes.configure(
      _chapter,
      enabled:
          !preview && !_paused && !_closed && !_pressure && !lowRamDevice.value,
    );
    for (final key in _cache.keys.toList()) {
      final entry = _cache[key]!;
      if ((entry.chapter - _chapter).abs() > 1 ||
          _bytes + regionBytes.bytes > budget) {
        _drop(key);
      }
    }
  }

  void _drop(Object key) {
    final old = _cache.remove(key);
    if (old == null) return;
    _bytes -= old.bytes;
    old.handle.dispose();
  }

  void clear() {
    ++_epoch;
    regionBytes.clear();
    for (final key in _cache.keys.toList()) {
      _drop(key);
    }
  }

  void pressure() {
    _pressure = true;
    clear();
    _trim();
    AppLog.i('comic-memory', 'pressure $stats');
  }

  void pause(bool value) {
    _paused = value;
    _trim();
    if (value) {
      clear();
    } else {
      _pump();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    regionBytes.close();
    lowRamDevice.removeListener(_trim);
    einkModeNotifier.removeListener(clear);
    clear();
    for (final job in [..._queue, ..._running]) {
      job.cancel();
    }
    _queue.clear();
    if (!preview) comicIdleTrim.close(_peakBytes);
    if (!preview) AppLog.i('comic-memory', 'exit $stats');
  }

  /// A queued page can be cancelled before opening the file/socket. Already
  /// started platform decodes keep their slot until the first frame or error.
  void Function() request(
    ImageProvider<Object> provider,
    ImageConfiguration config,
    int chapter,
    ImageStreamListener listener,
  ) {
    if (_closed) return () {};
    // Coalesce before a queue slot is consumed. Keep configurations,
    // headers (provider equality), chapters and cache epochs isolated.
    final existing = [..._running, ..._queue]
        .where(
          (j) =>
              !j.cancelled &&
              j.epoch == _epoch &&
              j.chapter == chapter &&
              j.provider == provider &&
              j.config == config,
        )
        .firstOrNull;
    final job = existing ?? _Job(provider, config, chapter, _epoch);
    if (existing == null) {
      _queue.add(job);
      scheduleMicrotask(_pump);
    } else {
      joined++;
    }
    job.add(listener);
    var detached = false;
    return () {
      if (detached) return;
      detached = true;
      job.remove(listener);
      if (job.cancelled && (_queue.remove(job) || _running.contains(job))) {
        cancelled++;
      }
    };
  }

  void _pump() {
    while (!_closed && !_paused && active < limit && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _running.add(job);
      unawaited(_start(job, _epoch));
    }
  }

  Future<void> _start(_Job job, int epoch) async {
    final first = Completer<void>();
    // Providers can fetch compressed bytes concurrently. Serialize expansion
    // through the first frame, including file reads that finish after a fling.
    Completer<void>? slot;
    Future<ui.Codec> decode(
      ui.ImmutableBuffer buffer, {
      ui.TargetImageSizeCallback? getTargetSize,
    }) async {
      if (slot == null && !first.isCompleted && !job.cancelled) {
        final previous = _pixels;
        final done = slot = Completer<void>();
        _pixels = previous.then((_) => done.future);
        await previous;
      }
      if (job.cancelled || first.isCompleted) {
        skipped++;
        buffer.dispose();
        throw StateError('Comic page no longer requested');
      }
      return PaintingBinding.instance.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: getTargetSize,
      );
    }

    ImageStreamCompleter? source;
    ImageStreamListener? observer;
    try {
      final key = await job.provider.obtainKey(job.config);
      if (job.cancelled) return;
      final hit = _cache.remove(key);
      if (hit != null) {
        _cache[key] = hit;
        hits++;
        job.attach(hit.stream);
        return;
      }
      // As in ResizeImage, delegate to the wrapped decoder with its own key.
      // resolve() here would register a second, global cache owner.
      // ignore: invalid_use_of_protected_member
      final stream = source = job.provider.loadImage(key, decode);
      observer = ImageStreamListener(
        (info, _) {
          final size = info.sizeBytes;
          info.dispose();
          if (first.isCompleted) return;
          first.complete();
          decoded++;
          if (job.cancelled) _late++;
          if (job.cancelled ||
              key is ComicRegionProvider ||
              epoch != _epoch ||
              size > budget ||
              (job.chapter - _chapter).abs() > 1) {
            return;
          }
          _drop(key);
          _cache[key] = _Entry(stream, stream.keepAlive(), size, job.chapter);
          _bytes += size;
          _trim();
          if (_bytes > _peakBytes) _peakBytes = _bytes;
        },
        onError: (e, s) {
          if (!first.isCompleted) first.complete();
        },
      );
      stream.addListener(observer);
      job.attach(stream);
      await first.future.timeout(const Duration(seconds: 45));
    } catch (e, s) {
      if (!job.cancelled) {
        job.fail(e, s);
      }
    } finally {
      if (!first.isCompleted) first.complete();
      slot?.complete();
      if (observer != null) source?.removeListener(observer);
      _running.remove(job);
      if (_closed && !preview && active == 0) {
        AppLog.i('comic-memory', 'drained $stats');
      }
      scheduleMicrotask(_pump);
    }
  }
}

class _Entry {
  _Entry(this.stream, this.handle, this.bytes, this.chapter);
  final ImageStreamCompleter stream;
  final ImageStreamCompleterHandle handle;
  final int bytes, chapter;
}

class _Job {
  _Job(this.provider, this.config, this.chapter, this.epoch);
  final ImageProvider<Object> provider;
  final ImageConfiguration config;
  final int chapter, epoch;
  final _listeners = <ImageStreamListener>[];
  ImageStreamCompleter? stream;
  bool get cancelled => _listeners.isEmpty;

  void add(ImageStreamListener listener) {
    _listeners.add(listener);
    stream?.addListener(listener);
  }

  void attach(ImageStreamCompleter source) {
    if (cancelled) return;
    stream = source;
    for (final listener in _listeners.toList()) {
      if (_listeners.contains(listener)) source.addListener(listener);
    }
  }

  void remove(ImageStreamListener listener) {
    if (!_listeners.remove(listener)) return;
    stream?.removeListener(listener);
    if (cancelled) stream = null;
  }

  void cancel() {
    for (final listener in _listeners.toList()) {
      remove(listener);
    }
  }

  void fail(Object error, StackTrace stack) {
    for (final listener in _listeners.toList()) {
      if (!_listeners.contains(listener)) continue;
      remove(listener);
      listener.onError?.call(error, stack);
    }
  }
}
