part of '../reader_page.dart';

class _ReaderPageSlider extends StatefulWidget {
  const _ReaderPageSlider({
    required this.value,
    required this.max,
    required this.divisions,
    required this.enabled,
    required this.generation,
    required this.desktop,
    this.chapterTitle,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onCancel,
  });

  final double value;
  final double max;
  final int divisions;
  final bool enabled;
  final int generation;
  final bool desktop;
  final String Function(int)? chapterTitle;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  final VoidCallback onCancel;

  @override
  State<_ReaderPageSlider> createState() => _ReaderPageSliderState();
}

class _ReaderPageSliderState extends State<_ReaderPageSlider> {
  bool _dragging = false;
  bool _ignoreUntilUp = false;

  @override
  void didUpdateWidget(_ReaderPageSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.enabled || widget.generation != oldWidget.generation) &&
        _dragging) {
      _dragging = false;
      _ignoreUntilUp = true;
      widget.onCancel();
    }
  }

  @override
  void dispose() {
    if (_dragging) {
      _dragging = false;
      widget.onCancel();
    }
    super.dispose();
  }

  double? _hover;

  @override
  Widget build(BuildContext context) {
    final slider = _slider();
    if (!widget.desktop || !widget.enabled) return slider;
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = math.max(1.0, bounds.maxWidth - 16);
        final page = (((_hover ?? 0) - 8) / width).clamp(0.0, 1.0) * widget.max;
        return MouseRegion(
          onHover: (event) => setState(() => _hover = event.localPosition.dx),
          onExit: (_) => setState(() => _hover = null),
          child: Tooltip(
            message:
                widget.chapterTitle?.call(page.round()) ??
                '第 ${page.round() + 1} 页  /  共 ${widget.divisions + 1} 页',
            preferBelow: false,
            waitDuration: const Duration(milliseconds: 160),
            child: slider,
          ),
        );
      },
    );
  }

  Widget _slider() => Slider(
    key: widget.chapterTitle == null
        ? const ValueKey('reader-page-progress-slider')
        : const ValueKey('reader-chapter-seek'),
    value: widget.value,
    min: 0,
    max: widget.max,
    divisions: widget.divisions,
    onChangeStart: widget.enabled
        ? (value) {
            _dragging = true;
            _ignoreUntilUp = false;
            widget.onChangeStart(value);
          }
        : null,
    onChanged: widget.enabled
        ? (value) {
            if (_ignoreUntilUp) return;
            widget.onChanged(value);
          }
        : null,
    onChangeEnd: widget.enabled
        ? (value) {
            final ignore = _ignoreUntilUp || !_dragging;
            _dragging = false;
            _ignoreUntilUp = false;
            if (!ignore) widget.onChangeEnd(value);
          }
        : null,
  );
}

/// Shared progress control. It listens to scroll and chrome
/// visibility locally so a scroll tick updates the slider and page label
/// without rebuilding the whole classic controls subtree on every frame.
class _ReaderPageProgressControl extends StatefulWidget {
  const _ReaderPageProgressControl({
    required this.preset,
    required this.desktop,
    this.chapterTitle,
    this.preview,
    required this.scrollController,
    required this.visibility,
    required this.countOf,
    required this.currentIndexOf,
    required this.enabledOf,
    required this.generationOf,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onCancel,
  });

  final ReaderThemePreset preset;
  final bool desktop;
  final String Function(int)? chapterTitle;
  final Widget Function(int index, int count)? preview;
  final ScrollController scrollController;
  final ValueNotifier<bool> visibility;
  final int Function() countOf;
  final int Function(int count) currentIndexOf;
  final bool Function() enabledOf;
  final int Function() generationOf;
  final ValueChanged<int> onChangeStart;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;
  final VoidCallback onCancel;

  @override
  State<_ReaderPageProgressControl> createState() =>
      _ReaderPageProgressControlState();
}

