import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/primitives.dart';
import '../../../data/models/episode_model.dart';
import '../playback_controller.dart';
import 'timeline.dart';

const Color _scrim = Color(0xB3000000);

/// `← BROWSE`: the only chrome in Instant Resume mode. Sits top-left and
/// takes you to Home without stopping to think.
class BrowseChip extends StatelessWidget {
  const BrowseChip({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xA6000000),
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadii.badgeRadius,
        side: BorderSide(color: AppColors.hairlineStrong),
      ),
      child: InkWell(
        borderRadius: AppRadii.badgeRadius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Text('←  BROWSE', style: AppType.mono(size: 11, weight: FontWeight.w700, color: AppColors.text, letterSpacing: 1)),
        ),
      ),
    );
  }
}

/// Top, centre and bottom control groups. Shown/hidden as one unit.
class PlayerControls extends StatelessWidget {
  const PlayerControls({
    super.key,
    required this.controller,
    required this.state,
    required this.resumeMode,
    required this.onBack,
    required this.onSources,
    required this.onInteraction,
  });

  final PlaybackController controller;
  final PlaybackUiState state;
  final bool resumeMode;
  final VoidCallback onBack;
  final VoidCallback onSources;
  final VoidCallback onInteraction;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final anime = c.anime;
    final epTitle = anime.episodeTitle(state.episode);
    final stream = state.stream;
    final padding = MediaQuery.paddingOf(context);

