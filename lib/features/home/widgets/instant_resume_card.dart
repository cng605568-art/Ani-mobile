import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/settings_repository.dart';
import '../../../core/storage/watch_history_repository.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/ani_switch.dart';
import '../../../core/widgets/primitives.dart';
import '../../../core/utils/format.dart';
import '../../../data/models/episode_model.dart';

/// The prominent-but-minimal Instant Resume toggle (`ani-cli -c` on mobile).
class InstantResumeCard extends ConsumerWidget {
  const InstantResumeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(settingsProvider.select((s) => s.instantResumeOnLaunch));
    ref.watch(watchHistoryProvider);
    final last = ref.read(watchHistoryProvider.notifier).lastWatched();

    final String subtitle;
    if (last == null) {
      subtitle = 'Cold launch skips Home and reopens your last episode at the exact second.';
    } else {
      final p = last.lastProgress;
      final at = p == null ? '' : ' at ${formatClock(p.position)}';
      subtitle = 'Cold launch reopens ${formatEpisode(last.lastEpisode)} of ${last.anime.title}$at.';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(Gap.md, Gap.md, Gap.xs, Gap.md),
        decoration: BoxDecoration(
          color: AppColors.surface1,
          borderRadius: AppRadii.controlRadius,
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                borderRadius: AppRadii.controlRadius,
                border: Border.all(color: AppColors.hairlineStrong),
              ),
              child: const Icon(LucideIcons300.squareTerminal, size: 17, color: AppColors.text),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('INSTANT RESUME', style: AppType.mono(size: 11, weight: FontWeight.w700, color: AppColors.text, letterSpacing: 1.1)),
                      const SizedBox(width: Gap.sm),
                      const MonoBadge('-C'),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.sans(size: 12, color: AppColors.muted, weight: FontWeight.w400),
                  ),
                ],
              ),
            ),
            AniSwitch(
              value: enabled,
              onChanged: (v) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(instantResumeOnLaunch: v)),
            ),
          ],
        ),
      ),
    );
  }
}
