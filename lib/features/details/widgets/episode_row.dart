import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/primitives.dart';
import '../../../data/models/cached_episode.dart';
import '../../../data/models/episode_model.dart';
import '../../../data/models/watch_progress.dart';

/// One tabular row in the episode list:
/// `EP 05 │ Title                       │ 14:22 LEFT  [cache state]`
class EpisodeRow extends StatelessWidget {
  const EpisodeRow({
    super.key,
    required this.episode,
    required this.onTap,
    required this.onLongPress,
    this.progress,
    this.cached,
    this.isNextUp = false,
  });

  final EpisodeModel episode;
  final WatchProgress? progress;
  final CachedEpisode? cached;
  final bool isNextUp;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final watched = p != null && p.isFinished;
    final partial = (p != null && !p.isFinished && p.positionMs > 0) ? p : null;

    final sub = <String>[
      if (watched) 'WATCHED',
      if (partial != null) '${formatClock(partial.remaining)} LEFT',
      if (cached?.status == CacheStatus.done) 'OFFLINE${cached!.qualityLabel != null ? ' · ${cached!.qualityLabel}' : ''}',
      if (cached?.status == CacheStatus.failed) 'CACHE FAILED',
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: 9),
        decoration: BoxDecoration(
          color: isNextUp ? AppColors.surface1 : null,
          border: const Border(bottom: BorderSide(color: AppColors.hairline)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 56,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (isNextUp) ...[const StatusDot(size: 5), const SizedBox(width: 5)],
                      Text(
                        episode.label,
                        style: AppType.mono(
                          size: 11,
                          weight: isNextUp ? FontWeight.w700 : FontWeight.w500,
                          color: watched ? AppColors.faint : AppColors.text,
                        ),
                      ),
                    ],
                  ),
                  if (partial != null) ...[
                    const SizedBox(height: 5),
                    SizedBox(width: 40, child: ProgressLine(value: partial.fraction, height: 1.5)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Gap.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    episode.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.sans(
                      size: 13.5,
                      weight: FontWeight.w500,
                      color: watched ? AppColors.muted : AppColors.text,
                    ),
                  ),
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 9.5)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Gap.sm),
            _CacheIndicator(cached: cached),
            const SizedBox(width: Gap.sm),
            Icon(
              watched ? LucideIcons300.rotateCcw : LucideIcons300.play,
              size: 15,
              color: watched ? AppColors.faint : AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _CacheIndicator extends StatelessWidget {
  const _CacheIndicator({required this.cached});

  final CachedEpisode? cached;

  @override
  Widget build(BuildContext context) {
    final c = cached;
    if (c == null) return const SizedBox(width: 16);
    switch (c.status) {
      case CacheStatus.done:
        return const Icon(LucideIcons300.hardDrive, size: 15, color: AppColors.text);
      case CacheStatus.downloading:
        return SizedBox.square(
          dimension: 15,
          child: CircularProgressIndicator(
            value: c.progress <= 0 ? null : c.progress,
            strokeWidth: 1.5,
            color: context.accent,
            backgroundColor: AppColors.hairlineStrong,
          ),
        );
      case CacheStatus.queued:
      case CacheStatus.resolving:
        return const Icon(LucideIcons300.clock, size: 15, color: AppColors.muted);
      case CacheStatus.failed:
        return const Icon(LucideIcons300.circleAlert, size: 15, color: AppColors.muted);
    }
  }
}