    return Stack(
      children: [
        // Top scrim + bar.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(padding.left + Gap.md, padding.top + Gap.sm, padding.right + Gap.md, Gap.xl),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [_scrim, Color(0x00000000)],
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (resumeMode)
                  BrowseChip(onTap: onBack)
                else
                  IconTap(icon: LucideIcons300.chevronLeft, size: 22, onTap: onBack),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(anime.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(
                        [formatEpisode(state.episode), ?epTitle].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(size: 10.5, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                if (stream != null) ...[
                  const SizedBox(width: Gap.md),
                  if (state.offline) ...[const MonoBadge('OFFLINE'), const SizedBox(width: 5)],
                  MonoBadge(stream.source.qualityLabel),
                  const SizedBox(width: 5),
                  MonoBadge(stream.source.kind.label),
                  const SizedBox(width: Gap.sm),
                  if (!state.offline)
                    Text(
                      '${stream.source.providerName} · ${stream.latency.inMilliseconds}MS',
                      style: AppType.mono(size: 10, color: AppColors.muted),
                    ),
                ],
                const SizedBox(width: Gap.sm),
                IconTap(icon: LucideIcons300.layers, tooltip: 'Quality & sources', onTap: onSources),
                _BoostButton(volume: state.volume, onTap: controller.toggleBoost),
              ],
            ),
          ),
        ),

        // Centre transport (the status panel owns the centre while loading,
        // on error and at the end of an episode).
        if (state.phase == PlaybackPhase.playing)
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconTap(icon: LucideIcons300.skipBack, size: 22, boxSize: 48, onTap: c.hasPrevious ? c.previous : null),
              const SizedBox(width: Gap.lg),
              IconTap(
                icon: LucideIcons300.rotateCcw,
                size: 22,
                boxSize: 48,
                onTap: () {
                  onInteraction();
                  c.seekRelative(const Duration(seconds: -10));
                },
              ),
              const SizedBox(width: Gap.xl),
              StreamBuilder<bool>(
                stream: c.player.stream.playing,
                initialData: c.player.state.playing,
                builder: (context, snap) {
                  final playing = snap.data ?? false;
                  return Material(
                    color: const Color(0x8C000000),
                    shape: const RoundedRectangleBorder(
                      borderRadius: AppRadii.controlRadius,
                      side: BorderSide(color: AppColors.hairlineStrong),
                    ),
                    child: InkWell(
                      borderRadius: AppRadii.controlRadius,
                      onTap: () {
                        onInteraction();
                        c.togglePlay();
                      },
                      child: SizedBox.square(
                        dimension: 60,
                        child: Icon(playing ? LucideIcons300.pause : LucideIcons300.play, size: 26, color: AppColors.text),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: Gap.xl),
              IconTap(
                icon: LucideIcons300.rotateCw,
                size: 22,
                boxSize: 48,
                onTap: () {
                  onInteraction();
                  c.seekRelative(const Duration(seconds: 10));
                },
              ),
              const SizedBox(width: Gap.lg),
              IconTap(icon: LucideIcons300.skipForward, size: 22, boxSize: 48, onTap: c.hasNext ? c.next : null),
            ],
          ),
        ),

        // Bottom scrim + timeline.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(padding.left + Gap.lg, Gap.xxl, padding.right + Gap.lg, padding.bottom + Gap.sm),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [_scrim, Color(0x00000000)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PlayerTimeline(
                  player: c.player,
                  skips: state.skips,
                  onSeek: (d) {
                    onInteraction();
                    c.seekTo(d);
                  },
                  onInteraction: onInteraction,
                ),
                Row(
                  children: [
                    Text(
                      anime.availableEpisodes > 0
                          ? '${formatEpisode(state.episode)} / ${anime.availableEpisodes.toString().padLeft(2, '0')}'
                          : formatEpisode(state.episode),
                      style: AppType.mono(size: 10, color: AppColors.muted),
                    ),
                    if (state.resolvedIn != null && !state.offline) ...[
                      const SizedBox(width: Gap.md),
                      Text('RESOLVED IN ${state.resolvedIn!.inMilliseconds}MS', style: AppType.mono(size: 10, color: AppColors.faint)),
                    ],
                    const Spacer(),
                    if (c.hasNext)
                      HairlineButton(
                        label: 'NEXT ${formatEpisode(state.episode + 1)}  →',
                        height: 30,
                        onTap: c.next,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BoostButton extends StatelessWidget {
  const _BoostButton({required this.volume, required this.onTap});

  final double volume;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final boosted = volume > 100;
    return InkWell(
      borderRadius: AppRadii.controlRadius,
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(volume <= 0 ? LucideIcons300.volumeX : LucideIcons300.volume2, size: 19, color: AppColors.text),
            const SizedBox(width: 5),
            Text(
              '${volume.round()}%',
              style: AppType.mono(size: 10.5, weight: FontWeight.w700, color: boosted ? context.accent : AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// `SKIP OP →` during an AniSkip window. Visible even with controls hidden.
class SkipButton extends StatelessWidget {
  const SkipButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC000000),
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadii.controlRadius,
        side: BorderSide(color: AppColors.text),
      ),
      child: InkWell(
        borderRadius: AppRadii.controlRadius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Text('$label  →', style: AppType.mono(size: 12, weight: FontWeight.w700, color: AppColors.text, letterSpacing: 1.2)),
        ),
      ),
    );
  }
}

/// Auto-next countdown card.
class CountdownCard extends StatelessWidget {
  const CountdownCard({super.key, required this.nextEpisode, required this.seconds, required this.onCancel, required this.onPlayNow});

  final int nextEpisode;
  final int seconds;
  final VoidCallback onCancel;
  final VoidCallback onPlayNow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(
        color: const Color(0xE6000000),
        borderRadius: AppRadii.controlRadius,
        border: Border.all(color: AppColors.hairlineStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text('UP NEXT · ${formatEpisode(nextEpisode)}', style: AppType.label(color: AppColors.text)),
              const Spacer(),
              Text('$seconds', style: AppType.mono(size: 22, weight: FontWeight.w700, color: context.accent)),
            ],
          ),
          const SizedBox(height: Gap.md),
          Row(
            children: [
              Expanded(child: HairlineButton(label: 'CANCEL', height: 34, expand: true, onTap: onCancel)),
              const SizedBox(width: Gap.sm),
              Expanded(child: AccentButton(label: 'PLAY NOW', icon: LucideIcons300.play, height: 34, expand: true, onTap: onPlayNow)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Centre panel for resolving / buffering / error / ended states.
class StatusPanel extends StatelessWidget {
  const StatusPanel({
    super.key,
    required this.state,
    required this.onRetry,
    required this.onSources,
    required this.onBack,
    required this.onReplay,
    required this.onNext,
    required this.hasNext,
  });

  final PlaybackUiState state;
  final VoidCallback onRetry;
  final VoidCallback onSources;
  final VoidCallback onBack;
  final VoidCallback onReplay;
  final VoidCallback onNext;
  final bool hasNext;

  @override
  Widget build(BuildContext context) {
    switch (state.phase) {
      case PlaybackPhase.resolving:
      case PlaybackPhase.loading:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ThinSpinner(size: 22),
            const SizedBox(height: Gap.md),
            Text(state.message ?? 'LOADING', style: AppType.mono(size: 10.5, color: AppColors.muted, letterSpacing: 1.2)),
            if (state.stream != null) ...[
              const SizedBox(height: 4),
              Text(state.stream!.summary, style: AppType.mono(size: 9.5, color: AppColors.faint)),
            ],
          ],
        );
      case PlaybackPhase.error:
        return Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(Gap.lg),
          decoration: BoxDecoration(
            color: const Color(0xE6000000),
            borderRadius: AppRadii.controlRadius,
            border: Border.all(color: AppColors.hairlineStrong),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons300.circleAlert, size: 22, color: AppColors.text),
              const SizedBox(height: Gap.md),
              Text(
                state.message ?? 'PLAYBACK FAILED',
                textAlign: TextAlign.center,
                style: AppType.mono(size: 11, color: AppColors.text, height: 1.5),
              ),
              const SizedBox(height: Gap.lg),
              Wrap(
                spacing: Gap.sm,
                runSpacing: Gap.sm,
                alignment: WrapAlignment.center,
                children: [
                  HairlineButton(label: 'BACK', height: 34, onTap: onBack),
                  HairlineButton(label: 'SOURCES', height: 34, onTap: onSources),
                  AccentButton(label: 'RETRY', icon: LucideIcons300.refreshCw, height: 34, onTap: onRetry),
                ],
              ),
            ],
          ),
        );
      case PlaybackPhase.ended:
        if (state.countdown != null) return const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(state.message ?? 'EPISODE ENDED', style: AppType.mono(size: 11, color: AppColors.text, letterSpacing: 1.2)),
            const SizedBox(height: Gap.md),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                HairlineButton(label: 'REPLAY', icon: LucideIcons300.rotateCcw, height: 36, onTap: onReplay),
                if (hasNext) ...[
                  const SizedBox(width: Gap.sm),
                  AccentButton(label: 'NEXT ${formatEpisode(state.episode + 1)}', icon: LucideIcons300.play, height: 36, onTap: onNext),
                ],
              ],
            ),
          ],
        );
      case PlaybackPhase.playing:
        return const SizedBox.shrink();
    }
  }
}

/// Transient one-line status (failover, quality switch, gain).
class ToastLine extends StatelessWidget {
  const ToastLine({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xE6000000),
        borderRadius: AppRadii.badgeRadius,
        border: Border.all(color: AppColors.hairlineStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const StatusDot(size: 5),
          const SizedBox(width: Gap.sm),
          Text(text, style: AppType.mono(size: 10.5, color: AppColors.text)),
        ],
      ),
    );
  }
}
