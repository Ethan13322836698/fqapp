import 'package:material_ui/material_ui.dart';

import '../../services/app_theme.dart';
import '../home/home_design.dart';
import '../wenku/src/app_haptics.dart';

/// Miuix (HyperOS) 风格胶囊开关：50×28dp 轨道 + 20dp 圆形白滑块，无外描边。
class MiuixSwitch extends StatefulWidget {
  const MiuixSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  State<MiuixSwitch> createState() => _MiuixSwitchState();
}

class _MiuixSwitchState extends State<MiuixSwitch> {
  bool _pressed = false;

  void _toggle() {
    final onChanged = widget.onChanged;
    if (onChanged == null) return;
    AppHaptics.play(context, HapticCue.selection);
    onChanged(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final enabled = widget.onChanged != null;
    final dark = palette.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);

    final Color trackColor;
    if (widget.value) {
      if (!enabled) {
        trackColor = dark
            ? const Color(0xFF253E64)
            : const Color(0xFFC2D9FF);
      } else {
        trackColor = dark
            ? const Color(0xFF277AF7)
            : AppTheme.miuixAccentVibrant;
      }
    } else {
      if (!enabled) {
        trackColor = dark
            ? const Color(0xFF3F3F3F)
            : const Color(0xFFF0F0F0);
      } else {
        trackColor = dark
            ? const Color(0xFF434343)
            : const Color(0xFFE0E0E0);
      }
    }

    final Color thumbColor = enabled
        ? Colors.white
        : (dark ? const Color(0xFF797979) : const Color(0xFFFCFCFC));

    return Semantics(
      label: widget.semanticLabel,
      toggled: widget.value,
      enabled: enabled,
      onTap: enabled ? _toggle : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _toggle : null,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 50, minHeight: 48),
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: 50,
              height: 28,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: AnimatedAlign(
                duration: duration,
                curve: Curves.easeOutCubic,
                alignment: widget.value
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 120),
                  curve: Curves.easeOutCubic,
                  width: _pressed ? 22 : 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: thumbColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
