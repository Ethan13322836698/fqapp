import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../../models/media_item.dart';
import '../home/home_design.dart';
import '../home/home_sheet.dart';

/// 漫画目录弹层：走统一的 [showHomeSheet] / [HomeSheetFrame]。
///
/// 返回被点选的章节下标（关闭返回 null）。行是项目自己的设计（不是官方
/// 目录）：soft 底选中、勾选图标、左侧章节序号；墨水屏下选中行额外加一圈
/// 黑描边，避免 `soft` 变白后选中态消失。
Future<int?> showComicDirectorySheet({
  required BuildContext context,
  required List<Chapter> chapters,
  required int currentIndex,
}) => showHomeSheet<int>(
  context: context,
  title: '目录 · 共 ${chapters.length} 章',
  contentPadding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
  children: [
    SizedBox(
      height: _listHeight(context, chapters.length) + 64,
      child: _ComicDirectoryList(
        chapters: chapters,
        currentIndex: currentIndex,
      ),
    ),
  ],
);

double _listHeight(BuildContext context, int count) => math.min(
  count * _ComicDirectoryList.itemExtent,
  MediaQuery.sizeOf(context).height * 0.55,
);

class _ComicDirectoryList extends StatefulWidget {
  static const double itemExtent = 56.0;

  final List<Chapter> chapters;
  final int currentIndex;

  const _ComicDirectoryList({
    required this.chapters,
    required this.currentIndex,
  });

  @override
  State<_ComicDirectoryList> createState() => _ComicDirectoryListState();
}

class _ComicDirectoryListState extends State<_ComicDirectoryList> {
  late final _controller = ScrollController(
    initialScrollOffset: widget.currentIndex * _ComicDirectoryList.itemExtent,
  );
  final _search = TextEditingController();
  bool _reversed = false;
  late List<int> _indices = List.generate(widget.chapters.length, (i) => i);

  void _filter({bool locate = false}) {
    final query = _search.text.trim().toLowerCase();
    final indices = [
      for (var i = 0; i < widget.chapters.length; i++)
        if (query.isEmpty ||
            widget.chapters[i].title.toLowerCase().contains(query) ||
            query == '${i + 1}')
          i,
    ];
    setState(() => _indices = _reversed ? indices.reversed.toList() : indices);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final row = locate ? _indices.indexOf(widget.currentIndex) : 0;
      _controller.jumpTo(
        (row * _ComicDirectoryList.itemExtent).clamp(
          0.0,
          _controller.position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 0, 12),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: (_) => _filter(),
                decoration: InputDecoration(
                  hintText: '章节名或序号',
                  isDense: true,
                  filled: true,
                  fillColor: HomePalette.of(context).soft,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜索',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _search.clear();
                            _filter();
                          },
                        ),
                ),
              ),
            ),
            IconButton(
              tooltip: _reversed ? '正序' : '倒序',
              icon: Icon(
                _reversed
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
              ),
              onPressed: () {
                _reversed = !_reversed;
                _filter(locate: true);
              },
            ),
            IconButton(
              tooltip: '定位当前章',
              icon: const Icon(Icons.my_location_rounded),
              onPressed: () {
                _search.clear();
                _filter(locate: true);
              },
            ),
          ],
        ),
      ),
      Expanded(
        child: _indices.isEmpty
            ? const Center(child: Text('没有匹配的章节'))
            : ListView.builder(
                controller: _controller,
                itemExtent: _ComicDirectoryList.itemExtent,
                itemCount: _indices.length,
                itemBuilder: (context, row) {
                  final index = _indices[row];
                  return _ChapterRow(
                    chapter: widget.chapters[index],
                    index: index,
                    selected: index == widget.currentIndex,
                  );
                },
              ),
      ),
    ],
  );
}

class _ChapterRow extends StatelessWidget {
  final Chapter chapter;
  final int index;
  final bool selected;

  const _ChapterRow({
    required this.chapter,
    required this.index,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: HomePressable(
        onTap: () => Navigator.pop(context, index),
        semanticLabel: selected ? '${chapter.title}，当前章节' : chapter.title,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          key: selected ? const Key('comic-directory-current') : null,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? palette.soft : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            // 墨水屏 soft 也是白，光靠底色看不出选中；补一圈黑描边。
            border: selected && palette.eink
                ? Border.all(color: palette.line, width: 1)
                : null,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Text(
                  '${index + 1}',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: selected ? palette.accentText : palette.muted,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  chapter.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: palette.ink,
                  ),
                ),
              ),
              if (selected)
                Icon(LucideIcons.check, size: 18, color: palette.accentText),
            ],
          ),
        ),
      ),
    );
  }
}
