import 'dart:async';

import 'package:badgemagic/constants.dart';
import 'package:badgemagic/models/speed.dart';
import 'package:badgemagic/others/community_badge_converter.dart';
import 'package:badgemagic/view/widgets/badge_paint.dart';
import 'package:material_ui/material_ui.dart';

/// Plays the frames of a design on a small badge.
class BadgeFramesPreview extends StatefulWidget {
  final BadgeFrames frames;
  final Speed speed;

  const BadgeFramesPreview({
    super.key,
    required this.frames,
    required this.speed,
  });

  @override
  State<BadgeFramesPreview> createState() => _BadgeFramesPreviewState();
}

class _BadgeFramesPreviewState extends State<BadgeFramesPreview> {
  Timer? _timer;
  int _frame = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _startTimer();
  }

  @override
  void didUpdateWidget(BadgeFramesPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.frames != widget.frames) _frame = 0;
    if (oldWidget.frames != widget.frames || oldWidget.speed != widget.speed) {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (widget.frames.length < 2 || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final duration = Duration(
        microseconds: aniSpeedStrategy(Speed.getIntValue(widget.speed)));
    _timer = Timer.periodic(duration, (_) {
      setState(() => _frame = (_frame + 1) % widget.frames.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: BadgePaint(grid: widget.frames[_frame]),
      ),
    );
  }
}
