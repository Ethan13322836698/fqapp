import 'dart:ui' show ImageFilter;
import 'package:material_ui/material_ui.dart';
import '../home/home_design.dart';

class ComicFloatingPanel extends StatelessWidget {
  const ComicFloatingPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final opaque = palette.eink || MediaQuery.highContrastOf(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(opaque ? 12 : 24),
      side: BorderSide(color: palette.line),
    );
    final content = ColoredBox(
      color: opaque ? palette.canvas : palette.canvas.withValues(alpha: .90),
      child: const SizedBox.expand(),
    );
    // Clip the frosted background only. The scrubber paints its preview
    // above the panel and must be able to overflow into the reading area.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Material(
            shape: shape,
            color: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            elevation: opaque ? 0 : 6,
            shadowColor: Colors.black38,
            child: opaque
                ? content
                : BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: content,
                  ),
          ),
        ),
        Material(type: MaterialType.transparency, child: child),
      ],
    );
  }
}
