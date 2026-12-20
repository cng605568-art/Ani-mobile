import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/typography.dart';

/// Primary play trigger: the only filled, accent-coloured button style.
class AccentButton extends StatelessWidget {
  const AccentButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.expand = false,
    this.height = 44,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final fg = context.onAccent;
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 17, color: fg), const SizedBox(width: 8)],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: AppType.mono(size: 12, weight: FontWeight.w700, color: fg, letterSpacing: 1),
          ),
        ),
      ],
    );
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Material(
        color: context.accent,
        borderRadius: AppRadii.controlRadius,
        child: InkWell(
          borderRadius: AppRadii.controlRadius,
          onTap: onTap == null
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  onTap!();
                },
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Secondary action: transparent with a 1px hairline border.
class HairlineButton extends StatelessWidget {
  const HairlineButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.trailing,
    this.active = false,
    this.expand = false,
    this.height = 44,
  });

  final String label;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Shows the outline in the accent colour (e.g. a running download).
  final bool active;
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final border = active ? context.accent.withValues(alpha: 0.7) : AppColors.hairlineStrong;
    final fg = onTap == null ? AppColors.faint : AppColors.text;
    return Material(
      color: AppColors.canvas,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.controlRadius, side: BorderSide(color: border)),
      child: InkWell(
        borderRadius: AppRadii.controlRadius,
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 8)],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(size: 11.5, weight: FontWeight.w600, color: fg, letterSpacing: 0.9),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Square icon button with a generous hit target and no ripple blob.
class IconTap extends StatelessWidget {
  const IconTap({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 20,
    this.color = AppColors.text,
    this.tooltip,
    this.boxSize = 40,
    this.bordered = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final Color color;
  final String? tooltip;
  final double boxSize;
  final bool bordered;

  @override
  Widget build(BuildContext context) {
    Widget child = Material(
      type: MaterialType.transparency,
      shape: bordered
          ? const RoundedRectangleBorder(
              borderRadius: AppRadii.controlRadius,
              side: BorderSide(color: AppColors.hairline),
            )
          : const RoundedRectangleBorder(borderRadius: AppRadii.controlRadius),
      child: InkWell(
        borderRadius: AppRadii.controlRadius,
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: SizedBox.square(
          dimension: boxSize,
          child: Icon(icon, size: size, color: onTap == null ? AppColors.faint : color),
        ),
      ),
    );
    if (tooltip != null) child = Tooltip(message: tooltip!, child: child);
    return child;
  }
}

/// Selectable monospace chip used for filters (`SUB`, `DUB`, `TV`).
class MonoChip extends StatelessWidget {
  const MonoChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.canvas : AppColors.muted;
    return Material(
      color: selected ? AppColors.text : AppColors.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.badgeRadius,
        side: BorderSide(color: selected ? AppColors.text : AppColors.hairlineStrong),
      ),
      child: InkWell(
        borderRadius: AppRadii.badgeRadius,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 6)],
              Text(label, style: AppType.mono(size: 10.5, weight: FontWeight.w600, color: fg, letterSpacing: 1)),
            ],
          ),
        ),
      ),
    );
  }
}