class _ReaderPageProgressControlState
    extends State<_ReaderPageProgressControl> {
  int _count = 1;
  int _current = 0;
  int _visibleCurrent = 0;
  bool _enabled = false;
  int _generation = 0;
  bool _dragging = false;
  bool _postFrameRefreshScheduled = false;
  final _previewPortal = OverlayPortalController();
  final _previewLink = LayerLink();

  @override
  void initState() {
    super.initState();
    _readSnapshot();
    _visibleCurrent = _current;
    _attach();
  }

  @override
  void didUpdateWidget(_ReaderPageProgressControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scrollController, widget.scrollController) ||
        !identical(oldWidget.visibility, widget.visibility)) {
      _detachFrom(oldWidget.scrollController, oldWidget.visibility);
      _attach();
    }
    _readSnapshot();
    _visibleCurrent = _current;
  }

  @override
  void dispose() {
    _detachFrom(widget.scrollController, widget.visibility);
    super.dispose();
  }

  void _attach() {
    widget.scrollController.addListener(_onExternalScroll);
    widget.visibility.addListener(_onVisibilityChanged);
  }

  void _detachFrom(
    ScrollController controller,
    ValueNotifier<bool> visibility,
  ) {
    controller.removeListener(_onExternalScroll);
    visibility.removeListener(_onVisibilityChanged);
  }

  void _readSnapshot() {
    final count = widget.countOf();
    _count = count <= 0 ? 1 : count;
    _current = widget.currentIndexOf(_count);
    _enabled = widget.enabledOf();
    _generation = widget.generationOf();
  }

  void _syncVisibleFromHost() {
    if (!mounted || _dragging) return;
    final beforeCurrent = _visibleCurrent;
    final beforeCount = _count;
    final beforeEnabled = _enabled;
    final beforeGeneration = _generation;
    _readSnapshot();
    if (_current != beforeCurrent ||
        _count != beforeCount ||
        _enabled != beforeEnabled ||
        _generation != beforeGeneration) {
      setState(() => _visibleCurrent = _current);
    }
  }

  // The desktop dock is mounted only while visible, including on hover.
  bool get _visible => widget.desktop || widget.visibility.value;

  void _onExternalScroll() {
    if (!mounted || !_visible || _dragging) return;
    _syncVisibleFromHost();
    _schedulePostFrameRefresh();
  }

  void _schedulePostFrameRefresh() {
    if (_postFrameRefreshScheduled) return;
    _postFrameRefreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameRefreshScheduled = false;
      if (!mounted || !_visible || _dragging) return;
      _syncVisibleFromHost();
    });
  }

  void _onVisibilityChanged() {
    if (!mounted || !_visible || _dragging) return;
    _syncVisibleFromHost();
  }

  @override
  Widget build(BuildContext context) {
    final count = _count;
    final current = _visibleCurrent.clamp(0, count - 1);
    final labelStyle = TextStyle(
      color: widget.preset.paletteOf(context).mutedTextColor,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final labelScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.35);
    final row = LayoutBuilder(
      builder: (context, constraints) {
        final showPrefix = constraints.maxWidth >= 190;
        return Row(
          children: [
            if (showPrefix)
              Text(
                widget.chapterTitle == null ? '本章' : '全书',
                maxLines: 1,
                softWrap: false,
                textScaler: labelScaler,
                style: labelStyle,
              ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(
                  context,
                ).copyWith(padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: _ReaderPageSlider(
                  value: current.toDouble(),
                  max: math.max(1, count - 1).toDouble(),
                  divisions: math.max(1, count - 1),
                  enabled: _enabled,
                  generation: _generation,
                  desktop: widget.desktop,
                  chapterTitle: widget.chapterTitle,
                  onChangeStart: (value) {
                    _dragging = true;
                    widget.onChangeStart(value.round());
                    if (widget.preview != null) _previewPortal.show();
                  },
                  onChanged: (value) {
                    final page = value.round();
                    if (mounted && page != _visibleCurrent) {
                      setState(() => _visibleCurrent = page);
                    }
                    widget.onChanged(page);
                  },
                  onChangeEnd: (value) {
                    if (_previewPortal.isShowing) _previewPortal.hide();
                    widget.onChangeEnd(value.round());
                    _dragging = false;
                    if (!mounted) return;
                    final beforeCurrent = _visibleCurrent;
                    final beforeCount = _count;
                    final beforeEnabled = _enabled;
                    final beforeGeneration = _generation;
                    _readSnapshot();
                    if (_current != beforeCurrent ||
                        _count != beforeCount ||
                        _enabled != beforeEnabled ||
                        _generation != beforeGeneration) {
                      setState(() => _visibleCurrent = _current);
                    }
                  },
                  onCancel: () {
                    _dragging = false;
                    widget.onCancel();
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !_dragging && _previewPortal.isShowing) {
                        _previewPortal.hide();
                      }
                    });
                    _schedulePostFrameRefresh();
                  },
                ),
              ),
            ),
            Text(
              '${current + 1}/$count',
              maxLines: 1,
              softWrap: false,
              textScaler: labelScaler,
              style: labelStyle,
            ),
          ],
        );
      },
    );
    if (widget.preview == null) return row;
    return OverlayPortal(
      controller: _previewPortal,
      overlayChildBuilder: (context) => Positioned(
        width: math.min(
          300,
          math.max(1, MediaQuery.sizeOf(context).width - 64),
        ),
        child: CompositedTransformFollower(
          link: _previewLink,
          showWhenUnlinked: false,
          targetAnchor: Alignment.topCenter,
          followerAnchor: Alignment.bottomCenter,
          offset: const Offset(0, -12),
          child: IgnorePointer(child: widget.preview!(current, count)),
        ),
      ),
      child: CompositedTransformTarget(link: _previewLink, child: row),
    );
  }
}

