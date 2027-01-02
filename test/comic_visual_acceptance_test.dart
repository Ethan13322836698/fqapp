import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/models/chapter_media.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/comic_reader_page.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/widgets/comic/comic_floating_panel.dart';
import 'package:fqapp/widgets/comic/comic_scrubber.dart';
import 'package:fqapp/widgets/home/home_design.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });
  tearDown(() {
    einkModeNotifier.value = false;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  for (final ink in [false, true]) {
    testWidgets('320dp 大字顶栏保留标题与操作入口，墨水屏=$ink', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 700);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      einkModeNotifier.value = ink;
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.createTheme(Brightness.light, einkMode: ink),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: _reader((_) => Completer<List<ComicImage>>().future),
        ),
      );
      await t.pump();
      expect(t.getSize(find.text('第一话')).width, greaterThan(0));
      expect(find.byTooltip('更多漫画操作'), findsOneWidget);
      expect(find.byTooltip('目录').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('悬浮底栏的缩略图应实际绘制在面板上方', (t) async {
    final capture = GlobalKey();
    final image = _testImage(8, 8);
    addTearDown(image.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: capture,
            child: ColoredBox(
              color: Colors.white,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ComicFloatingPanel(
                  child: ComicScrubber(
                    pages: List.generate(
                      6,
                      (i) => ComicImage(url: 'memory://$i'),
                    ),
                    start: 0,
                    count: 6,
                    page: 0,
                    onSeek: (_) {},
                    providerFactory: (_) => _ImageProvider(image),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final track = t.getRect(find.byKey(const Key('comic-scrub')));
    final gesture = await t.startGesture(
      track.centerLeft + const Offset(10, 0),
    );
    await gesture.moveTo(track.centerLeft + const Offset(60, 0));
    await t.pump();
    await gesture.moveTo(track.center);
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();
    final thumbnail = find.descendant(
      of: find.byKey(const Key('comic-preview')),
      matching: find.byType(Image),
    );
    final boundary =
        capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final at = boundary.globalToLocal(t.getCenter(thumbnail));
    final rgb = await t.runAsync(() async {
      final bitmap = await boundary.toImage();
      try {
        final pixels = await bitmap.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return pixels!.getUint32(
          (at.dy.floor() * bitmap.width + at.dx.floor()) * 4,
        );
      } finally {
        bitmap.dispose();
      }
    });
    await gesture.up();
    await t.pumpAndSettle();
    expect(rgb, 0xFF00FFFF);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('超长和超宽图片在条漫中限制布局范围，末页可见且不裁图', (t) async {
    SharedPreferences.setMockInitialValues({'comic_reader_continuous': false});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 700);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final tall = _testImage(8, 2048);
    final wide = _testImage(2048, 8);
    addTearDown(tall.dispose);
    addTearDown(wide.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: _reader(
          (_) async => const [
            ComicImage(url: 'memory://tall', width: 8, height: 2048),
            ComicImage(url: 'memory://wide', width: 2048, height: 8),
          ],
          provider: (page) =>
              _ImageProvider(page.url.endsWith('wide') ? wide : tall),
        ),
      ),
    );
    await t.pumpAndSettle();
    final first = find.byKey(const ValueKey('comic-image-1-0'));
    final last = find.byKey(const ValueKey('comic-image-1-1'));
    expect(t.getSize(first).height, t.getSize(first).width * 100);
    final scroll = t
        .widget<CustomScrollView>(
          find.byKey(const ValueKey('comic-reader-pages')),
        )
        .controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(t.getSize(last).height, 96);
    expect(
      t
          .widget<Image>(
            find.descendant(of: last, matching: find.byType(Image)),
          )
          .fit,
      BoxFit.contain,
    );
    expect(find.text('第 2 / 2 页'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final dark in [true, false]) {
    testWidgets('应用与纸色相反时章末重试提示仍有独立底色，深色应用=$dark', (t) async {
      SharedPreferences.setMockInitialValues({
        'comic_reader_paper': dark ? 'light' : 'dark',
        'comic_reader_default_reading_mode': 'pageLeftToRight',
      });
      final image = _testImage(8, 8);
      addTearDown(image.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.createTheme(
            dark ? Brightness.dark : Brightness.light,
          ),
          home: _reader((chapter) async {
            if (chapter.itemId != 'a') throw StateError('offline');
            return const [
              ComicImage(url: 'memory://page', width: 8, height: 8),
            ];
          }, image: image),
        ),
      );
      await t.pumpAndSettle();
      final pager = t.widget<PageView>(
        find.byKey(const ValueKey('comic-reader-paged-view')),
      );
      pager.controller!.jumpToPage(1);
      await t.pumpAndSettle();
      final label = find.text('下一章加载失败');
      final context = t.element(label);
      final canvas = context.findAncestorWidgetOfExactType<ColoredBox>();
      expect(canvas?.color, HomePalette.of(context).canvas);
      expect(find.text('重试下一章').hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}

Widget _reader(
  ComicChapterLoader loader, {
  ui.Image? image,
  ComicImageProviderFactory? provider,
}) => ComicReaderPage(
  bookId: 'comic-visual',
  title: '漫画',
  startIndex: 0,
  chapters: [
    Chapter(itemId: 'a', title: '第一话', volumeName: ''),
    Chapter(itemId: 'b', title: '第二话', volumeName: ''),
  ],
  readerStore: MemoryReaderStore(),
  cache: MemoryChapterCache(),
  chapterLoader: loader,
  imageProviderFactory:
      provider ?? (image == null ? null : (_) => _ImageProvider(image)),
);

ui.Image _testImage(int width, int height) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xFFFF00FF), ui.BlendMode.src);
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(width, height);
  } finally {
    picture.dispose();
  }
}

class _ImageProvider extends ImageProvider<_ImageProvider> {
  const _ImageProvider(this.image);
  final ui.Image image;
  @override
  Future<_ImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
    _ImageProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    Future.value(ImageInfo(image: image.clone())),
  );
}
