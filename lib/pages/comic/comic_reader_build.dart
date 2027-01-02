part of '../comic_reader_page.dart';

/// 漫画阅读器的 scaffold / 顶栏 / 底栏与空错态。
///
/// 顶栏与底栏的按钮本身在 `widgets/comic/`，这里只负责把状态接上。
extension _ComicReaderBuild on _ComicReaderPageState {
  Widget _buildSurface(BuildContext context) {
    final empty = widget.chapters.isEmpty;
    final palette = HomePalette.of(context);
    final span = _spans.isEmpty ? null : _spanAt(_visiblePage);
    final focus = _focus && span != null && !_loading && _error == null;
    final hidden = focus && !_menuVisible;
    final paper = palette.eink || span == null
        ? palette.canvas
        : switch (_paper) {
            'light' => Colors.white,
            'dark' => const Color(0xFF111214),
            _ => palette.canvas,
          };
    final header = AppBar(
      primary: !focus,
      titleSpacing: MediaQuery.sizeOf(context).width < 420 ? 8 : null,
      backgroundColor: focus ? Colors.transparent : palette.canvas,
      foregroundColor: palette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      leading: const HomeBackButton(),
      title: Text(
        empty ? widget.title : _chapter.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: palette.ink),
      ),
      actions: empty
          ? null
          : [
              ComicReaderToolbar(
                pagedMode: _pagedMode,
                enabled: !_loading,
                onReadingMode: () => unawaited(_showModePicker()),
                onReload: _reloadChapter,
                onDownload: widget.pluginMedia != null
                    ? null
                    : () => unawaited(
                        ComicDownloadSheet.show(
                          context,
                          item: _shelfEntry,
                          chapters: widget.chapters,
                          currentIndex: _chapterIndex,
                          downloads: widget.downloads,
                        ),
                      ),
                onDirectory: _showDirectory,
                onSettings: () => unawaited(_showReadingSettings()),
                shelfAction: ValueListenableBuilder<int>(
                  valueListenable: ShelfStore.instance.listenable,
                  builder: (context, _, _) {
                    final inShelfNow = inShelf(_shelfEntry);
                    return ComicChromeButton(
                      key: const Key('comic_reader_shelf_button'),
                      tooltip: inShelfNow ? '已在书架' : '加入书架',
                      icon: inShelfNow
                          ? LucideIcons.bookmark_check
                          : LucideIcons.bookmark_plus,
                      onPressed: () =>
                          unawaited(toggleShelf(context, _shelfEntry)),
                    );
                  },
                ),
              ),
            ],
    );
    final footer = empty || hidden
        ? null
        : ColoredBox(
            color: focus ? Colors.transparent : palette.canvas,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (span != null &&
                    span.length > 1 &&
                    (expressiveInteractions(context) ||
                        (focus && !palette.eink)))
                  SafeArea(
                    top: false,
                    bottom: false,
                    child: ComicScrubber(
                      key: ValueKey((
                        _loadGeneration,
                        span.start,
                        _readingMode,
                      )),
                      pages: _images,
                      pool: _previews,
                      start: span.start,
                      count: span.length,
                      page: _visiblePage - span.start,
                      providerFactory: widget.imageProviderFactory,
                      onSeek: _seekComicPage,
                    ),
                  ),
                ComicChapterBar(
                  onDirectory: _showDirectory,
                  floating: focus,
                  chapterIndex: _chapterIndex,
                  chapterCount: widget.chapters.length,
                  visiblePage: span == null ? 0 : _visiblePage - span.start,
                  pageCount: span?.length ?? 0,
                  onPrevious: _chapterIndex == 0
                      ? null
                      : () => _changeChapter(_chapterIndex - 1),
                  onNext: _chapterIndex + 1 >= widget.chapters.length
                      ? null
                      : () => _changeChapter(_chapterIndex + 1),
                ),
              ],
            ),
          );
    return Scaffold(
      backgroundColor: paper,
      appBar: focus ? null : header,
      bottomNavigationBar: focus ? null : footer,
      body: SafeArea(
        top: focus,
        bottom: focus,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              excludeFromSemantics: true,
              onTap: focus ? _toggleComicMenu : null,
              child: _buildBody(palette, empty),
            ),
            if (focus && !hidden) ...[
              Positioned(
                top: 8,
                left: 10,
                right: 10,
                child: ComicFloatingPanel(
                  key: const ValueKey('comic-floating-header'),
                  child: SizedBox(height: kToolbarHeight, child: header),
                ),
              ),
              if (footer != null)
                Positioned(
                  bottom: 10,
                  left: 10,
                  right: 10,
                  child: ComicFloatingPanel(
                    key: const ValueKey('comic-floating-footer'),
                    child: footer,
                  ),
                ),
            ],
            if (hidden && _showStatus)
              PositionedDirectional(
                bottom: 12,
                end: 12,
                start: 12,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ComicStatusCapsule(
                    page: _visiblePage - span.start + 1,
                    count: span.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _seekComicPage(int page) {
    if (_restoring || page >= _images.length) return;
    if (_pagedMode) {
      final controller = _pageController;
      if (controller != null && controller.hasClients) {
        final turns = _turns;
        if (turns != null) {
          _stripAnchor = null;
          _setState(() => _visiblePage = page);
        }
        controller.jumpToPage(turns?.turnOf(page) ?? page);
        if (turns != null) _onPageChanged(turns.turnOf(page));
      }
    } else if (_scroll.hasClients && _layout != null) {
      final offset = _layout!.offsetForPosition(page.toDouble());
      _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
    }
  }

  Future<void> _showModePicker({bool asDefault = false}) async {
    final selected = asDefault ? _defaultMode : _comicMode;
    final picked = await showHomeSheet<ComicReadingMode>(
      context: context,
      title: asDefault ? '默认阅读模式' : '本漫画阅读模式',
      children: [
        for (final mode in ComicReadingMode.values)
          if (!asDefault || mode != ComicReadingMode.inherit)
            Builder(
              builder: (context) => ListTile(
                title: Text(mode.label),
                subtitle: mode == ComicReadingMode.inherit
                    ? Text('跟随全局设置：${_defaultMode.label}')
                    : null,
                selected: mode == selected,
                trailing: mode == selected
                    ? const Icon(LucideIcons.check)
                    : null,
                onTap: () => Navigator.of(context).pop(mode),
              ),
            ),
      ],
    );
    if (mounted && picked != null && picked != selected) {
      _changeReadingMode(picked, asDefault: asDefault);
    }
  }

  void _toggleComicMenu() => _setState(() => _menuVisible = !_menuVisible);

  Map<String, Object> get _displaySnapshot => {
    _ComicReaderPageState._focusKey: _focus,
    _ComicReaderPageState._statusKey: _showStatus,
    _ComicReaderPageState._paperKey: _paper,
    _ComicReaderPageState._dualKey: _autoDual,
    _ComicReaderPageState._smartKey: _smartSpreads,
    _ComicReaderPageState._trimKey: _trimBorders,
    _ComicReaderPageState._qualityKey: _quality,
    _ComicReaderPageState._continuousKey: _continuous,
    _ComicReaderPageState._preloadKey: _preload,
  };

  void _readDisplay({required bool initial}) {
    final prefs = _display!;
    final quality = prefs.get(_ComicReaderPageState._qualityKey);
    _quality = quality is int && const {50, 75, 100}.contains(quality)
        ? quality
        : 100;
    _layoutRevision++;
    _trimBorders = prefs.get(_ComicReaderPageState._trimKey) == true;
    _focus = prefs.get(_ComicReaderPageState._focusKey) == true;
    _showStatus = prefs.get(_ComicReaderPageState._statusKey) != false;
    _paper = switch (prefs.get(_ComicReaderPageState._paperKey)) {
      'light' => 'light',
      'dark' => 'dark',
      _ => 'auto',
    };
    final continuous = prefs.get(_ComicReaderPageState._continuousKey) != false;
    final count = prefs.get(_ComicReaderPageState._preloadKey);
    final preload = count is int ? count.clamp(0, 3) : 0;
    final smart = prefs.get(_ComicReaderPageState._smartKey) != false;
    final dual = prefs.get(_ComicReaderPageState._dualKey) == true;
    if (initial) {
      _continuous = continuous;
      _preload = preload;
      _smartSpreads = smart;
      _autoDual = dual;
      return;
    }
    _menuVisible = _focus;
    if (_continuous != continuous) _setContinuous(continuous);
    if (_preload != preload) _setPreload(preload);
    if (_smartSpreads != smart) _setSmartSpreads(smart);
    _autoDual = dual;
    _syncSpreads();
  }

  Future<void> _saveDisplayPreference(Future<bool>? operation) async {
    try {
      final saved = await operation ?? false;
      if (saved) return;
    } catch (_) {
      // A storage failure does not invalidate the current reading session.
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('未能保存设置，仅本次阅读生效')));
    }
  }

  Future<void> _showReadingSettings() async {
    await _readingModesReady;
    if (!mounted) return;
    final pickDefault = await showHomeSheet<bool>(
      context: context,
      title: '阅读设置',
      children: [
        if (ReaderDevice.supportsOrientation)
          StatefulBuilder(
            builder: (context, refresh) => SwitchListTile(
              key: const ValueKey('reader-auto-rotate'),
              title: const Text('自动旋转'),
              value: _menuSettings?.autoRotate ?? true,
              onChanged: (enabled) async {
                final settings = (_menuSettings ?? const ReaderMenuSettings())
                    .withAutoRotate(enabled);
                refresh(() => _menuSettings = settings);
                _syncOrientation();
                try {
                  await settings.save();
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('阅读设置保存失败：$error')));
                  }
                }
              },
            ),
          ),
        Builder(
          builder: (context) => ListTile(
            dense: true,
            title: const Text('默认阅读模式'),
            subtitle: Text(_defaultMode.label),
            trailing: const Icon(LucideIcons.chevron_right),
            onTap: () => Navigator.of(context).pop(true),
          ),
        ),
        StatefulBuilder(
          builder: (context, refresh) {
            void update(String key, Object value, VoidCallback change) {
              if (!mounted) return;
              _setState(change);
              refresh(() {});
              unawaited(_saveDisplayPreference(_display?.write(key, value)));
            }

            Widget heading(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: Row(
                children: [
                  Icon(
                    text == '画面与手势'
                        ? LucideIcons.sliders_horizontal
                        : LucideIcons.book_open,
                    size: 17,
                    color: HomePalette.of(context).accentText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: HomePalette.of(context).accentText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            );
            Widget choices<T extends Object>(
              String title,
              Map<T, String> options,
              T selected,
              ValueChanged<T> onSelect,
            ) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final entry in options.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: selected == entry.key,
                          onSelected: (_) => onSelect(entry.key),
                        ),
                    ],
                  ),
                ],
              ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_display != null)
                  SwitchListTile(
                    dense: true,
                    key: const ValueKey('comic-book-profile'),
                    title: const Text('本漫画独立设置'),
                    subtitle: Text(
                      _display!.enabled ? '下方选项仅应用于本漫画' : '下方选项与其他漫画共用',
                    ),
                    value: _display!.enabled,
                    onChanged: (value) {
                      if (!mounted) return;
                      final save = _display!.toggle(value, _displaySnapshot);
                      _setState(() => _readDisplay(initial: false));
                      refresh(() {});
                      unawaited(_saveDisplayPreference(save));
                    },
                  ),
                heading('画面与手势'),
                SwitchListTile(
                  dense: true,
                  title: const Text('沉浸阅读'),
                  subtitle: const Text('轻触显示或隐藏工具栏，长按查看大图'),
                  value: _focus,
                  onChanged: (value) =>
                      update(_ComicReaderPageState._focusKey, value, () {
                        _focus = value;
                        _menuVisible = false;
                      }),
                ),
                if (_focus)
                  SwitchListTile(
                    dense: true,
                    title: const Text('显示时间和页码'),
                    value: _showStatus,
                    onChanged: (value) => update(
                      _ComicReaderPageState._statusKey,
                      value,
                      () => _showStatus = value,
                    ),
                  ),
                if (!HomePalette.of(context).eink)
                  choices(
                    '阅读底色',
                    const {'auto': '跟随应用', 'light': '浅色', 'dark': '深色'},
                    _paper,
                    (v) => update(
                      _ComicReaderPageState._paperKey,
                      v,
                      () => _paper = v,
                    ),
                  ),
                SwitchListTile(
                  title: const Text('横屏自动双页'),
                  subtitle: const Text('宽屏横向阅读时并排显示，竖向翻页保持单页'),
                  value: _autoDual,
                  onChanged: (v) =>
                      update(_ComicReaderPageState._dualKey, v, () {
                        _autoDual = v;
                        _syncSpreads();
                      }),
                ),
                if (_autoDual)
                  SwitchListTile(
                    title: const Text('识别跨页画面'),
                    subtitle: const Text('横图独占一屏，竖图按顺序配对'),
                    value: _smartSpreads,
                    onChanged: (v) => update(
                      _ComicReaderPageState._smartKey,
                      v,
                      () => _setSmartSpreads(v),
                    ),
                  ),
                SwitchListTile(
                  title: const Text('智能裁白边'),
                  subtitle: const Text('收窄普通漫画页两侧的白边，保留原图和超长图'),
                  value: _trimBorders,
                  onChanged: (v) =>
                      update(_ComicReaderPageState._trimKey, v, () {
                        _trimBorders = v;
                        _layoutRevision++;
                      }),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('双指捏合缩放，放大后单指拖动，点击还原按钮继续翻页。'),
                ),
                const SizedBox(height: 12),
                const Divider(),
                heading('加载与连续阅读'),
                choices(
                  '图片解码质量',
                  const {100: '高', 75: '中', 50: '低'},
                  _quality,
                  (v) => update(
                    _ComicReaderPageState._qualityKey,
                    v,
                    () => _quality = v,
                  ),
                ),
                SwitchListTile(
                  title: const Text('连续阅读'),
                  subtitle: const Text('接近章末时自动衔接下一章'),
                  value: _continuous,
                  onChanged: (v) => update(
                    _ComicReaderPageState._continuousKey,
                    v,
                    () => _setContinuous(v),
                  ),
                ),
                if (!widget.offlineOnly) ...[
                  choices(
                    '预加载章节',
                    const {0: '关闭', 1: '1 话', 2: '2 话', 3: '3 话'},
                    _preload,
                    (v) => update(_ComicReaderPageState._preloadKey, v, () {
                      _setPreload(v);
                    }),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      '提前加载会增加流量和缓存占用。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
    if (mounted && pickDefault == true) await _showModePicker(asDefault: true);
  }

  Widget _buildBody(HomePalette palette, bool empty) {
    if (_loading) {
      return Center(child: PageLoadingIndicator(color: palette.ink));
    }
    if (_error != null) {
      return _errorView(canRetry: !empty);
    }
    final generation = _loadGeneration;
    return ValueListenableBuilder<int>(
      valueListenable: _stripRevision,
      builder: (context, revision, _) => ComicZoomSurface(
        identity: (
          generation,
          _readingMode,
          _dualActive,
          MediaQuery.sizeOf(context),
          _visiblePage,
          _focus,
        ),
        child: ComicReaderViewport(
          onTrim: !_trimBorders
              ? null
              : (index, scale) {
                  if (!mounted ||
                      !_trimBorders ||
                      _loadGeneration != generation ||
                      index >= _images.length) {
                    return;
                  }
                  final image = _images[index];
                  if ((_trimScale[image] ?? 1) == scale) return;
                  _trimScale[image] = scale;
                  _layoutRevision++;
                  if (!_pagedMode) _stripRevision.value = _layoutRevision;
                },
          spreads: _turns,
          pool: _pool,
          chapterAt: (i) => _spanAt(i).chapter,
          fast: _fast,
          quality: _quality,
          images: _images,
          generation: generation,
          mode: _readingMode,
          ensurePageController: _ensurePageController,
          scrollController: _scroll,
          layoutFor: _layoutFor,
          takeLayoutCorrection: _takeLayoutCorrection,
          hasLayoutCorrection: () => _previousLayout != null,
          onPageChanged: _onPageChanged,
          onImageReady: (index, width, height) =>
              _updateImageSize(generation, index, width, height),
          onImageFailed: (index) => _imageFailed(generation, index),
          onOpenImage: _showImage,
          onToggleMenu: _focus ? _toggleComicMenu : null,
          refresh: widget.offlineOnly
              ? null
              : (index, automatic) =>
                    _refreshPage(generation, index, automatic),
          pageNumberAt: _pageNumberAt,
          chapterTail:
              _hasFollowingChapter &&
                  (_pagedMode || _joining != null || _nextChapterError != null)
              ? _buildChapterTail(palette)
              : null,
          providerFactory: widget.imageProviderFactory,
        ),
      ),
    );
  }

  Widget _buildChapterTail(HomePalette palette) {
    final error = _nextChapterError;
    // The user can choose paper opposite to the app theme. Keep errors,
    // progress and retry controls on their own matching surface.
    return ColoredBox(
      color: palette.canvas,
      child: Center(
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.all(16),
          child: error == null
              ? Text('正在加载下一章…', style: TextStyle(color: palette.muted))
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('下一章加载失败', style: TextStyle(color: palette.ink)),
                    Text(error, textAlign: TextAlign.center),
                    TextButton(
                      onPressed: () => unawaited(_joinNextChapter(retry: true)),
                      child: const Text('重试下一章'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _errorView({required bool canRetry}) => HomeStateView(
    icon: canRetry ? LucideIcons.circle_alert : LucideIcons.inbox,
    title: canRetry ? '加载失败' : '暂无内容',
    message: _error,
    actionLabel: canRetry ? '重新加载本章' : null,
    actionIcon: canRetry ? LucideIcons.rotate_ccw : null,
    onAction: canRetry ? _reloadChapter : null,
    padding: const EdgeInsets.all(24),
    scrollable: true,
  );
}
