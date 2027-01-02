part of 'library_page.dart';

// Keep these in sync with ClassicShellDock's 56dp capsule, 8dp bottom gap,
// and the shared 24dp breathing room. RootShell only uses that dock outside
// Windows, where the standalone desktop shell has no bottom bar.
// The capsule shrank 64 → 56 for issue #478 (narrower top/bottom bars, more
// room for the shelf grid); the clearance shrinks with it so the empty state
// keeps the same breathing room above the dock.
const double _classicRootDockHeight = 56;
const double _classicRootDockBottomGap = 8;
const double _classicRootDockBreathingRoom = 24;

/// 一级 tab 行收起/展开的尺寸动画时长（issue #478 第二步）。比页面横滑的
/// 260ms 略短，避免收起动画与邻页入场抢节奏；墨水屏与系统减动效直接落位。
const Duration _classicTabRowCollapseDuration = Duration(milliseconds: 220);

/// Old three-layout presentation, sharing the current page's entries, actions
/// and edit state. No archive mode/density/3D preference participates here.
mixin _LibraryClassicViews on _LibraryClassicHeader {
  /// 一级 tab 行是否已收起（issue #478 第二步：下滑收起、上滑露出）。
  ///
  /// 只监听 **用户拖动**（[UserScrollNotification]）：`jumpTo`、布局变化
  /// 引起的 ScrollUpdate 都不会翻转它，因此收起后视口变高、宫格重排也不会
  /// 形成“收起→变高→又收起”的振荡。横轴通知（[TabSwipeArea] 翻页）天然
  /// 被滤掉，左右滑切 tab 不会把条子收起来。
  final ValueNotifier<bool> _tabRowCollapsed = ValueNotifier<bool>(false);

  /// 只跟随拖动方向（与底栏 `DockAutoHide` 同一状态机）：下滚收起、
  /// 上滚露出，回到列表顶部自然会走 forward 分支。
  ///
  /// 不用 `extentBefore` 做门槛：从顶部开始上推时，第一条
  /// [UserScrollNotification] 带回的 metrics 还是 offset 0（方向通知只在
  /// 方向变化时发），按位移判会永远收不起来。
  ///
  /// 墨水屏整层短路（同 `DockAutoHide.disabledProbe` 口径）：高度变动
  /// 意味着全屏重绘，局部刷新的残影代价比多露一行书封更大。
  bool _handleClassicUserScroll(UserScrollNotification notification) {
    if (einkModeNotifier.value) return false;
    if (notification.metrics.axis == Axis.horizontal) return false;
    switch (notification.direction) {
      case ScrollDirection.reverse:
        _tabRowCollapsed.value = true;
      case ScrollDirection.forward:
        _tabRowCollapsed.value = false;
      case ScrollDirection.idle:
        break;
    }
    return false;
  }

  /// 切 tab 是“回到入口”的明确动作，收起状态下用户看不到标签，
  /// 所以与底栏的 reveal 同约定：换页必定把条子带回来。
  @override
  void _selectTab(int tab) {
    _tabRowCollapsed.value = false;
    super._selectTab(tab);
  }

  @override
  void dispose() {
    for (final controller in _gridControllers.values) {
      controller.dispose();
    }
    _tabRowCollapsed.dispose();
    super.dispose();
  }

  /// 可收起的一级 tab 槽位：收起时高度归零（不是只平移），真正把 40dp
  /// 还给宫格。`ClipRect` 保证收起过程中标签不会被画到状态栏区域；
  /// 墨水屏与系统「减弱动态效果」直接落位，不跑 220ms 的尺寸动画。
  /// 同时监听 [einkModeNotifier]：切到墨水屏立即展开（抽屉里的旧状态
  /// 不能残留成一条 0 高的条子）。
  Widget _classicTabRowSlot(HomePalette palette) => AnimatedBuilder(
    animation: Listenable.merge([_tabRowCollapsed, einkModeNotifier]),
    builder: (context, _) {
      final collapsed = _tabRowCollapsed.value && !einkModeNotifier.value;
      final duration =
          MediaQuery.disableAnimationsOf(context) || einkModeNotifier.value
          ? Duration.zero
          : _classicTabRowCollapseDuration;
      final content = collapsed
          ? const SizedBox(width: double.infinity, height: 0)
          // The sliding underline needs the measured tab centres, which only
          // exist after the layout.
          : Builder(
              builder: (context) {
                _scheduleClassicMeasure();
                return _classicTabRow(palette);
              },
            );
      return ClipRect(
        key: const Key('classic-tab-row-slot'),
        // 零时长不进 AnimatedSize：RenderAnimatedSize 在 duration 为 0 时
        // 会在自己的 performLayout 里把控制器瞬完并 markNeedsLayout，
        // 触发“re-dirty itself while being laid out”。减动效/墨水屏直接
        // 换子树，本来就是想要的结果。
        child: duration == Duration.zero
            ? content
            : AnimatedSize(
                duration: duration,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: content,
              ),
      );
    },
  );

  bool _showShelfMenu(int tab) =>
      tab == 0 &&
      !_editing &&
      !_shelfSearchOpen &&
      !_importingBook &&
      HomePalette.of(context).builtInExpressive &&
      MediaQuery.viewInsetsOf(context).bottom == 0;

  double _listClearance(int tab) {
    final base = _classicContentBottomInset(context);
    return base + (_showShelfMenu(tab) ? 72 : 0);
  }

  Widget _shelfQuickMenu() {
    const key = Key('shelf-quick-menu');
    const label = '书架快捷操作';
    final items = [
      M3EFabMenuItem(
        icon: const Icon(LucideIcons.folder),
        label: '分类与分组',
        onPressed: _openCategorySheet,
      ),
      M3EFabMenuItem(
        icon: const Icon(LucideIcons.search),
        label: '书城搜索',
        onPressed: _openSearch,
      ),
      M3EFabMenuItem(
        icon: const Icon(LucideIcons.book_plus),
        label: '导入图书',
        onPressed: _importLocalBook,
      ),
    ];
    // The spring-based FAB has no instantaneous mode. Keep the same actions.
    if (!expressiveMotionEnabled(context)) {
      final scheme = Theme.of(context).colorScheme;
      return AppPopupMenuButton<M3EFabMenuItem>(
        key: key,
        tooltip: label,
        onSelected: (item) => item.onPressed?.call(),
        itemBuilder: (_) => [
          for (final item in items)
            PopupMenuItem(
              value: item,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  item.icon,
                  const SizedBox(width: 12),
                  Flexible(child: Text(item.label)),
                ],
              ),
            ),
        ],
        child: Material(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox.square(
            dimension: 56,
            child: Icon(LucideIcons.plus, color: scheme.onPrimaryContainer),
          ),
        ),
      );
    }
    return Tooltip(
      message: label,
      child: M3EFabMenu(
        key: key,
        size: M3EFabSize.regular,
        icon: const Icon(LucideIcons.plus),
        items: items,
      ),
    );
  }

  Widget _classicPage(BuildContext context) {
    final palette = HomePalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      floatingActionButton: _showShelfMenu(_tab)
          ? Padding(
              padding: EdgeInsets.only(
                bottom: isWindowsDesktop || TabletLayout.activeOf(context)
                    ? 0
                    : _classicRootDockHeight +
                          _classicRootDockBottomGap +
                          ShellDockSpacing.of(context),
              ),
              child: _shelfQuickMenu(),
            )
          : null,
      body: ThemeBackdrop(
        child: SafeArea(
          bottom: false,
          child: NotificationListener<UserScrollNotification>(
            onNotification: _handleClassicUserScroll,
            child: Column(
              children: [
                if (_editing)
                  _classicEditBar(palette)
                else
                  _classicTabRowSlot(palette),
                Expanded(
                  child: TabSwipeArea.pages(
                    index: _tab,
                    count: _tabTitles.length,
                    onSelect: _selectTab,
                    onProgress: (value) {
                      if (_tabProgress.value != value) {
                        _tabProgress.value = value;
                      }
                    },
                    enabled: !_editing,
                    pageBuilder: (context, target) =>
                        _classicTabBody(context, target),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _editing ? _editBottomBar(palette) : null,
    );
  }

  /// 工具栏与内容作为同一张邻页滑动，切历史时不再改变滑动视口高度。
  Widget _classicTabBody(BuildContext context, int tab) {
    if (tab == _cachedTabIndex) return _cachedView();
    final palette = HomePalette.of(context);
    return Column(
      children: [
        if (!_editing && tab != 1) _classicToolbar(palette, tab),
        if (tab == 0 && !_editing) _legadoUpdateStrip(),
        if (_insideFolderForTab(tab) && !_editing)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _folderBackButton(
              showName: _classicHeaderStyle == ClassicShelfHeaderStyle.pills,
            ),
          ),
        if (_showClassicFilterStatus(tab))
          _classicFilterStatus(
            palette,
            tab,
            onExpand: !_editing && tab == 0 ? _toggleClassicFilterPanel : null,
          ),
        if (tab != 1 &&
            ShelfViewStore.instance.state.source == ShelfSourceFilter.cached)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShelfTokens.screenPadding,
            ),
            child: _cacheStatus(),
          ),
        Expanded(
          child: AppRefreshIndicator(
            onRefresh: () => _refreshUpdates(force: true),
            child: EinkScrollArea(
              bottomInset: ShellDockSpacing.scrollPaddingOf(context),
              child: _classicContent(context, tab),
            ),
          ),
        ),
      ],
    );
  }

  Widget _classicContent(BuildContext context, int tab) {
    final entries = _contentForTab(tab).cells;
    if (entries.isEmpty) {
      // Shrink the scroll viewport itself so its clipped content cannot paint
      // behind the root dock. The inner sliver remains scrollable for large
      // text and keeps pull-to-refresh working when filters hide every entry.
      return Padding(
        padding: EdgeInsets.only(bottom: _classicEmptyBottomClearance),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: _classicEmptyState(tab),
            ),
          ],
        ),
      );
    }
    // All three old-style tabs share this independent three-layout choice.
    // The archive's fixed history list and four-mode setting are untouched.
    final layout = _classicLayout.value;
    return switch (layout) {
      BookshelfLayout.grid => _classicGrid(entries, tab),
      BookshelfLayout.doubleColumn => _classicDoubleGrid(entries, tab),
      BookshelfLayout.list => _classicList(entries, tab),
    };
  }

  bool _showClassicFilterStatus(int tab) =>
      !_classicFilterPanelOpen(tab) && _classicHasFiltersForTab(tab);

  /// 空态锚点补偿用的动态头部总高：筛选状态栏定高（行内文字已钳制
  /// 1.3 倍内，定高恒成立）；缓存扫描行只在扫描未完成时占高（完成后
  /// 是 SizedBox.shrink），高度随 textScaler 与实际渲染同源计算。
  double _classicDynamicHeaderHeight(int tab) {
    var height = 0.0;
    if (_showClassicFilterStatus(tab)) height += ShelfTokens.filterStatusHeight;
    if (tab != 1 &&
        ShelfViewStore.instance.state.source == ShelfSourceFilter.cached &&
        !_cacheScanComplete) {
      height += shelfCacheStatusHeight(context);
    }
    return height;
  }

  Widget _classicEmptyState(int tab) {
    final headerHeight = _classicDynamicHeaderHeight(tab);
    final category = tab == 0 ? _categoryForTab(tab) : ShelfCategory.all;
    // A selected group is empty only when no shelf entry belongs to it at all.
    // Other active filters must keep the generic "没有符合筛选" copy: the
    // group itself still has books, they are just hidden by source/reading.
    final groupEmpty =
        tab == 0 &&
        category != ShelfCategory.all &&
        !_shelf.any(
          (entry) => ShelfGroupStore.instance.matchesKey(
            entry.contentKey,
            entry.author,
            category,
          ),
        );
    if (tab == 0 && _shelf.isEmpty && !groupEmpty) {
      return _ClassicEmptyNotice(
        icon: LucideIcons.book_open,
        title: '书架暂无书籍',
        message: '去书城发现海量故事，随时随地畅读',
        actionLabel: '去书城找书',
        actionKey: const Key('shelf-browse-button'),
        onAction: widget.onBrowse,
        onCachedBooks: _openCachedBooks,
        headerHeight: headerHeight,
      );
    }
    if (tab == 2 &&
        (_collection.isEmpty ||
            (_activeFiltersForTab(tab) == 0 &&
                _categoryForTab(tab) == ShelfCategory.all))) {
      return _ClassicEmptyNotice(
        icon: LucideIcons.clapperboard,
        title: switch (_collectionFilter) {
          'video' => '暂无短剧',
          'manju' => '暂无漫剧',
          _ => '暂无收藏内容',
        },
        actionLabel: widget.onFindDrama == null
            ? null
            : _collectionFilter == 'manju'
            ? '找漫剧'
            : '找短剧',
        actionKey: const Key('collection-find-drama-button'),
        onAction: widget.onFindDrama,
        headerHeight: headerHeight,
      );
    }
    final filtered = _classicHasFiltersForTab(tab);
    final groupEmptyTitle = groupEmpty
        ? '「${ShelfGroupStore.instance.nameOf(category)}」暂无书籍'
        : null;
    return _ClassicEmptyNotice(
      icon: LucideIcons.search_x,
      title:
          groupEmptyTitle ??
          (!filtered
              ? '未找到相关内容'
              : switch (tab) {
                  0 => '没有符合筛选的书籍',
                  2 => '没有符合筛选的收藏',
                  _ => '没有符合筛选的记录',
                }),
      // Both the expanded panel and the summary have a reset control.
      headerHeight: headerHeight,
    );
  }

  /// extendBody 把底栏实际高度写入 padding，并扣掉 viewPadding 的安全区。
  /// 独立页面则从系统安全区和自定义底栏间距计算，取较大值避免重复留白。
  double _classicDockExtraInset(BuildContext context) {
    final measured =
        MediaQuery.paddingOf(context).bottom -
        _classicRootDockHeight -
        _classicRootDockBottomGap;
    // The root body has the actual height even for a non-floating theme.
    if (context.dependOnInheritedWidgetOfExactType<ShellDockSpacing>() !=
        null) {
      return measured;
    }
    final fallback =
        MediaQuery.viewPaddingOf(context).bottom + ShellDockSpacing.of(context);
    return measured > fallback ? measured : fallback;
  }

  final _gridControllers = <(int, BookshelfLayout), ShelfGridController>{};
  final _expandedHeights = <int, (Record, double)>{};

  // Keep the smallest (header expanded) viewport across the header animation.
  // A resize, font change or toolbar change starts a new measurement.
  double _cardHeightBudget(
    BuildContext context,
    BoxConstraints bounds,
    int tab,
    double bottom,
  ) {
    final key = (
      MediaQuery.sizeOf(context),
      bounds.maxWidth,
      MediaQuery.textScalerOf(context),
      _classicHeaderStyle,
      _classicDynamicHeaderHeight(tab),
      _editing,
      bottom,
    );
    final available = bounds.maxHeight - bottom - ShelfTokens.spaceXS;
    final old = _expandedHeights[tab];
    if (old != null && old.$1 == key && old.$2 <= available) return old.$2;
    _expandedHeights[tab] = (key, available);
    return available;
  }

  ShelfGridController _gridController(
    int tab,
    BookshelfLayout layout,
    List<Object> entries,
    int columns,
    double stride,
  ) {
    final controller = _gridControllers.putIfAbsent((
      tab,
      layout,
    ), ShelfGridController.new);
    return controller.configure(
      columns: columns,
      stride: stride,
      count: entries.length,
      keyAt: (index) {
        final entry = entries[index];
        return entry is _ShelfEntry ? entry.selectionKey : entry;
      },
    );
  }

  double _classicContentBottomInset(BuildContext context) {
    // The non-extended inner Scaffold already excludes the editing toolbar.
    if (_editing) return 16;
    if (isWindowsDesktop || TabletLayout.activeOf(context)) {
      return MediaQuery.paddingOf(context).bottom + 24;
    }
    return ShelfTokens.contentBottomInset + _classicDockExtraInset(context);
  }

  /// The classic root shell has a 56dp dock plus an 8dp gap and safe-area inset.
  /// Only Windows uses the standalone desktop tabs without [ShellDock]; other
  /// platforms retain the root dock. Edit mode also has its own bottom bar.
  double get _classicEmptyBottomClearance {
    if (_editing || TabletLayout.activeOf(context)) return 0;
    final hasRootDock =
        kIsWeb || defaultTargetPlatform != TargetPlatform.windows;
    if (!hasRootDock) return 0;
    return _classicRootDockHeight +
        _classicRootDockBottomGap +
        _classicRootDockBreathingRoom +
        _classicDockExtraInset(context);
  }

  Widget _classicGrid(List<_ShelfCell> entries, int tab) {
    final unread = tab == 0 && ShelfViewStore.instance.state.showUnreadCount;
    // Capture one delegate per parent build. The collapsing header changes
    // only the viewport height, which the GridView handles during layout.
    Record? previous;
    Widget? grid;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = shelfGridColumnCount(context, constraints.maxWidth);
        final bottom = _listClearance(tab);
        final width = shelfGridCellWidth(
          constraints.maxWidth,
          columns: columns,
        );
        final textHeight = shelfGridTextHeight(context, !unread);
        final budget = _cardHeightBudget(context, constraints, tab, bottom);
        final coverWidth = ((budget - textHeight) / ShelfTokens.gridCoverRatio)
            .clamp(width.clamp(0.0, 64.0), width);
        final height = coverWidth * ShelfTokens.gridCoverRatio + textHeight;
        final gap = shelfWideLayout(context)
            ? ShelfTokens.gridSpacing
            : ShelfTokens.gridRunSpacing;
        final key = (constraints.maxWidth, columns, bottom, height, gap);
        if (previous == key) return grid!;
        previous = key;
        return grid = GridView.builder(
          controller: _gridController(
            tab,
            BookshelfLayout.grid,
            entries,
            columns,
            height + gap,
          ),
          physics: const AlwaysScrollableScrollPhysics(),
          key: PageStorageKey(_folderScrollKey('classic-shelf-grid-$tab', tab)),
          padding: EdgeInsets.fromLTRB(
            ShelfTokens.screenPadding,
            ShelfTokens.spaceXS,
            ShelfTokens.screenPadding,
            bottom,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: ShelfTokens.gridSpacing,
            mainAxisSpacing: gap,
            mainAxisExtent: height,
          ),
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            if (entry is _ShelfFolder) {
              return _folderTile(entry, _FolderLayout.grid);
            }
            entry as _ShelfEntry;
            return BookshelfGridCard(
              key: ValueKey('shelf-grid-${entry.selectionKey}'),
              item: entry.item,
              coverAction: tab == 0
                  ? _itemActionButton(entry, onCover: true)
                  : null,
              badgeText: unread ? null : entry.badgeText,
              coverBadge: unread ? _unreadBadge(entry) : null,
              infoText: unread ? null : entry.infoText,
              editing: _editing,
              selected: _selected.contains(entry.selectionKey),
              pinned: entry.pinned,
              onTap: () => _tap(entry),
              onLongPress: () => _longPress(entry),
            );
          },
        );
      },
    );
  }

  Widget _classicDoubleGrid(List<_ShelfCell> entries, int tab) => LayoutBuilder(
    builder: (context, constraints) {
      final unread = tab == 0 && ShelfViewStore.instance.state.showUnreadCount;
      final bottom = _listClearance(tab);
      final available = _cardHeightBudget(context, constraints, tab, bottom);
      final layout = shelfDoubleLayout(
        context,
        constraints.maxWidth,
        available,
      );
      return GridView.builder(
        controller: _gridController(
          tab,
          BookshelfLayout.doubleColumn,
          entries,
          layout.columns,
          layout.height + ShelfTokens.gridSpacing,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        key: PageStorageKey(_folderScrollKey('classic-shelf-double-$tab', tab)),
        padding: EdgeInsets.fromLTRB(
          ShelfTokens.screenPadding,
          ShelfTokens.spaceXS,
          ShelfTokens.screenPadding,
          bottom,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: layout.columns,
          crossAxisSpacing: ShelfTokens.gridSpacing,
          mainAxisSpacing: ShelfTokens.gridSpacing,
          mainAxisExtent: layout.height,
        ),
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          if (entry is _ShelfFolder) {
            return _folderTile(
              entry,
              layout.horizontal
                  ? _FolderLayout.horizontal
                  : _FolderLayout.doubleColumn,
            );
          }
          entry as _ShelfEntry;
          return BookshelfDoubleCard(
            horizontal: layout.horizontal,
            key: ValueKey('shelf-double-${entry.selectionKey}'),
            item: entry.item,
            coverAction: tab == 0
                ? _itemActionButton(entry, onCover: true)
                : null,
            badgeText: unread ? null : entry.badgeText,
            coverBadge: unread ? _unreadBadge(entry) : null,
            subtitleText: entry.subtitleText,
            editing: _editing,
            selected: _selected.contains(entry.selectionKey),
            pinned: entry.pinned,
            onTap: () => _tap(entry),
            onLongPress: () => _longPress(entry),
          );
        },
      );
    },
  );

  Widget _classicList(List<_ShelfCell> entries, int tab) {
    final palette = HomePalette.of(context);
    final separatedCards =
        palette.isMinimal || palette.isExpressive || palette.isMiuix;
    // historySnapshot is ordered by descending milliseconds; preserve its order
    // and insert a heading only where the local calendar day changes.
    final history = palette.builtInExpressive && tab == 1;
    late final today = DateUtils.dateOnly(DateTime.now());
    late final yesterday = DateUtils.addDaysToDate(today, -1);
    String dayLabel(_ShelfEntry row) {
      final time = row.readTime;
      if (time == null || time <= 0 || time > 8640000000000000) return '更早';
      final day = DateTime.fromMillisecondsSinceEpoch(time);
      if (DateUtils.isSameDay(day, today)) return '今天';
      if (DateUtils.isSameDay(day, yesterday)) return '昨天';
      return '${day.year == today.year ? '' : '${day.year}年'}${day.month}月${day.day}日';
    }

    final list = ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      key: PageStorageKey(_folderScrollKey('classic-shelf-list-$tab', tab)),
      padding: EdgeInsets.only(
        left: separatedCards || isWindowsDesktop ? 16 : 0,
        right: separatedCards || isWindowsDesktop ? 16 : 0,
        top: separatedCards ? 8 : ShelfTokens.spaceXS,
        bottom: _listClearance(tab),
      ),
      itemCount: entries.length,
      separatorBuilder: (context, index) => separatedCards
          ? const SizedBox(height: 8)
          : Divider(height: .5, thickness: .5, color: palette.line),
      itemBuilder: (context, index) {
        final entry = entries[index];
        if (entry is _ShelfFolder) {
          return _folderTile(entry, _FolderLayout.list);
        }
        entry as _ShelfEntry;
        final card = BookshelfListCard(
          key: ValueKey('shelf-list-${entry.selectionKey}'),
          item: entry.item,
          progressText: entry.readingText,
          metaText:
              palette.builtInExpressive &&
                  tab == 2 &&
                  entry.item.author.trim().isNotEmpty
              ? '${bookshelfKindLabel(entry.item.kind)} · ${entry.metaText}'
              : entry.metaText,
          progress: entry.progress,
          editing: _editing,
          selected: _selected.contains(entry.selectionKey),
          pinned: entry.pinned,
          trailing: _itemActionButton(entry),
          onTap: () => _tap(entry),
          onLongPress: () => _longPress(entry),
        );
        if (!separatedCards) return card;
        final slide = ExpressiveSlide(
          key: ValueKey('slide-$tab-${entry.selectionKey}'),
          inPager: true,
          enabled: !_editing && _tab == tab,
          destructiveLast: true,
          commands: tab == 1
              ? [
                  (
                    label: '删除',
                    icon: LucideIcons.trash,
                    run: () => _deleteHistoryEntries([entry]),
                  ),
                ]
              : [
                  (
                    label: entry.pinned ? '取消置顶' : '置顶',
                    icon: entry.pinned ? LucideIcons.pin_off : LucideIcons.pin,
                    run: () => _togglePinSingle(entry),
                  ),
                  (
                    label: '分类',
                    icon: LucideIcons.folder,
                    run: () => _moveSingleToCategory(entry),
                  ),
                  (
                    label: '移出',
                    icon: LucideIcons.trash,
                    run: () => _removeSingleFromShelf(entry),
                  ),
                ],
          child: Material(
            color: palette.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                palette.custom != null || palette.isExpressive
                    ? HomePalette.panelRadiusOf(context)
                    : 16,
              ),
              side: palette.isExpressive && !palette.eink
                  ? BorderSide.none
                  : BorderSide(
                      color: palette.line,
                      width: palette.eink ? 1 : 0.6,
                    ),
            ),
            child: card,
          ),
        );
        if (!history) return slide;
        final label = dayLabel(entry);
        final previous = index > 0 ? entries[index - 1] : null;
        if (previous is _ShelfEntry && dayLabel(previous) == label) {
          return slide;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(4, index == 0 ? 0 : 8, 4, 8),
              child: Semantics(
                header: true,
                child: Text(
                  label,
                  style: TextStyle(
                    color: palette.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
            slide,
          ],
        );
      },
    );
    if (!isWindowsDesktop && !TabletLayout.activeOf(context)) return list;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: list,
      ),
    );
  }
}
