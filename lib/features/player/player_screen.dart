import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide StreamProvider;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/constants/app_colors.dart';
import '../../core/network/reachability.dart';
import '../../core/router/app_router.dart';
import '../../core/storage/offline_cache_manager.dart';
import '../../core/storage/settings_repository.dart';
import '../../core/storage/watch_history_repository.dart';
import '../../data/anilist/anilist_providers.dart';
import '../../data/aniskip/aniskip_service.dart';
import '../../data/models/anime_model.dart';
import '../../data/providers/provider_orchestrator.dart';
import 'playback_controller.dart';
import 'widgets/gesture_layer.dart';
import 'widgets/player_overlay.dart';
import 'widgets/source_sheet.dart';

/// Fullscreen libmpv player.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.animeId,
    required this.episode,
    this.resumeMode = false,
    this.initialAnime,
  });

  final int animeId;
  final int episode;

  /// Opened by Instant Resume at cold start: shows `← BROWSE` instead of back.
  final bool resumeMode;
  final AnimeModel? initialAnime;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final PlaybackController _controller;
  bool _controlsVisible = true;
  Timer? _hideTimer;
  StreamSubscription<bool>? _playingSub;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    final anime = widget.initialAnime ?? _fallbackAnime();
    _controller = PlaybackController(
      anime: anime,
      orchestrator: ref.read(providerOrchestratorProvider),
      history: ref.read(watchHistoryProvider.notifier),
      offline: ref.read(offlineCacheProvider.notifier),
      aniSkip: ref.read(aniSkipServiceProvider),
      reachability: ref.read(reachabilityProvider),
      readSettings: () => ref.read(settingsProvider),
    );
    _controller.openEpisode(widget.episode);

    // Full details (episode count, MAL id for AniSkip) arrive in the
    // background; playback never waits for them.
    ref.read(animeDetailsProvider(widget.animeId).future).then(
      (a) {
        if (mounted) _controller.updateAnime(a);
      },
      onError: (Object _) {},
    );

    _playingSub = _controller.player.stream.playing.listen((playing) {
      if (playing) {
        _scheduleHide();
      } else {
        _hideTimer?.cancel();
        if (mounted && !_controlsVisible) setState(() => _controlsVisible = true);
      }
    });
    _scheduleHide();
  }

  AnimeModel _fallbackAnime() {
    final cached = ref.read(aniListClientProvider).cachedDetails(widget.animeId);
    if (cached != null) return cached;
    final entry = ref.read(watchHistoryProvider)[widget.animeId];
    if (entry != null) return AnimeModel.fromSnapshot(entry.anime);
    final offline = ref.read(offlineCacheProvider.notifier).forAnime(widget.animeId);
    if (offline.isNotEmpty) return AnimeModel.fromSnapshot(offline.first.anime);
    return AnimeModel(id: widget.animeId, titleRomaji: 'Loading');
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _playingSub?.cancel();
    _controller.dispose();
    // Back to whatever the system/user allows outside the player.
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 3200), () {
      if (!mounted) return;
      final phase = _controller.ui.value.phase;
      if (_controller.player.state.playing && phase == PlaybackPhase.playing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _interaction() {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _back() {
    if (widget.resumeMode || !context.canPop()) {
      context.go(Routes.home);
    } else {
      context.pop();
    }
  }

  void _openSources() {
    _hideTimer?.cancel();
    showSourceSheet(context, _controller).whenComplete(_scheduleHide);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.resumeMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(Routes.home);
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: Stack(
          children: [
            Positioned.fill(
              child: Video(
                controller: _controller.video,
                controls: NoVideoControls,
                fill: AppColors.canvas,
                fit: BoxFit.contain,
              ),
            ),
            Positioned.fill(
              child: PlayerGestureLayer(
                controller: _controller,
                onToggleControls: _toggleControls,
                onInteraction: _interaction,
              ),
            ),
            Positioned.fill(
              child: ValueListenableBuilder<PlaybackUiState>(
                valueListenable: _controller.ui,
                builder: (context, state, _) {
                  final padding = MediaQuery.paddingOf(context);
                  final showControls = _controlsVisible || state.phase != PlaybackPhase.playing;
                  return Stack(
                    children: [
                      IgnorePointer(
                        ignoring: !showControls,
                        child: AnimatedOpacity(
                          opacity: showControls ? 1 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: PlayerControls(
                            controller: _controller,
                            state: state,
                            resumeMode: widget.resumeMode,
                            onBack: _back,
                            onSources: _openSources,
                            onInteraction: _interaction,
                          ),
                        ),
                      ),
                      if (widget.resumeMode && !showControls)
                        Positioned(
                          top: padding.top + 12,
                          left: padding.left + 14,
                          child: Opacity(opacity: 0.75, child: BrowseChip(onTap: _back)),
                        ),
                      if (state.phase != PlaybackPhase.playing)
                        Center(
                          child: StatusPanel(
                            state: state,
                            hasNext: _controller.hasNext,
                            onRetry: _controller.retry,
                            onSources: _openSources,
                            onBack: _back,
                            onReplay: () => _controller.openEpisode(state.episode, start: Duration.zero),
                            onNext: _controller.next,
                          ),
                        ),
                      if (state.toast != null)
                        Positioned(
                          top: padding.top + 64,
                          left: 0,
                          right: 0,
                          child: Center(child: ToastLine(text: state.toast!)),
                        ),
                      if (state.activeSkip != null)
                        Positioned(
                          right: padding.right + 24,
                          bottom: padding.bottom + (showControls ? 96 : 32),
                          child: SkipButton(
                            label: state.activeSkip!.type.buttonLabel,
                            onTap: _controller.skipActive,
                          ),
                        ),
                      if (state.countdown != null)
                        Positioned(
                          right: padding.right + 24,
                          bottom: padding.bottom + 96,
                          child: CountdownCard(
                            nextEpisode: state.episode + 1,
                            seconds: state.countdown!,
                            onCancel: _controller.cancelCountdown,
                            onPlayNow: _controller.next,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
