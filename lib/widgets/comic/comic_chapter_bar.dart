import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../app_motion.dart';
import '../home/home_design.dart';
import 'comic_chrome_button.dart';

/// 漫画阅读器底栏：上一章 / 章节与页码 / 下一章。
///
/// 配色跟随 [HomePalette]（墨水屏白底黑字黑线），按钮走
/// [ComicChromeButton]；两条文案保持原来的 `第 X / Y 章` 与
/// `第 X / Y 页` 结构。
class ComicChapterBar extends StatelessWidget {
  const ComicChapterBar({
    super.key,
    this.floating = false,
    this.onDirectory,
    required this.chapterIndex,
    required this.chapterCount,
    required this.visiblePage,
    required this.pageCount,
    required this.onPrevious,
    required this.onNext,
  });

  final bool floating;
  final VoidCallback? onDirectory;
  final int chapterIndex;
  final int chapterCount;
  final int visiblePage;
  final int pageCount;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  String get _pageLabel =>
      pageCount == 0 ? '漫画阅读' : '第 ${visiblePage + 1} / $pageCount 页';

  Widget _progress(BuildContext context, HomePalette palette) {
    if (palette.eink || pageCount <= 0) return ColoredBox(color: palette.line);
    return ColoredBox(
      color: palette.line,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(chapterIndex),
        duration: AppMotion.enabled(context)
            ? const Duration(milliseconds: 170)
            : Duration.zero,
        curve: Curves.easeOutCubic,
        tween: Tween(end: ((visiblePage + 1) / pageCount).clamp(0.0, 1.0)),
        builder: (context, value, child) => FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: value,
          child: child,
        ),
        child: ColoredBox(
          key: const ValueKey('comic-page-progress'),
          color: MediaQuery.highContrastOf(context)
              ? palette.ink
              : palette.accentFill,
        ),
      ),
    );
  }

  Widget _position(BuildContext context, HomePalette palette) {
    final label = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '第 ${chapterIndex + 1} / $chapterCount 章',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            height: 1.2,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: palette.muted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          _pageLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            height: 1.2,
            fontFeatures: const [FontFeature.tabularFigures()],
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
      ],
    );
    if (onDirectory == null) return label;
    return Center(
      child: Semantics(
        button: true,
        hint: '打开章节目录',
        child: InkWell(
          key: const ValueKey('comic-chapter-shortcut'),
          onTap: onDirectory,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (MediaQuery.sizeOf(context).width >= 360) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.soft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          LucideIcons.list,
                          size: 17,
                          color: palette.accentText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Flexible(child: label),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Material(
      key: const Key('comic_chapter_bar'),
      color: floating ? Colors.transparent : palette.canvas,
      child: Stack(
        children: [
          // The old divider becomes a progress rule without taking space
          // from the page. The text below provides its accessible value.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: palette.eink ? .6 : 1.5,
            child: _progress(context, palette),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Row(
                children: [
                  ComicChromeButton(
                    tooltip: '上一章',
                    icon: LucideIcons.skip_back,
                    onPressed: onPrevious,
                  ),
                  Expanded(child: _position(context, palette)),
                  ComicChromeButton(
                    tooltip: '下一章',
                    icon: LucideIcons.skip_forward,
                    onPressed: onNext,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
