import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/format.dart';
import '../playback_controller.dart';

/// Touch surface over the video:
/// * tap: toggle controls
/// * double-tap left / right third: -10s / +10s, centre: play/pause
/// * vertical drag: volume 0–200%
/// * horizontal drag: scrub with a preview HUD
class PlayerGestureLayer extends StatefulWidget {
  const PlayerGestureLayer({super.key, required this.controller, required this.onToggleControls, required this.onInteraction});

  final PlaybackController controller;
  final VoidCallback onToggleControls;
  final VoidCallback onInteraction;

  @override
  State<PlayerGestureLayer> createState() => _PlayerGestureLayerState();
}

class _PlayerGestureLayerState extends State<PlayerGestureLayer> {
  final ValueNotifier<String?> _hud = ValueNotifier(null);
  final ValueNotifier<double?> _hudBar = ValueNotifier(null);
  Offset _doubleTapAt = Offset.zero;

  double _volumeStart = 100;
  double _volumeDrag = 0;

  Duration _seekStart = Duration.zero;
  Duration _seekTarget = Duration.zero;

  @override
  void dispose() {
    _hud.dispose();
    _hudBar.dispose();
    super.dispose();
  }

  void _flash(String text, {double? bar}) {
    _hud.value = text;
    _hudBar.value = bar;
  }

  void _clearHud() {
    Future<void>.delayed(const Duration(milliseconds: 550), () {
      if (mounted) {
        _hud.value = null;
        _hudBar.value = null;
      }
    });
  }

  void _onDoubleTap(Size size) {
    final x = _doubleTapAt.dx;
    final c = widget.controller;
    HapticFeedback.selectionClick();
    if (x < size.width / 3) {
      c.seekRelative(const Duration(seconds: -10));
      _flash('-10S');
    } else if (x > size.width * 2 / 3) {
      c.seekRelative(const Duration(seconds: 10));
      _flash('+10S');
    } else {
      c.togglePlay();
      _flash(c.player.state.playing ? 'PAUSE' : 'PLAY');
    }
    _clearHud();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onToggleControls,
                onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
                onDoubleTap: () => _onDoubleTap(size),
                onVerticalDragStart: (_) {
                  widget.onInteraction();
                  _volumeStart = c.ui.value.volume;
                  _volumeDrag = 0;
                },
                onVerticalDragUpdate: (d) {
                  _volumeDrag -= d.delta.dy;
                  final v = (_volumeStart + _volumeDrag / (size.height * 0.75) * 200).clamp(0.0, 200.0).toDouble();
                  c.setVolume(v);
                  _flash('VOL ${v.round()}%', bar: v / 200);
                },
                onVerticalDragEnd: (_) => _clearHud(),
                onHorizontalDragStart: (_) {
                  widget.onInteraction();
                  _seekStart = c.player.state.position;
                  _seekTarget = _seekStart;
                },
                onHorizontalDragUpdate: (d) {
                  final duration = c.player.state.duration;
                  final deltaMs = (d.delta.dx / size.width) * 90000;
                  var target = _seekTarget + Duration(milliseconds: deltaMs.round());
                  if (target < Duration.zero) target = Duration.zero;
                  if (duration > Duration.zero && target > duration) target = duration;
                  _seekTarget = target;
                  final diff = target - _seekStart;
                  final sign = diff.isNegative ? '-' : '+';
                  _flash('$sign${formatClock(diff.abs())}  →  ${formatClock(target)}');
                },
                onHorizontalDragEnd: (_) {
                  c.seekTo(_seekTarget);
                  _clearHud();
                },
              ),
            ),
            IgnorePointer(
              child: Center(
                child: ValueListenableBuilder<String?>(
                  valueListenable: _hud,
                  builder: (context, text, _) => AnimatedOpacity(
                    opacity: text == null ? 0 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: text == null
                        ? const SizedBox.shrink()
                        : Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xD9000000),
                              borderRadius: AppRadii.controlRadius,
                              border: Border.all(color: AppColors.hairlineStrong),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(text, style: AppType.mono(size: 14, weight: FontWeight.w700, color: AppColors.text)),
                                ValueListenableBuilder<double?>(
                                  valueListenable: _hudBar,
                                  builder: (context, bar, _) => bar == null
                                      ? const SizedBox.shrink()
                                      : Padding(
                                          padding: const EdgeInsets.only(top: 8),
                                          child: SizedBox(
                                            width: 120,
                                            height: 2,
                                            child: Stack(
                                              children: [
                                                const Positioned.fill(child: ColoredBox(color: AppColors.hairlineStrong)),
                                                SizedBox(
                                                  width: 120 * bar.clamp(0.0, 1.0).toDouble(),
                                                  height: 2,
                                                  child: ColoredBox(color: bar > 0.5 ? context.accent : AppColors.text),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
