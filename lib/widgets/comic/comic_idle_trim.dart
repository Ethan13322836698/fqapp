import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import '../../services/app_log.dart';

/// Linux software rendering can leave large free arenas resident after exit.
/// Only ask glibc to release unused pages, never purge shared Flutter caches.
final comicIdleTrim = ComicIdleTrim(_releasePages);

class ComicIdleTrim {
  ComicIdleTrim(this._release);
  final Future<void> Function() _release;
  final _clock = Stopwatch()..start();
  Timer? _timer;
  int _readers = 0;
  int _next = 0;
  bool _busy = false;

  void open() {
    _readers++;
    _timer?.cancel();
  }

  void close(int peakBytes) {
    _readers--;
    if (_readers != 0 ||
        !Platform.isLinux ||
        peakBytes < 16 * 1024 * 1024 ||
        _busy ||
        _clock.elapsedMilliseconds < _next) {
      return;
    }
    _timer = Timer(const Duration(seconds: 3), () async {
      _busy = true;
      _next = _clock.elapsedMilliseconds + 60000;
      try {
        await _release();
      } catch (_) {
        // Optional optimization, including on Linux without glibc.
        AppLog.d('comic-memory', 'idle trim unavailable');
      } finally {
        _busy = false;
      }
    });
  }
}

Future<void> _releasePages() async {
  final watch = Stopwatch()..start();
  final released = await Isolate.run(_trim);
  AppLog.d(
    'comic-memory',
    'idle trim result=$released ms=${watch.elapsedMilliseconds}',
  );
}

int _trim() {
  final libc = DynamicLibrary.process();
  if (!libc.providesSymbol('malloc_trim')) return -1;
  return libc.lookupFunction<Int32 Function(Size), int Function(int)>(
    'malloc_trim',
  )(0);
}
