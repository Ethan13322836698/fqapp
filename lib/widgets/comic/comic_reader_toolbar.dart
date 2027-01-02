import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../app_popup_menu.dart';
import '../home/home_design.dart';
import 'comic_chrome_button.dart';

/// 漫画阅读器顶栏（AppBar actions）：阅读模式、刷新、书架、目录和设置。
///
/// 与全局 chrome 同语言：Lucide 图标 + [ComicChromeButton]（内部走
/// HomePressable）。书架的图标与状态由调用方通过 [shelfAction] 注入，
/// 这样本组件不依赖 ShelfStore。
class ComicReaderToolbar extends StatefulWidget {
  const ComicReaderToolbar({
    super.key,
    required this.pagedMode,
    required this.enabled,
    required this.onReadingMode,
    required this.onReload,
    required this.onDownload,
    required this.shelfAction,
    required this.onDirectory,
    required this.onSettings,
  });

  final bool pagedMode;
  final bool enabled;
  final VoidCallback onReadingMode;
  final VoidCallback onReload;
  final VoidCallback? onDownload;
  final Widget shelfAction;
  final VoidCallback onDirectory;
  final VoidCallback onSettings;

  @override
  State<ComicReaderToolbar> createState() => _ComicReaderToolbarState();
}

class _ComicReaderToolbarState extends State<ComicReaderToolbar> {
  bool _menuOpen = false;

  Widget _more(BuildContext context) => AppPopupMenuButton<VoidCallback>(
    tooltip: '更多漫画操作',
    onOpenChanged: (open) {
      if (mounted) setState(() => _menuOpen = open);
    },
    enabled: widget.enabled,
    icon: const Icon(LucideIcons.ellipsis_vertical, size: 20),
    onSelected: (action) {
      if (widget.enabled) action();
    },
    itemBuilder: (_) => [
      PopupMenuItem(
        value: widget.onReload,
        child: const AppMenuLabel(LucideIcons.refresh_cw, '刷新章节'),
      ),
      if (widget.onDownload != null)
        PopupMenuItem(
          key: const ValueKey('comic_reader_download_button'),
          value: widget.onDownload,
          child: const AppMenuLabel(LucideIcons.download, '批量缓存章节'),
        ),
      PopupMenuItem(
        value: widget.onSettings,
        child: const AppMenuLabel(LucideIcons.settings, '阅读设置'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    // Six 44dp actions plus the back button leave no title on small phones.
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.viewPaddingOf(context).horizontal;
    final compact =
        _menuOpen ||
        width < 420 ||
        (HomePalette.of(context).builtInExpressive && width < 480);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ComicChromeButton(
            tooltip: '阅读模式',
            icon: widget.pagedMode
                ? LucideIcons.book_open
                : LucideIcons.gallery_vertical,
            onPressed: widget.enabled ? widget.onReadingMode : null,
          ),
          if (!compact)
            ComicChromeButton(
              tooltip: '刷新章节',
              icon: LucideIcons.refresh_cw,
              onPressed: widget.enabled ? widget.onReload : null,
            ),
          if (!compact && widget.onDownload != null)
            ComicChromeButton(
              key: const ValueKey('comic_reader_download_button'),
              tooltip: '批量缓存章节',
              icon: LucideIcons.download,
              onPressed: widget.enabled ? widget.onDownload : null,
            ),
          widget.shelfAction,
          ComicChromeButton(
            tooltip: '目录',
            icon: LucideIcons.list,
            onPressed: widget.onDirectory,
          ),
          if (compact)
            _more(context)
          else
            ComicChromeButton(
              tooltip: '阅读设置',
              icon: LucideIcons.settings,
              onPressed: widget.enabled ? widget.onSettings : null,
            ),
        ],
      ),
    );
  }
}