extension _ReaderPageConfiguration on _ReaderPageState {
  Future<void> _showReaderCharacters() => showReaderCharacterSheet(
    context,
    bookName: widget.title,
    bookAuthor: _bookAuthor,
    bookUrl: widget.bookId,
    onPickImage: _pickBackgroundImage,
  );
  Future<void> _showReaderAiFeatures({
    String? selectedText,
    int? paragraphIndex,
    ReaderAiFeature? initialFeature,
  }) => showReaderAiFeaturesSheet(
    context,
    bookId: widget.bookId,
    bookName: widget.title,
    bookAuthor: _bookAuthor,
    chapterId: _chapter.itemId,
    chapterTitle: _chapter.title,
    chapterText: selectedText ?? _chapterContent.legacyText,
    paragraphIndex: paragraphIndex ?? _readerAiParagraphIndex(),
    initialFeature: initialFeature,
    onSceneSelected: (scene) => unawaited(_openReaderScene(scene)),
    onPurify: _showAiPanel,
    onChanged: _onReaderAiFeaturesChanged,
  );

  int _readerAiParagraphIndex() {
    final layout = _chapterLayout;
    if (layout == null) return 0;
    final offset = _selection?.start ?? _textOffset;
    return layout.sceneIndexForDisplay(offset);
  }

  Map<int, List<ChapterImage>> _readerSceneImages(String chapterId) {
    final store = ReaderAiFeaturesStore.instance;
    if (store.scenePreferences(widget.bookId).hideSavedInText) return const {};
    final images = <int, List<ChapterImage>>{};
    for (final scene
        in store.scenesFor(widget.bookId, chapterId: chapterId).reversed) {
      images
          .putIfAbsent(scene.paragraphIndex, () => [])
          .add(
            ChapterImage(url: Uri.file(scene.path).toString(), alt: 'AI 场景插图'),
          );
    }
    return images;
  }

  double get _readerSceneHeight =>
      ReaderAiFeaturesStore.instance
          .scenePreferences(widget.bookId)
          .heightLimitPercent /
      100;

  void _onReaderAiFeaturesChanged() {
    if (!mounted) return;
    ++_readerSceneRevision;
    if (!_preferencesReady || _loading) return;
    _captureScrollProgress(updateTextOffset: true);
    final anchor = _chapterLayout?.sourceOffsetForDisplay(_textOffset);
    _setState(() {
      if (!_needsRestore && anchor != null) {
        _savedPosition = {
          'chapterId': _chapter.itemId,
          'positionVersion': 2,
          'textOffset': anchor,
        };
        _requestedStartAtEnd = false;
      }
      _chapterLayout = null;
      if (anchor != null) {
        _needsRestore = true;
        _progressReady = false;
      }
      _narrationRange = null;
    });
    _scheduleJoinedAiRefresh();
  }

