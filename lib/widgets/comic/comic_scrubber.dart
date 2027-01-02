import 'dart:async';

import 'package:material_3_expressive/material_3_expressive.dart'
    show M3ESlider;
import 'package:material_ui/material_ui.dart';

import '../../models/chapter_media.dart';
import 'comic_image_tile.dart';
import 'comic_decode_pool.dart';
import 'comic_frame.dart';

/// Preview without moving the viewport or writing reading history until release.
class ComicScrubber extends StatefulWidget {
  const ComicScrubber({
    super.key,
    required this.pages,
    required this.start,
    required this.count,
    required this.page,
    required this.onSeek,
    this.providerFactory,
    this.pool,
  });
  final List<ComicImage> pages;
  final ComicDecodePool? pool;
  final int start, count, page;
  final ValueChanged<int> onSeek;
  final ImageProvider<Object> Function(ComicImage)? providerFactory;

  @override
  State<ComicScrubber> createState() => _ComicScrubberState();
}

class _ComicScrubberState extends State<ComicScrubber> {
  int? _draft;
  // M3ESlider ends its tap recognizer when the drag wins the arena.
  // Only a real release (or a keyboard interaction) should move the page.
  bool _pointerDown = false;
  Timer? _delay;
  ImageProvider<Object>? _thumb;

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  void _preview(double value) {
    final index = value.round();
    if (index == _draft) return;
    _delay?.cancel();
    setState(() {
      _draft = index;
      _thumb = null;
    });
    // Don't request every intervening page during a fast scrub.
    _delay = Timer(const Duration(milliseconds: 110), () {
      final image = widget.pages[widget.start + index];
      setState(
        () => _thumb =
            widget.providerFactory?.call(image) ?? comicPreviewProvider(image),
      );
    });
  }

  void _finish({bool cancel = false}) {
    _delay?.cancel();
    final page = _draft;
    if (page == null) return;
    setState(() {
      _draft = null;
      _thumb = null;
    });
    if (!cancel) widget.onSeek(widget.start + page);
  }

  @override
  Widget build(BuildContext context) {
    final page = _draft ?? widget.page;
    final canIncrease = page < widget.count - 1;
    final canDecrease = page > 0;
    String describe(int index) => '第 ${index + 1} 页';
    final colors = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Semantics(
            key: const Key('comic-scrub'),
            container: true,
            excludeSemantics: true,
            slider: true,
            label: '漫画页码',
            value: describe(page),
            increasedValue: canIncrease ? describe(page + 1) : null,
            decreasedValue: canDecrease ? describe(page - 1) : null,
            onIncrease: canIncrease
                ? () => widget.onSeek(widget.start + page + 1)
                : null,
            onDecrease: canDecrease
                ? () => widget.onSeek(widget.start + page - 1)
                : null,
            child: Listener(
              onPointerDown: (_) => _pointerDown = true,
              onPointerUp: (_) {
                _pointerDown = false;
                _finish();
              },
              onPointerCancel: (_) {
                _pointerDown = false;
                _finish(cancel: true);
              },
              child: M3ESlider(
                value: page.toDouble(),
                min: 0,
                max: widget.count - 1.0,
                divisions: widget.count - 1,
                semanticFormatterCallback: (v) => describe(v.round()),
                onChanged: _preview,
                onChangeEnd: (_) {
                  if (!_pointerDown) _finish();
                },
              ),
            ),
          ),
        ),
        if (_draft != null)
          Positioned(
            bottom: 50,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Material(
                  key: const Key('comic-preview'),
                  elevation: 4,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  color: colors.secondaryContainer,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 92,
                        height: 112,
                        child: _thumb == null
                            ? const Icon(Icons.photo_outlined)
                            : widget.pool != null &&
                                  widget.providerFactory == null
                            ? ComicFrame(
                                key: ValueKey(_draft),
                                pool: widget.pool!,
                                provider: _thumb!,
                                chapter: 0,
                                placeholder: const Icon(Icons.photo_outlined),
                                error: (_) =>
                                    const Icon(Icons.broken_image_outlined),
                              )
                            : Image(
                                image: _thumb!,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) =>
                                    const Icon(Icons.broken_image_outlined),
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(
                          '第 ${page + 1} 页',
                          style: TextStyle(color: colors.onSecondaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
