import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide StreamProvider;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_colors.dart';
import '../../core/network/app_exception.dart';
import '../../core/router/app_router.dart';
import '../../core/storage/offline_cache_manager.dart';
import '../../core/storage/settings_repository.dart';
import '../../core/storage/watch_history_repository.dart';
import '../../core/theme/typography.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/primitives.dart';
import '../../data/anilist/anilist_providers.dart';
import '../../data/models/anime_model.dart';
import '../../data/models/cached_episode.dart';
import '../../data/models/episode_model.dart';
import '../../data/models/stream_source.dart';
import '../../data/models/watch_progress.dart';
import '../../data/providers/provider_orchestrator.dart';
import '../../data/providers/stream_provider.dart';
import 'widgets/episode_row.dart';

class DetailsScreen extends ConsumerStatefulWidget {
  const DetailsScreen({super.key, required this.animeId, this.initial});

  final int animeId;

  /// Passed from the list that opened this screen, so the header renders
  /// instantly while full details load.
  final AnimeModel? initial;

  @override
  ConsumerState<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends ConsumerState<DetailsScreen> {
  bool _synopsisExpanded = false;
  bool _descending = false;
  String? _warmedKey;

  /// Resolve the episode the user is most likely to press PLAY on, so the
  /// player opens on an already-validated stream.
  void _warmUp(AnimeModel anime, int episode) {
    final settings = ref.read(settingsProvider);
    final key = '${anime.id}:$episode:${settings.translation.name}';
    if (_warmedKey == key || anime.availableEpisodes == 0) return;
    _warmedKey = key;
    if (ref.read(offlineCacheProvider.notifier).playable(anime.id, episode) != null) return;
    ref.read(providerOrchestratorProvider).prefetch(
          EpisodeRequest.fromAnime(anime, episode, settings.translation),
          preferredQuality: settings.preferredQuality,
        );
  }

  void _play(AnimeModel anime, int episode) {
    HapticFeedback.lightImpact();
    context.push(Routes.watch(anime.id, episode), extra: anime);
  }

  void _cacheNext(AnimeModel anime, int from) {
    final settings = ref.read(settingsProvider);
    final queued = ref.read(offlineCacheProvider.notifier).cacheNext(anime, fromEpisode: from);
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            queued > 0
                ? 'QUEUED $queued EPISODE${queued == 1 ? '' : 'S'} · ${settings.cacheQuality}P · AUTO-DELETES AT 90%'
                : 'NEXT 3 ALREADY CACHED OR QUEUED',
          ),
        ),
      );
  }

  void _episodeActions(AnimeModel anime, EpisodeModel ep, CachedEpisode? cached) {
    HapticFeedback.mediumImpact();
    final offline = ref.read(offlineCacheProvider.notifier);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.sm),
              child: Text('${ep.label} · ${ep.displayTitle}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.title(size: 15)),
            ),
            _SheetRow(
              icon: LucideIcons300.play,
              label: 'PLAY',
              onTap: () {
                Navigator.pop(sheet);
                _play(anime, ep.number);
              },
            ),
            if (cached == null || cached.status == CacheStatus.failed)
              _SheetRow(
                icon: LucideIcons300.arrowDownToLine,
                label: 'CACHE FOR OFFLINE',
                onTap: () {
                  Navigator.pop(sheet);
                  if (cached != null) offline.remove(anime.id, ep.number);
                  offline.cacheEpisode(anime, ep.number);
                },
              )
            else
              _SheetRow(
                icon: LucideIcons300.trash2,
                label: cached.status.isActive ? 'CANCEL DOWNLOAD' : 'DELETE OFFLINE COPY',
                onTap: () {
                  Navigator.pop(sheet);
                  offline.remove(anime.id, ep.number);
                },
              ),
            const SizedBox(height: Gap.sm),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(animeDetailsProvider(widget.animeId));
    final anime = async.value ?? widget.initial ?? ref.read(aniListClientProvider).cachedDetails(widget.animeId);

    if (anime == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconTap(icon: LucideIcons300.arrowLeft, onTap: () => context.pop()),
              ),
              Expanded(
                child: Center(
                  child: async.hasError
                      ? EmptyState(
                          icon: LucideIcons300.wifiOff,
                          title: describeError(async.error!),
                          actionLabel: 'RETRY',
                          onAction: () => ref.invalidate(animeDetailsProvider(widget.animeId)),
                        )
                      : const ThinSpinner(),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final settings = ref.watch(settingsProvider);
    final entry = ref.watch(watchHistoryProvider)[anime.id];
    final offlineState = ref.watch(offlineCacheProvider);
    final episodes = EpisodeModel.listFor(anime);
    final available = anime.availableEpisodes;
    final nextUp = (entry?.nextUp(available: available) ?? 1).clamp(1, available < 1 ? 1 : available).toInt();
    final nextProgress = entry?.episodes[nextUp];
    final loadingDetails = async.isLoading && async.value == null;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _warmUp(anime, nextUp);
    });

    final ordered = _descending ? episodes.reversed.toList() : episodes;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _Header(anime: anime)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, 0),
              child: _ActionRow(
                anime: anime,
                nextUp: nextUp,
                nextProgress: nextProgress,
                offline: offlineState,
                onPlay: available == 0 ? null : () => _play(anime, nextUp),
                onCache: available == 0 ? null : () => _cacheNext(anime, nextUp),
              ),
            ),
          ),
          if (anime.nextAiringEpisode != null && anime.nextAiringAt != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, 0),
                child: Row(
                  children: [
                    const StatusDot(size: 6, pulse: true),
                    const SizedBox(width: Gap.sm),
                    Text(
                      '${formatEpisode(anime.nextAiringEpisode!)} AIRS IN ${formatCountdown(anime.nextAiringAt!)}',
                      style: AppType.mono(size: 10.5, color: AppColors.text),
                    ),
                  ],
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: _Synopsis(
              text: anime.description,
              loading: loadingDetails,
              expanded: _synopsisExpanded,
              onToggle: () => setState(() => _synopsisExpanded = !_synopsisExpanded),
            ),
          ),
          if (anime.genres.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final g in anime.genres) MonoBadge(g.toUpperCase())],
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SectionHeader(
              'EPISODES',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final t in Translation.values) ...[
                    MonoChip(
                      label: t.label,
                      selected: settings.translation == t,
                      onTap: () => ref.read(settingsProvider.notifier).update((s) => s.copyWith(translation: t)),
                    ),
                    const SizedBox(width: 4),
                  ],
                  IconTap(
                    icon: LucideIcons300.arrowUpDown,
                    size: 15,
                    boxSize: 32,
                    color: AppColors.muted,
                    tooltip: 'Reverse order',
                    onTap: () => setState(() => _descending = !_descending),
                  ),
                ],
              ),
            ),
          ),
          if (episodes.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: LucideIcons300.clock,
                title: anime.notYetAired ? 'NOT YET AIRED' : (loadingDetails ? 'LOADING EPISODES' : 'NO EPISODES LISTED'),
                compact: true,
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) {
                  final ep = ordered[i];
                  final cached = offlineState[CachedEpisode.keyFor(anime.id, ep.number)];
                  return EpisodeRow(
                    episode: ep,
                    progress: entry?.episodes[ep.number],
                    cached: cached,
                    isNextUp: ep.number == nextUp,
                    onTap: () => _play(anime, ep.number),
                    onLongPress: () => _episodeActions(anime, ep, cached),
                  );
                },
                childCount: ordered.length,
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + Gap.xxl)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.anime});

  final AnimeModel anime;

  static const double _bannerHeight = 210;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final banner = anime.bannerImage ?? anime.cover;
    final subtitle = anime.titleEnglish != null && anime.titleEnglish != anime.titleRomaji
        ? anime.titleRomaji
        : anime.titleNative;
    final scoreAndStudio = [
      if (anime.averageScore != null) '${anime.averageScore}%',
      if (anime.studios.isNotEmpty) anime.studios.first.toUpperCase(),
      if (anime.season != null && anime.seasonYear != null) '${anime.season} ${anime.seasonYear}',
    ].join(' · ');

    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _bannerHeight + top,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (banner != null)
                CachedNetworkImage(
                  imageUrl: banner,
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 160),
                  placeholder: (context, _) => const ColoredBox(color: AppColors.surface1),
                  errorWidget: (context, _, _) => const ColoredBox(color: AppColors.surface1),
                )
              else
                const ColoredBox(color: AppColors.surface1),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x66000000), Color(0x22000000), Color(0xFF000000)],
                    stops: [0, 0.4, 1],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(Gap.lg, top + _bannerHeight - 92, Gap.lg, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(width: 104, child: PosterImage(url: anime.cover)),
              const SizedBox(width: Gap.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(anime.displayTitle, maxLines: 3, overflow: TextOverflow.ellipsis, style: AppType.title(size: 21)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, color: AppColors.muted)),
                    ],
                    const SizedBox(height: Gap.sm),
                    Text(anime.metaLine, style: AppType.mono(size: 10.5, color: AppColors.text)),
                    if (scoreAndStudio.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(scoreAndStudio, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 10.5)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: top + 6,
          left: 8,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xB3000000),
              borderRadius: AppRadii.controlRadius,
              border: Border.all(color: AppColors.hairline),
            ),
            child: IconTap(icon: LucideIcons300.arrowLeft, boxSize: 36, onTap: () => context.pop()),
          ),
        ),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.anime,
    required this.nextUp,
    required this.nextProgress,
    required this.offline,
    required this.onPlay,
    required this.onCache,
  });

  final AnimeModel anime;
  final int nextUp;
  final WatchProgress? nextProgress;
  final Map<String, CachedEpisode> offline;
  final VoidCallback? onPlay;
  final VoidCallback? onCache;

  @override
  Widget build(BuildContext context) {
    final p = nextProgress;
    final resume = (p != null && !p.isFinished && p.positionMs > 0) ? p : null;
    final playLabel = resume != null
        ? 'RESUME ${formatEpisode(nextUp)} · ${formatClock(resume.position)}'
        : 'PLAY ${formatEpisode(nextUp)}';

    // State of the "next 3" window.
    final window = [
      for (var e = nextUp; e < nextUp + 3; e++)
        if (anime.availableEpisodes == 0 || e <= anime.availableEpisodes) offline[CachedEpisode.keyFor(anime.id, e)],
    ];
    final active = window.whereType<CachedEpisode>().where((c) => c.status.isActive).toList();
    final done = window.whereType<CachedEpisode>().where((c) => c.status == CacheStatus.done).length;

    String cacheLabel = window.length == 1 ? 'CACHE OFFLINE' : 'CACHE NEXT ${window.length}';
    IconData cacheIcon = LucideIcons300.arrowDownToLine;
    Widget? trailing;
    if (active.isNotEmpty) {
      final current = active.firstWhere((c) => c.status == CacheStatus.downloading, orElse: () => active.first);
      cacheLabel = window.length == 1
          ? '${(current.progress * 100).round()}%'
          : '${done + 1}/${window.length} · ${(current.progress * 100).round()}%';
      cacheIcon = LucideIcons300.loaderCircle;
      trailing = const StatusDot(size: 5, pulse: true);
    } else if (window.isNotEmpty && done == window.length) {
      cacheLabel = window.length == 1 ? 'CACHED' : '$done CACHED';
      cacheIcon = LucideIcons300.circleCheck;
    }

    return Row(
      children: [
        Expanded(
          flex: 3,
          child: AccentButton(label: playLabel, icon: LucideIcons300.play, onTap: onPlay, expand: true),
        ),
        const SizedBox(width: Gap.sm),
        Expanded(
          flex: 2,
          child: HairlineButton(
            label: cacheLabel,
            icon: cacheIcon,
            trailing: trailing,
            active: active.isNotEmpty,
            expand: true,
            onTap: onCache,
          ),
        ),
      ],
    );
  }
}

class _Synopsis extends StatelessWidget {
  const _Synopsis({required this.text, required this.loading, required this.expanded, required this.onToggle});

  final String? text;
  final bool loading;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    if (text == null) {
      if (!loading) return const SizedBox.shrink();
      return const Padding(
        padding: EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(height: 10, radius: 2),
            SizedBox(height: 8),
            SkeletonBox(height: 10, radius: 2),
            SizedBox(height: 8),
            SkeletonBox(height: 10, width: 180, radius: 2),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, 0),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text!,
              maxLines: expanded ? null : 4,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              style: AppType.body(size: 13.5, color: const Color(0xFFB9B9C2)),
            ),
            const SizedBox(height: 6),
            Text(expanded ? 'LESS' : 'MORE', style: AppType.mono(size: 10, weight: FontWeight.w700, color: AppColors.text)),
          ],
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({required this.icon, required this.label, required this.onTap});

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