  Future<void> _openReaderScene(ReaderAiSceneImage scene) async {
    final target = _chapters.indexWhere(
      (chapter) => chapter.itemId == scene.chapterId,
    );
    if (target < 0) {
      _showMessage('目录中已找不到插图所在章节');
      return;
    }
    final generation = ++_readerNavigationGeneration;
    while (_chapterNavigationCompletion != null) {
      await _chapterNavigationCompletion!.future;
      if (!mounted || generation != _readerNavigationGeneration) return;
    }
    if (target != _index) {
      await _jumpToChapter(target, navigationGeneration: generation);
    }
    await _awaitChapterLayoutReady();
    if (_nativeEpub && !await _awaitEpubReady(scene.chapterId)) return;
    if (!mounted || generation != _readerNavigationGeneration) return;
    if (_chapter.itemId != scene.chapterId || _error != null) {
      _showMessage(_error != null ? '目标章节加载失败：$_error' : '插图章节暂时无法打开，请重试');
      return;
    }
    if (ReaderAiFeaturesStore.instance
        .scenePreferences(widget.bookId)
        .hideSavedInText) {
      _showMessage('已关闭正文插图显示，可在场景设置中开启');
      return;
    }
    final url = Uri.file(scene.path).toString();
    final image = _chapterLayout?.blocks
        .where((block) => block.illustration?.url == url)
        .firstOrNull;
    if (image == null || !_progressReady || _loading) {
      _showMessage('插图位置暂时不可用，正文或图库可能已更新');
      return;
    }
    await _landAtOffset(image.start);
  }

  bool _openReaderCharacterAt(Offset globalPosition) {
    final offset = _marksScope?.geometry.chapterOffsetAt(globalPosition);
    final layout = _chapterLayout;
    if (offset == null || layout == null) return false;
    final block = layout.blocks
        .where((b) => offset >= b.start && offset < b.end)
        .firstOrNull;
    if (block == null) return false;
    final character = ReaderCharacterStore.instance.characterAt(
      block.text,
      offset - block.start,
    );
    if (character == null) return false;
    unawaited(
      showReaderCharacterCard(
        context,
        character: character,
        onPickImage: _pickBackgroundImage,
      ),
    );
    return true;
  }

  Widget _configuredTips({
    required bool header,
    Widget? player,
    String? chapterTitle,
    int? chapterIndex,
    int? chapterCount,
    int? pageIndex,
    int? pageCount,
    double? progress,
    bool interactive = true,
  }) => ReaderConfigurableTips(
    style: _preferences.style,
    header: header,
    preset: _effectivePreset,
    status: _deviceStatus,
    bookTitle: widget.title,
    chapterTitle: chapterTitle ?? _displayChapterTitle,
    progress: progress ?? _chapterProgress(),
    chapterIndex: chapterIndex ?? _index,
    chapterCount: chapterCount ?? _chapters.length,
    pageIndex: pageIndex ?? _pageIndex,
    pageCount: pageCount ?? _readerPageCount,
    playerControl: player,
    onBack: interactive ? () => Navigator.of(context).pop() : null,
    showProgress: !_controlsVisible,
  );

  bool _showSeekPreview(ReaderThemePreset preset) =>
      !preset.isEink && expressiveInteractions(context);

