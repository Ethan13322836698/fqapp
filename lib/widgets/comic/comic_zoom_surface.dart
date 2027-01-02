import 'package:flutter/gestures.dart';
import 'comic_frame.dart';
import 'package:material_ui/material_ui.dart';

/// Keep only active contacts. A scale recognizer's one-finger pan threshold
/// would also claim off-axis motion before a strip or pager can start moving.
class _PinchRecognizer extends OneSequenceGestureRecognizer {
  final _contacts = <int, Offset>{};
  late bool Function() canPan;
  late void Function(Offset previous, Offset current, double ratio) onMove;
  late VoidCallback onFinish;
  bool _claimed = false;

  @override
  String get debugDescription => 'comic pinch';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    // Keep the original focal pair stable. A stray third contact must not
    // freeze it, replace a lifted finger or trigger a tap on the page.
    if (_contacts.length == 2) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
      stopTrackingPointer(event.pointer);
      return;
    }
    _contacts[event.pointer] = event.localPosition;
    if (_contacts.length >= 2) {
      _claimed = true;
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_contacts.containsKey(event.pointer)) return;
    if (event is PointerCancelEvent) {
      final claimed = _claimed;
      interrupt();
      if (claimed) onFinish();
      return;
    }
    if (event is PointerUpEvent) {
      final finish = _claimed && _contacts.length == 1;
      _remove(event.pointer);
      if (finish) onFinish();
      return;
    }
    if (event is! PointerMoveEvent) return;
    final previous = _contacts[event.pointer]!;
    final current = event.localPosition;
    _contacts[event.pointer] = current;
    if (_contacts.length == 1) {
      if (!canPan()) return;
      if (!_claimed) {
        _claimed = true;
        resolve(GestureDisposition.accepted);
      }
      onMove(previous, current, 1);
    } else if (_contacts.length == 2) {
      final other =
          _contacts[_contacts.keys.firstWhere((id) => id != event.pointer)]!;
      final distance = (previous - other).distance;
      onMove(
        (previous + other) / 2,
        (current + other) / 2,
        distance < 1 ? 1 : (current - other).distance / distance,
      );
    }
  }

  void _remove(int pointer) {
    if (_contacts.remove(pointer) == null) return;
    stopTrackingPointer(pointer);
    resolvePointer(pointer, GestureDisposition.rejected);
  }

  void interrupt() {
    for (final pointer in _contacts.keys.toList()) {
      _remove(pointer);
    }
  }

  @override
  void rejectGesture(int pointer) => _remove(pointer);

  @override
  void didStopTrackingLastPointer(int pointer) => _claimed = false;
}

class ComicZoomSurface extends StatefulWidget {
  const ComicZoomSurface({
    super.key,
    required this.child,
    required this.identity,
  });
  final Widget child;
  final Object identity;

  @override
  State<ComicZoomSurface> createState() => _ComicZoomSurfaceState();
}

class _ComicZoomSurfaceState extends State<ComicZoomSurface> {
  _PinchRecognizer? _recognizer;
  double _scale = 1;
  Offset _offset = Offset.zero;
  bool get _zoomed => _scale > 1;

  @override
  void didUpdateWidget(ComicZoomSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity) _reset();
  }

  void _reset() {
    _recognizer?.interrupt();
    _scale = 1;
    _offset = Offset.zero;
  }

  void _update(Offset previous, Offset current, double ratio) {
    final size = context.size!;
    final scale = (_scale * ratio).clamp(1.0, 4.0);
    final next = current - (previous - _offset) * (scale / _scale);
    setState(() {
      _scale = scale;
      _offset = Offset(
        next.dx.clamp(size.width * (1 - scale), 0.0),
        next.dy.clamp(size.height * (1 - scale), 0.0),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          _PinchRecognizer:
              GestureRecognizerFactoryWithHandlers<_PinchRecognizer>(
                _PinchRecognizer.new,
                (recognizer) {
                  _recognizer = recognizer
                    ..canPan = (() => _zoomed)
                    ..onMove = _update
                    ..onFinish = () {
                      if (_zoomed && _scale < 1.02) setState(_reset);
                    };
                },
              ),
        },
        child: ClipRect(
          child: Transform(
            key: const ValueKey('comic-inline-zoom'),
            transform: Matrix4.identity()
              ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
              ..scaleByDouble(_scale, _scale, 1, 1),
            child: IgnorePointer(
              ignoring: _zoomed,
              child: ComicZoomDetail(
                high: _scale > 1.15,
                transform: (_scale, _offset),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
      if (_zoomed)
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: IconButton.filledTonal(
              tooltip: '还原缩放',
              onPressed: () => setState(_reset),
              icon: const Icon(Icons.zoom_out_map_rounded),
            ),
          ),
        ),
    ],
  );
}
