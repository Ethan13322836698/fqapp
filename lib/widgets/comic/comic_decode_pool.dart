import 'dart:async';
import 'dart:collection';

import 'package:flutter/painting.dart';

import '../../services/app_log.dart';
import '../../services/app_theme.dart';
import '../../services/renderer_capabilities.dart';

/// Own only comic streams. Loading directly avoids pinning another copy in
/// Flutter's shared ImageCache and leaves book covers and other readers alone.
class ComicDecodePool {
  ComicDecodePool({this.preview = false}) {
    lowRamDevice.addListener(_trim);
    einkModeNotifier.addListener(clear);
  }
  final bool preview;
  static const mib = 1024 * 1024;
  final _cache = <Object, _Entry>{};
  final _queue = Queue<_Job>();
  final _running = <_Job>{};
  int _bytes = 0, _epoch = 0, _chapter = 0;
  int _peakBytes = 0;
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
    return (lowRamDevice.value ? 24 : 48) * mib;
  }

  String get stats =>
      'bytes=$_bytes peakBytes=$_peakBytes budget=$budget entries=${_cache.length} '
      'active=$active queued=$pending decoded=$decoded hits=$hits cancelled=$cancelled';

  void moveTo(int chapter) {
    if (_chapter == chapter) return;
    _chapter = chapter;
    _pressure = false;
    _trim();
  }

  void _trim() {
    for (final key in _cache.keys.toList()) {
      final entry = _cache[key]!;
      if ((entry.chapter - _chapter).abs() > 1 || _bytes > budget) {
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
    for (final key in _cache.keys.toList()) {
      _drop(key);
    }
  }

  void pressure() {
    _pressure = true;
    clear();
    AppLog.i('comic-memory', 'pressure $stats');
  }

  void pause(bool value) {
    _paused = value;
    if (value) {
      clear();
    } else {
      _pump();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    lowRamDevice.removeListener(_trim);
    einkModeNotifier.removeListener(clear);
    clear();
    for (final job in [..._queue, ..._running]) {
      job.cancel();
    }
    _queue.clear();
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
    final job = _Job(provider, config, chapter, listener);
    _queue.add(job);
    scheduleMicrotask(_pump);
    return () {
      if (job.cancelled) return;
      if (_queue.remove(job) || _running.contains(job)) cancelled++;
      job.cancel();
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
      final stream = source = job.provider.loadImage(
        key,
        PaintingBinding.instance.instantiateImageCodecWithSize,
      );
      observer = ImageStreamListener(
        (info, _) {
          final size = info.sizeBytes;
          info.dispose();
          if (first.isCompleted) return;
          first.complete();
          decoded++;
          if (job.cancelled ||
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
        job.cancel();
        job.listener.onError?.call(e, s);
      }
    } finally {
      if (observer != null) source?.removeListener(observer);
      _running.remove(job);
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
  _Job(this.provider, this.config, this.chapter, this.listener);
  final ImageProvider<Object> provider;
  final ImageConfiguration config;
  final int chapter;
  final ImageStreamListener listener;
  ImageStreamCompleter? stream;
  bool cancelled = false;
  void attach(ImageStreamCompleter source) {
    if (cancelled) return;
    stream = source;
    source.addListener(listener);
  }

  void cancel() {
    cancelled = true;
    stream?.removeListener(listener);
    stream = null;
  }
}
