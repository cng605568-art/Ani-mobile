import 'package:material_ui/material_ui.dart';

import '../constants/app_colors.dart';
import '../theme/typography.dart';
import 'buttons.dart';

/// Monochrome icon, terse mono title, one line of body, optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: Gap.xl, vertical: compact ? Gap.lg : Gap.xxl * 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: AppRadii.controlRadius,
              border: Border.all(color: AppColors.hairline),
            ),
            child: Icon(icon, size: 20, color: AppColors.muted),
          ),
          const SizedBox(height: Gap.lg),
          Text(title, textAlign: TextAlign.center, style: AppType.mono(size: 11.5, weight: FontWeight.w600, color: AppColors.text, letterSpacing: 1.1)),
          if (message != null) ...[
            const SizedBox(height: Gap.sm),
            Text(message!, textAlign: TextAlign.center, style: AppType.body(size: 13, color: AppColors.muted)),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: Gap.lg),
            HairlineButton(label: actionLabel!, onTap: onAction, height: 38),
          ],
        ],
      ),
    );
  }
}
