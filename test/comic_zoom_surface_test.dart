import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/widgets/comic/comic_zoom_surface.dart';
import 'package:material_ui/material_ui.dart';

Widget _reader(ScrollController scroll, {int identity = 1}) => MaterialApp(
  home: Scaffold(
    body: ComicZoomSurface(
      identity: identity,
      child: ListView(
        controller: scroll,
        children: const [SizedBox(height: 4000)],
      ),
    ),
  ),
);

Matrix4 _matrix(WidgetTester tester) => tester
    .widget<Transform>(find.byKey(const ValueKey('comic-inline-zoom')))
    .transform;

void main() {
  testWidgets('1 倍时先横移再上滑仍由条漫滚动处理', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_reader(scroll));
    final finger = await tester.startGesture(const Offset(300, 350));
    await finger.moveBy(const Offset(56, 0));
    await finger.moveBy(const Offset(0, -56));
    await finger.moveBy(const Offset(0, -100));
    await finger.up();
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    expect(_matrix(tester).isIdentity(), isTrue);
  });

  testWidgets('第三根手指不应冻结双指缩放或干扰抬手后的平移', (t) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(_reader(scroll));
    final left = await t.startGesture(const Offset(350, 300), pointer: 1);
    final right = await t.startGesture(const Offset(450, 300), pointer: 2);
    final extra = await t.startGesture(const Offset(300, 100), pointer: 3);
    await left.moveBy(const Offset(-100, 0));
    await t.pump();
    expect(_matrix(t).getMaxScaleOnAxis(), 2);
    await right.up();
    await extra.moveBy(const Offset(60, 80));
    await left.moveBy(const Offset(20, 30));
    await t.pump();
    expect(_matrix(t).getMaxScaleOnAxis(), 2);
    expect(scroll.offset, 0);
    await left.up();
    await extra.up();
  });

  for (final cancel in [false, true]) {
    testWidgets(cancel ? '取消双指手势后残留手指不再移动画面' : '切换阅读内容时中断仍按住的双指', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(_reader(scroll));
      final left = await tester.startGesture(
        const Offset(350, 300),
        pointer: 1,
      );
      final right = await tester.startGesture(
        const Offset(450, 300),
        pointer: 2,
      );
      await left.moveBy(const Offset(-100, 0));
      await tester.pump();
      expect(_matrix(tester).getMaxScaleOnAxis(), 2);
      if (cancel) {
        await left.cancel();
      } else {
        await tester.pumpWidget(_reader(scroll, identity: 2));
        expect(_matrix(tester).isIdentity(), isTrue);
      }
      final before = _matrix(tester);
      await right.moveBy(const Offset(100, 100));
      await tester.pump();
      expect(_matrix(tester), before);
      if (!cancel) {
        await left.up();
      }
      await right.up();
      if (cancel) {
        await tester.tap(find.byTooltip('还原缩放'));
        await tester.pump();
      }
      await tester.dragFrom(const Offset(300, 350), const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(_matrix(tester).isIdentity(), isTrue);
    });
  }
}
