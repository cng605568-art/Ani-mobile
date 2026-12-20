import 'package:material_ui/material_ui.dart';

import '../constants/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/typography.dart';

/// 1px horizontal separator.
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.indent = 0, this.color = AppColors.hairline});

  final double indent;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: color)),
    );
  }
}

/// Small monospace tag in a hairline box: `SUB`, `1080P`, `HLS`.
class MonoBadge extends StatelessWidget {
  const MonoBadge(this.text, {super.key, this.accent = false, this.filled = false, this.color});

  final String text;
  final bool accent;
  final bool filled;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? (accent ? context.accent : AppColors.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2.5),
      decoration: BoxDecoration(
        color: filled ? tint : null,
        borderRadius: AppRadii.badgeRadius,
        border: Border.all(color: filled ? tint : (accent ? tint : AppColors.hairlineStrong)),
      ),
      child: Text(
        text,
        style: AppType.mono(
          size: 9.5,
          weight: FontWeight.w600,
          color: filled ? (accent ? context.onAccent : AppColors.canvas) : tint,
          letterSpacing: 0.8,
          height: 1,
        ),
      ),
    );
  }
}

/// Live status dot (airing, active download, playing). Uses the accent.
class StatusDot extends StatefulWidget {
  const StatusDot({super.key, this.size = 6, this.pulse = false, this.color});

  final double size;
  final bool pulse;
  final Color? color;

  @override
  State<StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<StatusDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(StatusDot old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.pulse && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.accent;
    return FadeTransition(
      opacity: widget.pulse ? Tween<double>(begin: 0.35, end: 1).animate(_c) : const AlwaysStoppedAnimation<double>(1),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// Thin 1.5px spinner in the accent colour.
class ThinSpinner extends StatelessWidget {
  const ThinSpinner({super.key, this.size = 18, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(
        strokeWidth: 1.5,
        color: color ?? context.accent,
        strokeCap: StrokeCap.square,
      ),
    );
  }
}

/// `TRENDING ──────────── 36`
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.label, {super.key, this.trailing, this.padding});

  final String label;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(Gap.lg, Gap.xl, Gap.lg, Gap.md),
      child: Row(
        children: [
          Text(label, style: AppType.label()),
          const SizedBox(width: Gap.md),
          const Expanded(child: Hairline()),
          if (trailing != null) ...[const SizedBox(width: Gap.md), trailing!],
        ],
      ),
    );
  }
}

/// Placeholder block with a gentle opacity pulse (no shimmer gradients).
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.width, this.height, this.radius = AppRadii.control});

  final double? width;
  final double? height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1).animate(_c),
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// Thin progress line: accent fill on a hairline track.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.height = 2, this.color});

  final double value;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, c) => Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: AppColors.hairlineStrong)),
            SizedBox(
              width: c.maxWidth * value.clamp(0.0, 1.0).toDouble(),
              height: height,
              child: ColoredBox(color: color ?? context.accent),
            ),
          ],
        ),
      ),
    );
  }
}
