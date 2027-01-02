import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../home/home_design.dart';
import '../../services/reader_device.dart';

/// Page numbers are relative to the current chapter, even in a joined strip.
class ComicStatusCapsule extends StatefulWidget {
  const ComicStatusCapsule({
    super.key,
    required this.page,
    required this.count,
  });

  final int page;
  final int count;

  @override
  State<ComicStatusCapsule> createState() => _ComicStatusCapsuleState();
}

class _ComicStatusCapsuleState extends State<ComicStatusCapsule> {
  Timer? _timer;
  ReaderDeviceStatus? _status;

  Future<void> _update() async {
    final status = await ReaderDevice.comicStatus();
    if (mounted) setState(() => _status = status);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_update());
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_update()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = HomePalette.of(context).eink;
    final color = ink ? Colors.black : Colors.white;
    final time = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.now(), alwaysUse24HourFormat: true);
    final battery = _status?.battery;
    final charging = _status?.charging == true;
    final power = battery == null
        ? ''
        : '   ·   ${charging ? "⚡" : ""}$battery%';
    return IgnorePointer(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: ink ? Colors.white : const Color(0xCD16171A),
          shape: StadiumBorder(
            side: ink ? const BorderSide() : BorderSide.none,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            '$time$power   ·   ${widget.page} / ${widget.count}',
            semanticsLabel:
                '$time$power，第 ${widget.page} 页，共 ${widget.count} 页',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 12,
              height: 1.25,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
