import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_colors.dart';
import '../theme/typography.dart';

/// A row of joined monospace segments: `[1080P][720P][480P][360P]`.
class MonoSegmented<T> extends StatelessWidget {
  const MonoSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.labelOf,
    required this.onChanged,
  });

  final List<T> options;
  final T value;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      decoration: BoxDecoration(
        borderRadius: AppRadii.controlRadius,
        border: Border.all(color: AppColors.hairlineStrong),
      ),
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 1, height: double.infinity, child: ColoredBox(color: AppColors.hairlineStrong)),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (options[i] == value) return;
                  HapticFeedback.lightImpact();
                  onChanged(options[i]);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  alignment: Alignment.center,
                  color: options[i] == value ? AppColors.text : const Color(0x00000000),
                  child: Text(
                    labelOf(options[i]),
                    style: AppType.mono(
                      size: 10.5,
                      weight: FontWeight.w600,
                      letterSpacing: 0.8,
                      color: options[i] == value ? AppColors.canvas : AppColors.muted,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
