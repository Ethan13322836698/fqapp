part of '../reader_page.dart';

/// The scrolling reader body and its overlays.
extension _ReaderPageContent on _ReaderPageState {
  // The first frame and the pager must agree on whether this turn animates.
  // System motion preferences affect reader controls, not explicit page turns.
  ({ReaderPageTurnStyle style, bool instantSwipe}) _pageTurnFor(
    ReaderThemePreset preset,
  ) {
    final style = _preferences.pageTurnStyle;
    // A custom palette can mask the saved e-ink preset for shader effects.
    final eink =
        preset.isEink ||
        (style.usesPageShader && _preferences.themePreset.isEink);
    final instantSwipe = einkEffectiveInstantSwipe(
      eink: eink,
      instantSwipeTurn: _preferences.instantSwipeTurn,
    );
    return (
      style: instantSwipe ? ReaderPageTurnStyle.none : style,
      instantSwipe: instantSwipe,
    );
  }

  Widget _loadingChapter(ReaderThemePreset preset) {
    final palette = preset.paletteOf(context);
    final spinner = CircularProgressIndicator(color: palette.accentColor);
    if (widget.onSwitchBookSource == null || _chapters.isEmpty) {
      return Center(child: spinner);
    }
    final badge = _shelfEntry.badge;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _chapter.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: palette.textColor),
              ),
              if (badge.isNotEmpty)
                Text(
                  '当前书源 · $badge',
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: palette.textColor),
                ),
              const SizedBox(height: 16),
              spinner,
              const SizedBox(height: 12),
              Text('正在加载正文', style: TextStyle(color: palette.textColor)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(ReaderThemePreset preset, EdgeInsets windowPadding) {
    final epubWindow = _epubPreparedWindow;
    if (_nativeEpub && _loading && epubWindow != null) {
      return LayoutBuilder(
        builder: (context, constraints) => _withEpubLayoutNotice(
          _buildEpubContent(
            epubWindow.active.chapter.layout,
            preset,
            windowPadding,
            hold: true,
          ),
        ),
      );
    }
    final chapterTurn = _chapterTurnRequest;
    if ((_loading || _foregroundLayoutJob != null) && chapterTurn != null) {
      // Keep the outgoing page on screen while the neighbouring chapter loads
      // or its sliced layout is still being prepared, so the boundary slides
      // instead of flashing the loading spinner.
      return _buildChapterTurnHold(chapterTurn, preset);
    }
    if (_loading || _error != null) {
      final showError = !_loading && _error != null;
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (!_dismissDesktopPanels()) _toggleControls();
        },
        child: showError
            ? _errorView(textColor: preset.paletteOf(context).textColor)
            : _loadingChapter(preset),
      );
    }
    if (_replacement?.bodyIsEmpty(_chapter.title) == true) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('本章正文已被替换规则清空'),
            TextButton(
              onPressed: _showTextReplacement,
              child: const Text('编辑规则'),
            ),
            TextButton(
              onPressed: () async {
                try {
                  await _replacementStore.save(
                    enabled: false,
                    rules: _replacementStore.snapshot.rules,
                  );
                } catch (_) {
                  if (mounted) _showMessage('替换规则保存失败');
                }
              },
              child: const Text('停用正文替换'),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final prepared = _nativeEpub
            ? _prepareNativeEpubLayout(constraints)
            : _prepareLayout(constraints);
        // While a re-layout is being sliced keep the previous chapter on
        // screen instead of flashing a spinner and unmounting its scroll state.
        // Paged and scroll layouts share the same measured blocks/pages, so
        // only a text-direction change needs the fresh geometry before painting.
        final previous = _chapterLayout;
        final canHoldPrevious =
            previous != null &&
            previous.spec.isVertical ==
                (_displayPreferences.textLayoutMode ==
                    ReaderTextLayoutMode.vertical);
        final layout = prepared ?? (canHoldPrevious ? previous : null);
        if (layout == null) {
          final turn = _chapterTurnRequest;
          if (turn != null) {
            return _buildChapterTurnHold(turn, preset);
          }
          final job = _foregroundLayoutJob;
          if (job != null &&
              _paged &&
              _needsRestore &&
              _savedPosition == null &&
              !_requestedStartAtEnd &&
              _settingsPreviewSourceOffset == null &&
              previous == null &&
              job.spec.sameVisual(_readerLayoutSpec(constraints))) {
            return _buildFirstPagePreview(job, preset);
          }
          return Center(
            child: CircularProgressIndicator(
              key: const ValueKey('reader-layout-progress'),
              color: preset.paletteOf(context).accentColor,
            ),
          );
        }
        if (_nativeEpub) {
          return _withEpubLayoutNotice(
            _buildEpubContent(layout, preset, windowPadding),
          );
        }
        final pageTurn = _pageTurnFor(preset);
        final scope = _marksScopeFor(preset, layout);
        // 桌面端用鼠标中键定位到点中的那一句。Listener 读原始指针事件，
        // 不参与手势竞技场，所以和翻页、长按、选词都不冲突；移动端没有中键，
        // 仍走下面的双击。
        return Listener(
          onPointerDown: (event) {
            _autoReadPointers.add(event.pointer);
            if (!_paged && _autoRead.isRunning && !_autoRead.eink) {
              _pauseAutoReadForGesture();
            }
            if (event.buttons != kMiddleMouseButton) return;
            if (_doubleTapArmed) {
              _seekToTappedSentence(event.position);
            }
          },
          onPointerUp: _onAutoReadPointerEnd,
          onPointerCancel: _onAutoReadPointerEnd,
          child: GestureDetector(
            key: const ValueKey('reader-page-surface'),
            behavior: HitTestBehavior.translucent,
            onTapUp: (details) {
              if (isMediaDesktop &&
                  FocusManager.instance.primaryFocus != _desktopFocusNode) {
                _desktopFocusNode.requestFocus();
              }
              _clearLocationHighlight();
              if (_selection != null) {
                // A tap outside the selection cancels it without turning the
                // page — the official reader behaves the same.
                _closeSelectionBar(clearSelection: true);
                return;
              }
              if (_marksScope?.consumeMarkTap == true) {
                _marksScope!.consumeMarkTap = false;
                return;
              }
              if (_openReaderCharacterAt(details.globalPosition)) return;
              final edge = _menuSettings.tapEdgeInset(
                constraints.biggest.shortestSide,
              );
              if (details.localPosition.dx < edge ||
                  details.localPosition.dy < edge ||
                  details.localPosition.dx > constraints.maxWidth - edge ||
                  details.localPosition.dy > constraints.maxHeight - edge) {
                return;
              }
              _syncKeepLight();
              if (_dismissDesktopPanels()) return;
              final position = details.localPosition;
              final center =
                  position.dx >= constraints.maxWidth / 3 &&
                  position.dx <= constraints.maxWidth * 2 / 3 &&
                  position.dy >= constraints.maxHeight / 3 &&
                  position.dy <= constraints.maxHeight * 2 / 3;
              if (_autoRead.isActive && center) {
                unawaited(_showAutoReadSheet());
              } else if (_controlsVisible) {
                _toggleControls();
              } else {
                _handleTapZone(details.localPosition, constraints);
              }
            },
            // 听这本书时才挂双击（同章、跨章都行）：双击识别器会把普通单击推迟到
            // 300ms 超时后才响应，没在听书时别拖累翻页点按。
            onDoubleTapDown: _doubleTapArmed
                ? (details) => _seekToTappedSentence(details.globalPosition)
                : null,
            child: Stack(
              key: _selectionOverlayKey,
              children: [
                Positioned.fill(
                  child: ImageFiltered(
                    key: const ValueKey('reader-negative-brightness-filter'),
                    imageFilter: _readerWhitePointFilter(
                      _preferences.negativeBrightness,
                    ),
                    enabled: _preferences.negativeBrightness > 0,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: _contentBackgroundColor),
                        _paged
                            ? ReaderPagedView(
                                key: _pagedKey,
                                layout: layout,
                                pageIndex: _pageIndex,
                                hasPreviousChapter: _index > 0,
                                hasNextChapter: _index < _chapters.length - 1,
                                onPageChanged: _onPageChanged,
                                onBoundary: _pageBoundary,
                                onDragStart: _hideControlsOnDrag,
                                onTurnStart: _dismissPageBoundaryNotice,
                                autoReadProgress:
                                    _autoRead.isActive && !_autoRead.eink
                                    ? _autoReadProgress
                                    : null,
                                autoReadNextPage:
                                    _autoReadNextLayout?.pages.firstOrNull,
                                autoReadNextSpec: _autoReadNextLayout?.spec,
                                autoReadAccentColor: preset
                                    .paletteOf(context)
                                    .accentColor,
                                pageBackgroundBuilder: _buildPageBackground,
                                instantSwipe: pageTurn.instantSwipe,
                                turnStyle: pageTurn.style,
                                backgroundColor: _effectiveBackgroundColor,
                                bookmarkedPages: AppUiScope.isClassic(context)
                                    ? _bookmarkedPagesFor(layout)
                                    : const {},
                                bookmarkColor: preset
                                    .paletteOf(context)
                                    .selectionAccentColor,
                                endPage: _index == _chapters.length - 1
                                    ? _buildChapterEndPage(preset)
                                    : null,
                                onBookEnd: () {
                                  if (_autoReadCommitting) {
                                    _stopAutoReadAtBookEnd();
                                  } else if (_autoRead.isActive) {
                                    _resetAutoRead();
                                  }
                                },
                                chapterTurn: _chapterTurnRequest,
                                onChapterTurnCompleted: _onChapterTurnCompleted,
                                fullPageTurnController: _fullPageTurnController,
                                imageProviderFactory:
                                    widget.imageProviderFactory,
                                onParagraphLongPress: (block, position) =>
                                    unawaited(
                                      _onParagraphLongPress(block, position),
                                    ),
                                onParagraphLongPressMoveUpdate:
                                    _onParagraphLongPressMoveUpdate,
                                onParagraphLongPressEnd:
                                    _onParagraphLongPressEnd,
                                selectionScope: scope,
                                selection: _paintedSelection,
                                rangeUnderlines: _displayRangeUnderlines,
                                narrationRange: _narrationRange,
                              )
                            : _joined
                            ? _buildJoinedContent(layout, scope)
                            : _buildScrollContent(layout, scope),
                      ],
                    ),
                  ),
                ),
                if (isMediaDesktop)
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerSignal: _desktopFontWheel,
                      child: _desktopFontHint == null
                          ? null
                          : _desktopFontIndicator(),
                    ),
                  ),
                ..._selectionHandles(scope),
                ?_selectionBar(preset, windowPadding, constraints.biggest),
              ],
            ),
          ),
        );
      },
    );
  }

  // The partial layout has no authoritative page count or restore anchor.
  // Keep it outside the live pager, selection and progress persistence. A
  // back gesture still belongs to the route, as with the loading indicator.
  Widget _buildFirstPagePreview(
    _PreparedLayoutJob job,
    ReaderThemePreset preset,
  ) {
    final preview = job.preview ??= ValueNotifier<ReaderTextPage?>(
      job.builder.completedFirstPage,
    );
    final accent = preset.paletteOf(context).accentColor;
    return ValueListenableBuilder<ReaderTextPage?>(
      valueListenable: preview,
      builder: (context, page, _) {
        if (page == null) {
          return Center(child: CircularProgressIndicator(color: accent));
        }
        return IgnorePointer(
          key: const ValueKey('reader-first-page-preview'),
          child: ImageFiltered(
            imageFilter: _readerWhitePointFilter(
              _preferences.negativeBrightness,
            ),
            enabled: _preferences.negativeBrightness > 0,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: _contentBackgroundColor),
                ReaderPageContent(
                  page: page,
                  spec: job.spec,
                  imageProviderFactory: widget.imageProviderFactory,
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(
                    color: accent,
                    semanticsLabel: '正在排版本章，当前为首页预览',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildChapterTurnHold(
    ReaderChapterTurn chapterTurn,
    ReaderThemePreset preset,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: (details) {
        if (_dismissDesktopPanels()) return;
        if (!_preferences.pageTurnStyle.usesPageShader || _controlsVisible) {
          _toggleControls();
        } else {
          _handleTapZone(
            details.localPosition,
            BoxConstraints.tight(chapterTurn.spec.viewport),
          );
        }
      },
      child: ImageFiltered(
        key: const ValueKey('reader-negative-brightness-filter'),
        imageFilter: _readerWhitePointFilter(_preferences.negativeBrightness),
        enabled: _preferences.negativeBrightness > 0,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Filter the paper as well as the text, just like the live page.
            ColoredBox(color: _contentBackgroundColor),
            ReaderPageContent(
              page: chapterTurn.page,
              spec: chapterTurn.spec,
              imageProviderFactory: widget.imageProviderFactory,
            ),
            if (chapterTurn.bookmarked)
              ReaderBookmarkRibbon(
                key: const ValueKey('reader-bookmark-saved-ribbon'),
                color:
                    chapterTurn.bookmarkColor ??
                    preset.paletteOf(context).selectionAccentColor,
                textInset: chapterTurn.spec.horizontalPadding,
              ),
          ],
        ),
      ),
    );
  }

  Widget _withEpubLayoutNotice(Widget child) {
    if (_preferences.textLayoutMode != ReaderTextLayoutMode.vertical) {
      return child;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          top: 8,
          left: 12,
          right: 12,
          child: IgnorePointer(
            child: Semantics(
              label: 'EPUB 原书排版已保留；文字方向设置仅适用于重排纯文本。',
              liveRegion: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: .94),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Text(
                    'EPUB 原书排版已保留；竖排设置仅适用于重排纯文本。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScrollContent(
    ReaderChapterLayout layout,
    ReaderSelectionScope scope,
  ) {
    final spec = layout.spec;
    // The scroll list re-renders the measured span, so the bubble is already in
    // it. Its size still depends on this list's own constraints, and the
    // painter's placeholder was measured at spec.width — the same width, so the
    // two agree without a second measurement pass.
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth != 0) return false;
        if (notification is ScrollStartNotification) {
          // A new drag resets the bottom-overscroll accumulator, so only
          // one continuous-reading advance fires per drag past the end.
          _scrollOverscroll = 0;
          if (notification.dragDetails != null) {
            // Scrolling away cancels the selection (the official client keeps
            // it and repositions its toolbar after the scroll settles; here one
            // long press reselects instead).
            _closeSelectionBar(clearSelection: true);
            _hideControlsOnDrag();
          }
          return false;
        }
        if (notification is OverscrollNotification &&
            notification.dragDetails != null &&
            _preferences.continuousReading &&
            !_changingChapter &&
            !_loading) {
          // 连续阅读：滚动到底后继续往下拉，把下一章接上；滚到顶后继续
          // 往下拉，把上一章接上（落在上一章末尾）。章末按钮行仍在，
          // 点它一样能进上一章/下一章。Overscroll 带符号：底部为正、
          // 顶部为负；到不了的方向不累计，避免陈旧的累计量在反向时
          // 提前触发。
          final overscroll = notification.overscroll;
          final canAdvance = _index < _chapters.length - 1;
          final canRetreat = _index > 0;
          final advances = overscroll > 0;
          if ((advances && canAdvance) || (!advances && canRetreat)) {
            _scrollOverscroll += overscroll;
            if (_scrollOverscroll > 32) {
              _scrollOverscroll = 0;
              unawaited(_next(fromGesture: true));
            } else if (_scrollOverscroll < -32 &&
                !AppUiScope.isClassic(context)) {
              _scrollOverscroll = 0;
              unawaited(_prev(startAtEnd: true, fromGesture: true));
            }
          }
        }
        return false;
      },
      child: ListView.builder(
        key: const ValueKey('reader-paragraph-list'),
        controller: _scrollController,
        scrollDirection: spec.isVertical ? Axis.horizontal : Axis.vertical,
        reverse: spec.isVertical,
        padding: spec.isVertical
            ? EdgeInsets.fromLTRB(
                spec.paddingLeft,
                0,
                spec.paddingRight + 32,
                0,
              )
            : EdgeInsets.fromLTRB(
                spec.paddingLeft,
                spec.paddingTop,
                spec.paddingRight,
                spec.paddingBottom + 32,
              ),
        itemCount: layout.blocks.length + 1,
        // Exact extents let a distant saved text position restore in one frame;
        // a lazy variable-height list otherwise only estimates its scroll range.
        itemExtentBuilder: (index, _) => index < layout.blocks.length
            ? layout.blocks[index].lines.isEmpty
                  ? 0
                  : layout.blocks[index].height +
                        spec.spacingAfter(layout.blocks[index])
            : spec.isVertical
            ? spec.viewport.height
            : spec.footerHeight,
        itemBuilder: (context, itemIndex) {
          if (itemIndex < layout.blocks.length) {
            if (layout.blocks[itemIndex].lines.isEmpty) {
              return const SizedBox.shrink();
            }
            final block = layout.blocks[itemIndex];
            final content = ReaderBlockContent(
              block: block,
              spec: spec,
              imageProviderFactory: widget.imageProviderFactory,
              selectionScope: scope,
              selection: _paintedSelection,
              rangeUnderlines: _displayRangeUnderlines,
              narrationRange: _narrationRange,
              onParagraphLongPress: (block, position) =>
                  unawaited(_onParagraphLongPress(block, position)),
              onParagraphLongPressMoveUpdate: _onParagraphLongPressMoveUpdate,
              onParagraphLongPressEnd: _onParagraphLongPressEnd,
            );
            return spec.isVertical
                ? Padding(
                    padding: EdgeInsets.only(left: spec.spacingAfter(block)),
                    child: SizedBox(
                      width: block.height,
                      height: spec.viewport.height,
                      child: content,
                    ),
                  )
                : Padding(
                    padding: EdgeInsets.only(bottom: spec.spacingAfter(block)),
                    child: content,
                  );
          }
          final endCount = _ideas.chapterCommentsCount;
          final footer = Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(LucideIcons.chevron_left, size: 18),
                    label: const Text(
                      '上一章',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.4),
                    ),
                    onPressed: _index > 0 ? _prev : null,
                  ),
                ),
                const SizedBox(width: 16),
                if (_ideas.canOpenChapterComments)
                  OutlinedButton.icon(
                    key: const ValueKey('reader-scroll-chapter-comments'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => unawaited(
                      _showIdeas(focusParaIndex: _chapterEndParagraph()),
                    ),
                    icon: const Icon(LucideIcons.message_square, size: 18),
                    label: Text(
                      endCount > 0 ? '本章评论 $endCount' : '本章评论',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, height: 1.4),
                    ),
                  ),
                if (_ideas.canOpenChapterComments) const SizedBox(width: 16),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(LucideIcons.chevron_right, size: 18),
                    label: const Text(
                      '下一章',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, height: 1.4),
                    ),
                    onPressed: _index < _chapters.length - 1 ? _next : null,
                  ),
                ),
              ],
            ),
          );
          return spec.isVertical
              ? SizedBox(
                  width: spec.viewport.height,
                  height: spec.viewport.height,
                  child: Center(
                    child: RotatedBox(quarterTurns: 1, child: footer),
                  ),
                )
              : footer;
        },
      ),
    );
  }
}