  // Use already laid-out text so replacements, illustration boundaries and
  // page offsets agree with the visible reader. Never fetch on a drag.
  Widget _seekPreview(
    ReaderThemePreset preset,
    int index,
    int count, {
    required bool chapters,
    bool logical = false,
  }) {
    final epub = logical && _currentEpubEntry != null;
    final chapter = chapters && !epub && index < _chapters.length
        ? _chapters[index]
        : null;
    final title = epub
        ? _epubOutline!.readable[index].label
        : chapter?.title ?? _displayChapterTitle;
    ReaderChapterLayout? layout;
    if (!_nativeEpub && !epub) {
      if (!chapters || chapter?.itemId == _chapter.itemId) {
        layout = _chapterLayout;
      } else {
        for (final prepared in _preparedLayouts.values) {
          if (prepared.chapterId == chapter?.itemId) {
            layout = prepared.layout;
            break;
          }
        }
      }
    }
    final page = chapters ? 0 : index;
    final colors = preset.paletteOf(context);
    String excerpt = '';
    if (layout != null && page < layout.pages.length) {
      final text = StringBuffer();
      for (final fragment in layout.pages[page].fragments) {
        if (fragment.block.isTitle || !fragment.block.isProse) continue;
        text.write(fragment.text);
        if (text.length >= 120) break;
      }
      excerpt = text
          .toString()
          .replaceAll('\uFFFC', '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }
    return Material(
      key: const ValueKey('reader-seek-preview'),
      color: colors.panelColor,
      elevation: 6,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${index + 1} / $count ${chapters ? '章' : '页'}',
                  style: TextStyle(fontSize: 12, color: colors.accentColor),
                ),
              ],
            ),
            if (excerpt.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                excerpt,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: colors.mutedTextColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _readerPageProgressControl(
    ReaderThemePreset preset, {
    bool desktop = false,
  }) {
    final chapters =
        desktop &&
        _menuSettings.text('progressBarBehavior', 'page') == 'chapter' &&
        _chapters.isNotEmpty;
    int count() => chapters ? _chapters.length : _readerPageCount ?? 1;
    return _ReaderPageProgressControl(
      preset: preset,
      desktop: desktop,
      preview: _showSeekPreview(preset)
          ? (index, count) =>
                _seekPreview(preset, index, count, chapters: chapters)
          : null,
      chapterTitle: chapters
          ? (index) => _chapters[index.clamp(0, _chapters.length - 1)].title
          : null,
      scrollController: _scrollController,
      visibility: _controlsVisibility,
      countOf: count,
      currentIndexOf: chapters
          ? (total) => (_desktopSeek ?? _index).clamp(0, total - 1)
          : _currentReaderPageIndex,
      enabledOf: () => count() > 1 && !_loading && _progressReady,
      generationOf: () => _loadGeneration,
      onChangeStart: chapters
          ? (index) => _setState(() => _desktopSeek = index)
          : _startChapterPagePreview,
      // The progress control repaints its own drag preview. Keep the dock
      // mounted if the pointer leaves it, without rebuilding the reader.
      onChanged: chapters
          ? (index) => _desktopSeek = index
          : _onChapterPageSliderChanged,
      onChangeEnd: chapters
          ? (index) {
              _setState(() => _desktopSeek = null);
              if (index != _index && index >= 0 && index < _chapters.length) {
                unawaited(_jumpToChapterId(_chapters[index].itemId));
              }
            }
          : _commitChapterPage,
      onCancel: chapters
          ? () {
              _desktopSeek = null;
            }
          : _cancelChapterPagePreview,
    );
  }

  Future<void> _loadTitleFont(String path) async {
    try {
      final family = path.isEmpty ? null : await ReaderFonts.load(path);
      if (!mounted || _preferences.style.text('titleFont') != path) return;
      _setState(() => _titleFontFamily = family);
    } catch (e) {
      if (mounted) _showMessage('标题字体读取失败：$e');
    }
  }

  Future<ReaderPreferences> _loadReaderConfiguration(
    ReaderPreferences fallback,
  ) async {
    _menuSettings = await ReaderMenuSettings.load();
    await ReaderContentConfig.load();
    await ReaderStyleStore.instance.load();
    try {
      await ReaderHighlightRuleStore.instance.load();
    } catch (e) {
      if (mounted) _showMessage('高亮规则读取失败：$e');
    }
    if (!mounted) return fallback;
    ReaderHighlightRuleStore.instance.addListener(
      _ruleConfigurationChangedListener,
    );
    _bookAuthor = widget.shelfItem?.author ?? '';
    if (ImportedBookStore.isLocalBookId(widget.bookId)) {
      final bookId = widget.bookId;
      final book = await ImportedBookStore.instance.book(bookId);
      if (!mounted || widget.bookId != bookId) return fallback;
      _isEpub = book?.format == 'epub';
      _isLocalTxtBook = book?.format == 'txt';
      _bookAuthor = book?.author ?? _bookAuthor;
      if (_isEpub && !kIsWeb) await _loadEpubConfiguration(book!);
    }
    await ReaderCharacterStore.instance.load();
    if (!mounted) return fallback;
    final profile = await ReaderCharacterStore.instance.ensureProfile(
      bookName: widget.title,
      bookAuthor: _bookAuthor,
      latestBookUrl: widget.bookId,
    );
    if (!mounted) return fallback;
    ReaderCharacterStore.instance.setActiveWork(profile.workKey);
    ReaderCharacterStore.instance.addListener(
      _ruleConfigurationChangedListener,
    );
    try {
      await ReaderAiFeaturesStore.instance.load();
    } catch (e) {
      if (mounted) _showMessage('AI 扩展记录读取失败：$e');
    }
    if (mounted) {
      ReaderAiFeaturesStore.instance.addListener(
        _readerAiFeaturesChangedListener,
      );
    }
    return ReaderStyleStore.instance.resolve(widget.bookId, fallback);
  }

  void _onRuleConfigurationChanged() {
    if (!mounted || !_preferencesReady) return;
    _captureScrollProgress(updateTextOffset: true);
    final current = _chapterLayout;
    final restyled = current?.withRuleRestyle(
      ReaderRuleResolver(preferences: current.spec.preferences),
    );
    _setState(() {
      _chapterLayout = restyled;
      _foregroundLayoutJob = null;
      _preparedLayouts.clear();
      _preparedLayoutJob = null;
      _layoutPrebuildQueue.clear();
    });
  }

  void _syncKeepLight() {
    _keepLightTimer?.cancel();
    final seconds = _menuSettings.integer(
      'keep_light',
      _preferences.keepScreenOn ? -1 : 0,
    );
    unawaited(_device.keepScreenOn(_autoRead.isActive || seconds != 0));
    if (seconds > 0 && !_autoRead.isActive) {
      _keepLightTimer = Timer(Duration(seconds: seconds), () {
        if (mounted) unawaited(_device.keepScreenOn(false));
      });
    }
  }

  void _syncOrientation() {
    if (!_preferencesReady || !_deviceActive || _chapters.isEmpty) return;
    unawaited(_device.syncOrientation(_menuSettings.screenOrientation));
  }

  void _saveMenuSettings() {
    unawaited(
      _menuSettings.save().catchError((Object e) {
        if (mounted) _showMessage('菜单设置保存失败：$e');
      }),
    );
  }

  void _changeMenuSettings(ReaderMenuSettings settings) {
    final previous = _menuSettings;
    _captureScrollProgress(updateTextOffset: true);
    _setState(() => _menuSettings = settings);
    _saveMenuSettings();
    if (previous.text('readThemeMode.v1') !=
        settings.text('readThemeMode.v1')) {
      _applyReaderTheme(settings.text('readThemeMode.v1'));
    }
    _applyDeviceSettings();
  }

  void _applyDeviceSettings() {
    _syncKeepLight();
    _syncVolumeKeyEnabled();
    _syncSystemBars();
    _syncOrientation();
  }

  Future<void> _selectReaderTool(ReaderBottomTool tool) async {
    switch (tool) {
      case ReaderBottomTool.catalog:
        await _showDirectory();
      case ReaderBottomTool.readAloud:
        await _openListening(chooseSource: true);
      case ReaderBottomTool.interfaceSettings:
        await _showAppearanceSettings();
      case ReaderBottomTool.more:
      case ReaderBottomTool.pageTurning:
        await _showReaderConfigPanel(tool);
      case ReaderBottomTool.content:
        await showReaderContentSettingsSheet(
          context: context,
          preset: _effectivePreset,
          bookId: widget.bookId,
          onChanged: () => unawaited(_reloadReaderContentSettings()),
          onReplacement: () => unawaited(_showTextReplacement()),
          onEpubLayoutChanged: _nativeEpub
              ? () => unawaited(_reloadEpubLayoutSettings())
              : null,
          epub: _isEpub,
        );
      case ReaderBottomTool.floating:
        await showReaderFloatingSettingsSheet(
          context: context,
          preset: _effectivePreset,
          settings: _menuSettings,
          onChanged: _changeMenuSettings,
          style: _preferences.style,
          onStyleChanged: (style) {
            _previewPreferences(_preferences.copyWith(style: style));
            unawaited(_savePreferences());
          },
        );
      case ReaderBottomTool.characters:
        await _showReaderCharacters();
      case ReaderBottomTool.scroll:
        _toggleAutoTurn();
      case ReaderBottomTool.ai:
        await _showReaderAiFeatures();
    }
  }

  Future<void> _showReaderConfigPanel(ReaderBottomTool tool) async {
    // Keep the reader's system bars while its own sheets and dialogs are open.
    _readerPanelOpen = true;
    ReaderBottomTool? next;
    try {
      if (tool == ReaderBottomTool.pageTurning) {
        await showReaderPageTurningSettingsSheet(
          context: context,
          preset: _effectivePreset,
          settings: _menuSettings,
          onChanged: _changeMenuSettings,
          pageSettings: _pageTurningSettings(),
        );
      } else {
        await showReaderMoreConfigSheet(
          context: context,
          preset: _effectivePreset,
          settings: _menuSettings,
          onChanged: _changeMenuSettings,
          onToolSelected: (tool) => next = tool,
          onPageTurning: () => next = ReaderBottomTool.pageTurning,
          tapLayout: readerTapZoneLayoutLabel(_preferences.tapZones),
          systemBarSettings:
              !kIsWeb && defaultTargetPlatform == TargetPlatform.android
              ? _systemBarSettings()
              : null,
        );
      }
    } finally {
      _releaseReaderPanelIfCurrent();
    }
    if (!mounted || next == null) return;
    // The old sheet can pop before didChangeDependencies reports the reader
    // current again. Let the next tool claim its own panel before syncing.
    _readerPanelOpen = false;
    final action = _selectReaderTool(next!);
    _syncDesktopShell();
    _syncSystemBars();
    await action;
  }

  void _commitPanelPreferences(ReaderPreferences value, StateSetter refresh) {
    _previewPreferences(value);
    refresh(() {});
    unawaited(_savePreferences());
  }

  Widget _systemBarSettings() => StatefulBuilder(
    builder: (context, refresh) => ReaderSystemBarSettings(
      showStatus: _preferences.showSystemStatusBar,
      showNavigation: _preferences.showSystemNavigationBar,
      onChanged: ({status, navigation}) => _commitPanelPreferences(
        _preferences.copyWith(
          showSystemStatusBar: status,
          showSystemNavigationBar: navigation,
        ),
        refresh,
      ),
    ),
  );

  Widget _pageTurningSettings() => StatefulBuilder(
    builder: (context, refresh) => Column(
      children: [
        ReaderConfigLink(
          icon: Icons.grid_view_rounded,
          title: '点击区域',
          value: readerTapZoneLayoutLabel(_preferences.tapZones),
          onTap: () async {
            final zones = await showReaderTapZoneEditor(
              context: context,
              initialZones: _preferences.tapZones,
              preset: _effectivePreset,
            );
            if (zones == null || !mounted || !context.mounted) return;
            _commitPanelPreferences(
              _preferences.copyWith(tapZones: zones),
              refresh,
            );
          },
        ),
        ReaderTurnSettings(
          inlineChoices: false,
          value: _preferences,
          onChanged: (value) => _commitPanelPreferences(value, refresh),
        ),
      ],
    ),
  );

  Future<void> _reloadEpubLayoutSettings() async {
    final features = await ReaderEpubLayoutPreferences.load(widget.bookId);
    if (!mounted) return;
    _setState(() => _epubFeatures = features);
  }

  Future<void> _reloadReaderContentSettings() async {
    if (_nativeEpub) await _reloadEpubLayoutSettings();
    if (!mounted) return;
    await _onReplacementChanged();
  }

  Future<void> _readerFloatingAction(String action) async {
    switch (action) {
      case 'search':
        await _showFullSearch();
      case 'replace':
        await _showTextReplacement();
      case 'read_aloud':
        await _openListening();
      case 'auto_scroll':
        _toggleAutoTurn();
      case 'ai_purify':
        _showAiPanel();
      case 'ai_characters':
        await _showReaderCharacters();
      case 'ai_settings':
        await _showReaderAiFeatures();
    }
  }

  void _selectReaderTheme(String mode) {
    _changeMenuSettings(_menuSettings.update({'readThemeMode.v1': mode}));
  }

  ReaderThemePreset _themeForMode(String mode) {
    final dark =
        mode == 'night' ||
        (mode == 'follow' &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark);
    return dark ? ReaderThemePreset.dark : _preferences.dayPreset;
  }

  void _applyReaderTheme(String mode) {
    final preset = _themeForMode(mode);
    if (preset != _preferences.themePreset) {
      _previewPreferences(
        _preferences.switchReaderMode(preset),
        applyingThemeMode: true,
      );
    } else if (mode != 'follow') {
      // Pinning the current system color must also persist that preset.
      _preferencesDirty = true;
    }
    unawaited(_savePreferences());
  }

  void _syncSystemTheme() {
    if (!_preferencesReady ||
        _menuSettings.text('readThemeMode.v1') != 'follow') {
      return;
    }
    final target = _themeForMode('follow');
    if (_preferences.themePreset == target) return;
    // A platform event must not save a background reader's style over the
    // active book. Resolve it again on entry and only persist user edits.
    _setState(() => _preferences = _preferences.switchReaderMode(target));
    _syncSystemBars();
  }

  void _selectReaderAnimation(int index) {
    _previewPreferences(applyReaderFloatingPageAnim(_preferences, index));
    unawaited(_savePreferences());
  }

  Future<void> _readerNarrationParagraph(int direction) async {
    final layout = _chapterLayout;
    if (layout == null || _loading || _narrationParagraphJumping) return;
    final paragraphs = layout.blocks
        .where(
          (block) => block.isProse && !block.isTitle && block.textId != null,
        )
        .toList();
    if (paragraphs.isEmpty) return;
    final offset = _narrationLayoutRange(layout)?.$1 ?? _textOffset;
    var current = paragraphs.lastIndexWhere((block) => block.start <= offset);
    if (current < 0) current = 0;
    final target = current + direction;
    if (target < 0 || target >= paragraphs.length) {
      _showMessage(direction < 0 ? '已到本章首段' : '已到本章末段');
      return;
    }
    final block = paragraphs[target];
    _narrationParagraphJumping = true;
    try {
      final handled = await AudioPlaybackScope.jumpActiveTtsToOffset(
        context,
        bookId: widget.bookId,
        chapterId: _chapter.itemId,
        offset: _ttsOffsetForParagraph(block.textId),
      );
      if (handled || !mounted) return;
      final session = ListeningSession.instance;
      if (!_defaultListenEngineIsSystem &&
          !_defaultListenEngineIsHttp &&
          session.matchesBook(widget.bookId) &&
          session.matchesChapter(_chapter.itemId)) {
        await _openUpstreamListening(
          fromMs: block.startMs,
          textId: block.textId,
          openPage: false,
          keepControls: true,
        );
      } else {
        await _openListening(
          fromMs: block.startMs,
          textId: block.textId,
          keepControls: true,
        );
      }
    } finally {
      _narrationParagraphJumping = false;
    }
  }

  Future<void> _editReaderContent() async {
    final layout = _chapterLayout;
    if (layout == null || _loading) return;
    final displayOffset = _selection?.start ?? _textOffset;
    final block = layout.blockAtOffset(displayOffset);
    if (block == null || !block.isProse || block.isTitle) {
      _showMessage('请长按需要编辑的正文段落');
      return;
    }
    final chapterId = _chapter.itemId;
    final original = _chapterContent;
    final index = layout.sourceIndexForDisplay(block.start);
    if (index == null || index >= original.blocks.length) return;
    final paragraph = original.blocks[index];
    if (paragraph is! ChapterParagraph) return;
    final text = await showAiTextInputDialog(
      context,
      title: '编辑正文段落',
      initial: paragraph.text,
      hint: '仅保存到本机，不修改书源',
    );
    if (text == null ||
        text == paragraph.text ||
        !mounted ||
        _chapter.itemId != chapterId) {
      return;
    }
    if (!identical(original, _chapterContent)) {
      _showMessage('正文已更新，请重新打开编辑');
      return;
    }
    final blocks = original.blocks.toList();
    blocks[index] = ChapterParagraph(
      text,
      paraIndex: paragraph.paraIndex,
      isImageCaption: paragraph.isImageCaption,
    );
    final edited = ChapterContent(
      blocks: blocks,
      illustrationsChecked: original.illustrationsChecked,
      paragraphIdsChecked: original.paragraphIdsChecked,
      timelineChecked: true,
      blockTypesChecked: original.blockTypesChecked,
    ).toCacheText();
    final wasChangingChapter = _changingChapter;
    _changingChapter = true;
    _replacementCancellation?.cancel();
    try {
      final book = ReaderStyleStore.instance.book(widget.bookId);
      final edits = Map<String, dynamic>.from(
        book.values['chapterContentEdits'] as Map? ?? const {},
      );
      edits[chapterId] = edited;
      await _persistProgress();
      await ReaderStyleStore.instance.updateBook(widget.bookId, {
        'chapterContentEdits': edits,
      });
      _chapterCacheRevisions.update(
        chapterId,
        (revision) => revision + 1,
        ifAbsent: () => 1,
      );
      _rememberChapter(chapterId, edited);
      // 编辑后的正文哈希已变化：丢弃该章旧校对状态与共享校对结果，
      // 避免全本校对按 chapterId 恢复“已校过（缓存）”并跳过新正文。
      // Advance the chapter generation before stopping the old runner so
      // its cancellation/terminal callbacks cannot repopulate this status.
      final clearStatus = AiReadingController.instance.clearChapterStatus(
        widget.bookId,
        chapterId,
        notify: false,
      );
      try {
        AiBookProofread.resetForBook(widget.bookId);
      } catch (_) {}
      try {
        await clearStatus;
      } catch (_) {}
      if (!mounted || _chapter.itemId != chapterId) return;
      await AudioPlaybackScope.stopSystemTtsForBook(context, widget.bookId);
      if (!mounted || _chapter.itemId != chapterId) return;
      await _load();
    } catch (e) {
      if (mounted) _showMessage('正文保存失败：$e');
    } finally {
      _changingChapter = wasChangingChapter;
    }
  }
}
