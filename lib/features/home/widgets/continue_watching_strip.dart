import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide StreamProvider;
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
import '../../../data/models/episode_model.dart';
import '../../../data/models/watch_progress.dart';
import '../../../data/providers/provider_orchestrator.dart';
import '../../../data/providers/stream_provider.dart';

/// Horizontal strip of shows in progress. Tapping a card goes straight to
/// the player at the saved timestamp; long-press for more.
class ContinueWatchingStrip extends ConsumerStatefulWidget {
  const ContinueWatchingStrip({super.key, required this.entries});

  final List<HistoryEntry> entries;

  @override
  ConsumerState<ContinueWatchingStrip> createState() => _ContinueWatchingStripState();
}

class _ContinueWatchingStripState extends ConsumerState<ContinueWatchingStrip> {
  String? _warmedKey;

  /// Resolve the first card's next episode in the background, so the most
  /// likely tap opens the player on an already-validated stream.
  void _warmUp() {
    if (widget.entries.isEmpty) return;
    final entry = widget.entries.first;
    final episode = entry.nextUp();
    final settings = ref.read(settingsProvider);
    final key = '${entry.anime.id}:$episode:${settings.translation.name}';
    if (_warmedKey == key) return;
    _warmedKey = key;
    if (ref.read(offlineCacheProvider.notifier).playable(entry.anime.id, episode) != null) return;
    ref.read(providerOrchestratorProvider).prefetch(
          EpisodeRequest.fromAnime(AnimeModel.fromSnapshot(entry.anime), episode, settings.translation),
          preferredQuality: settings.preferredQuality,
        );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _warmUp();
    });
    return SizedBox(
      height: 178,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
        itemCount: widget.entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: Gap.md),
        itemBuilder: (context, i) => _ContinueCard(entry: widget.entries[i]),
      ),
    );
  }
}

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = entry.nextUp();
    final saved = entry.episodes[next];
    final resume = (saved != null && !saved.isFinished) ? saved : null;
    final meta = resume != null
        ? '${formatEpisode(next)} · ${formatClock(resume.remaining)} LEFT'
        : '${formatEpisode(next)} · UP NEXT';

    return SizedBox(
      width: 236,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          context.push(
            Routes.watch(entry.anime.id, next),
            extra: AnimeModel.fromSnapshot(entry.anime),
          );
        },
        onLongPress: () => _showActions(context, ref),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PosterImage(url: entry.anime.banner ?? entry.anime.cover, aspectRatio: null),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: AppRadii.controlRadius,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0x99000000)],
                          stops: [0.45, 1],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xCC000000),
                        borderRadius: AppRadii.badgeRadius,
                        border: Border.all(color: AppColors.hairlineStrong),
                      ),
                      child: const Icon(LucideIcons300.play, size: 13, color: AppColors.text),
                    ),
                  ),
                  if (resume != null)
                    Positioned(
                      left: 1,
                      right: 1,
                      bottom: 1,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(AppRadii.control)),
                        child: ProgressLine(value: resume.fraction),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Gap.sm),
            Text(
              entry.anime.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.sans(size: 13.5, weight: FontWeight.w600),
            ),
            const SizedBox(height: 3),
            Text(meta, style: AppType.mono(size: 10.5)),
          ],
        ),
      ),
    );
  }

  void _showActions(BuildContext context, WidgetRef ref) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.sm),
              child: Text(entry.anime.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.title(size: 16)),
            ),
            _SheetAction(
              icon: LucideIcons300.film,
              label: 'OPEN DETAILS',
              onTap: () {
                Navigator.pop(sheet);
                context.push(Routes.details(entry.anime.id), extra: AnimeModel.fromSnapshot(entry.anime));
              },
            ),
            _SheetAction(
              icon: LucideIcons300.trash2,
              label: 'REMOVE FROM CONTINUE WATCHING',
              onTap: () {
                Navigator.pop(sheet);
                ref.read(watchHistoryProvider.notifier).remove(entry.anime.id);
              },
            ),
            const SizedBox(height: Gap.sm),
          ],
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.text),
            const SizedBox(width: Gap.md),
            Text(label, style: AppType.mono(size: 11.5, weight: FontWeight.w600, color: AppColors.text, letterSpacing: 0.9)),
          ],
        ),
      ),
    );
  }
}
