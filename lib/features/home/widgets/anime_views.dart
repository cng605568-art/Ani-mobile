import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/router/app_router.dart';
import '../../../core/storage/offline_cache_manager.dart';
import '../../../core/storage/settings_repository.dart';
import '../../../core/storage/watch_history_repository.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/poster_image.dart';
import '../../../core/widgets/primitives.dart';
import '../../../data/models/anime_model.dart';
import '../../../data/models/cached_episode.dart';

void openDetails(BuildContext context, AnimeModel anime) {
  HapticFeedback.selectionClick();
  context.push(Routes.details(anime.id), extra: anime);
}

/// Sliver grid of posters ("Cinema Grid").
class CinemaGrid extends StatelessWidget {
  const CinemaGrid({super.key, required this.items});

  final List<AnimeModel> items;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150,
          mainAxisSpacing: 20,
          crossAxisSpacing: 12,
          childAspectRatio: 0.5,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => PosterCard(anime: items[i]),
          childCount: items.length,
        ),
      ),
    );
  }
}

class PosterCard extends StatelessWidget {
  const PosterCard({super.key, required this.anime});

  final AnimeModel anime;

  @override
  Widget build(BuildContext context) {
    final eps = anime.availableEpisodes;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => openDetails(context, anime),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PosterImage(url: anime.cover),
          const SizedBox(height: Gap.sm),
          Text(
            anime.displayTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.sans(size: 12.5, weight: FontWeight.w600, height: 1.25),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              if (anime.isAiring) ...[const StatusDot(size: 5), const SizedBox(width: 5)],
              Flexible(
                child: Text(
                  [anime.formatLabel, if (eps > 0) '$eps EP'].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(size: 9.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Dense, ani-cli flavoured list ("TUI Compact List").
class TuiList extends ConsumerWidget {
  const TuiList({super.key, required this.items});

  final List<AnimeModel> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final translation = ref.watch(settingsProvider.select((s) => s.translation));
    final offline = ref.watch(offlineCacheProvider);
    final history = ref.watch(watchHistoryProvider);
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          final a = items[i];
          final cached = offline.values.where((e) => e.anime.id == a.id && e.status == CacheStatus.done).length;
          return TuiAnimeRow(
            index: i + 1,
            anime: a,
            translationLabel: translation.label,
            cachedCount: cached,
            lastEpisode: history[a.id]?.lastEpisode,
          );
        },
        childCount: items.length,
      ),
    );
  }
}

class TuiAnimeRow extends StatelessWidget {
  const TuiAnimeRow({
    super.key,
    required this.index,
    required this.anime,
    required this.translationLabel,
    this.cachedCount = 0,
    this.lastEpisode,
    this.onTap,
  });

  final int index;
  final AnimeModel anime;
  final String translationLabel;
  final int cachedCount;
  final int? lastEpisode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final eps = anime.availableEpisodes;
    return InkWell(
      onTap: onTap ?? () => openDetails(context, anime),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.hairline))),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text(pad2(index), style: AppType.mono(size: 10.5, color: AppColors.faint)),
            ),
            SizedBox(
              width: 62,
              child: Text(
                eps > 0 ? 'EP ${pad2(eps)}' : 'EP --',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: AppType.mono(size: 10.5, color: AppColors.muted),
              ),
            ),
            Expanded(
              child: Text(
                anime.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.sans(size: 13.5, weight: FontWeight.w500),
              ),
            ),
            const SizedBox(width: Gap.sm),
            if (lastEpisode != null) ...[
              Text('@${pad2(lastEpisode!)}', style: AppType.mono(size: 10, color: AppColors.text)),
              const SizedBox(width: Gap.sm),
            ],
            if (cachedCount > 0) ...[
              const Icon(LucideIcons300.hardDrive, size: 13, color: AppColors.text),
              const SizedBox(width: 3),
              Text('$cachedCount', style: AppType.mono(size: 10, color: AppColors.text)),
              const SizedBox(width: Gap.sm),
            ],
            if (anime.isAiring) ...[const StatusDot(size: 5), const SizedBox(width: Gap.sm)],
            MonoBadge(translationLabel),
          ],
        ),
      ),
    );
  }
}

/// Loading placeholder for either layout.
class AnimeViewSkeleton extends StatelessWidget {
  const AnimeViewSkeleton({super.key, required this.grid});

  final bool grid;

  @override
  Widget build(BuildContext context) {
    if (!grid) {
      return SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, i) => const Padding(
            padding: EdgeInsets.symmetric(horizontal: Gap.lg, vertical: 7),
            child: SkeletonBox(height: 32, radius: AppRadii.badge),
          ),
          childCount: 12,
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150,
          mainAxisSpacing: 20,
          crossAxisSpacing: 12,
          childAspectRatio: 0.5,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(aspectRatio: 2 / 3, child: SkeletonBox()),
              SizedBox(height: Gap.sm),
              SkeletonBox(height: 10, width: 90, radius: 2),
              SizedBox(height: 6),
              SkeletonBox(height: 8, width: 50, radius: 2),
            ],
          ),
          childCount: 9,
        ),
      ),
    );
  }
}
