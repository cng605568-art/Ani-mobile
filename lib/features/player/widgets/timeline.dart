import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/format.dart';
import '../../../data/models/skip_interval.dart';

/// Scrub bar with buffered range, AniSkip segments and tabular timestamps:
/// `14:22 ━━━━━━━━━●────────── 23:40`
class PlayerTimeline extends StatefulWidget {
  const PlayerTimeline({
    super.key,
    required this.player,
    required this.skips,
    required this.onSeek,
    this.onInteraction,
  });

  final Player player;
  final List<SkipInterval> skips;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onInteraction;

  @override
  State<PlayerTimeline> createState() => _PlayerTimelineState();
}

class _PlayerTimelineState extends State<PlayerTimeline> {
  late Duration _position = widget.player.state.position;
  late Duration _duration = widget.player.state.duration;
  late Duration _buffer = widget.player.state.buffer;
  double? _drag;
  final List<StreamSubscription<Duration>> _subs = [];

  @override
  void initState() {
    super.initState();
    _subs.addAll([
      widget.player.stream.position.listen((v) {
        if (_drag == null && mounted) setState(() => _position = v);
      }),
      widget.player.stream.duration.listen((v) {
        if (mounted) setState(() => _duration = v);
      }),
      widget.player.stream.buffer.listen((v) {
        if (mounted) setState(() => _buffer = v);
      }),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  double _fraction(Duration d) {
    if (_duration <= Duration.zero) return 0;
    return (d.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0).toDouble();
  }

  void _dragTo(double dx, double width) {
    widget.onInteraction?.call();
    setState(() => _drag = (dx / width).clamp(0.0, 1.0).toDouble());
  }

  void _commit() {
    final f = _drag;
    if (f == null) return;
    final target = Duration(milliseconds: (_duration.inMilliseconds * f).round());
    setState(() {
      _drag = null;
      _position = target;
    });
    widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _drag != null
        ? Duration(milliseconds: (_duration.inMilliseconds * _drag!).round())
        : _position;
    final timeStyle = AppType.mono(size: 11, color: AppColors.text, weight: FontWeight.w500);

    return Row(
      children: [
        SizedBox(width: 62, child: Text(formatClock(shown), style: timeStyle)),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) => _dragTo(d.localPosition.dx, c.maxWidth),
              onHorizontalDragUpdate: (d) => _dragTo(d.localPosition.dx, c.maxWidth),
              onHorizontalDragEnd: (_) => _commit(),
              onTapDown: (d) => _dragTo(d.localPosition.dx, c.maxWidth),
              onTapUp: (_) => _commit(),
              child: SizedBox(
                height: 30,
                child: CustomPaint(
                  painter: _TimelinePainter(
                    played: _drag ?? _fraction(_position),
                    buffered: _fraction(_buffer),
                    skips: [
                      for (final s in widget.skips) (_fraction(s.start), _fraction(s.end)),
                    ],
                    accent: context.accent,
                    dragging: _drag != null,
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 62,
          child: Text(
            _duration > Duration.zero ? formatClock(_duration) : '--:--',
            textAlign: TextAlign.right,
            style: AppType.mono(size: 11, color: AppColors.muted),
          ),
        ),
      ],
    );
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.played,
    required this.buffered,
    required this.skips,
    required this.accent,
    required this.dragging,
  });

  final double played;
  final double buffered;
  final List<(double, double)> skips;
  final Color accent;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final h = dragging ? 4.0 : 2.0;
    final y = size.height / 2 - h / 2;
    final w = size.width;
    final paint = Paint();

    paint.color = AppColors.hairlineStrong;
    canvas.drawRect(Rect.fromLTWH(0, y, w, h), paint);

    paint.color = AppColors.buffered;
    canvas.drawRect(Rect.fromLTWH(0, y, w * buffered, h), paint);

    // AniSkip windows as faint segments above the track.
    paint.color = AppColors.muted.withValues(alpha: 0.55);
    for (final (start, end) in skips) {
      if (end <= start) continue;
      canvas.drawRect(Rect.fromLTWH(w * start, y - 3, w * (end - start), 1.5), paint);
    }

    paint.color = accent;
    canvas.drawRect(Rect.fromLTWH(0, y, w * played, h), paint);

    final knob = dragging ? 12.0 : 8.0;
    final cx = (w * played).clamp(knob / 2, w - knob / 2).toDouble();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, size.height / 2), width: knob, height: knob),
        const Radius.circular(2),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.played != played ||
      old.buffered != buffered ||
      old.dragging != dragging ||
      old.accent != accent ||
      old.skips.length != skips.length;
}
