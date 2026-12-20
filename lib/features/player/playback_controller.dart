import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/constants/http_defaults.dart';
import '../../core/network/app_exception.dart';
import '../../core/network/reachability.dart';
import '../../core/storage/offline_cache_manager.dart';
import '../../core/storage/settings_repository.dart';
import '../../core/storage/watch_history_repository.dart';
import '../../data/aniskip/aniskip_service.dart';
import '../../data/models/anime_model.dart';
import '../../data/models/skip_interval.dart';
import '../../data/models/stream_source.dart';
import '../../data/providers/provider_orchestrator.dart';
import '../../data/providers/stream_provider.dart';

enum PlaybackPhase { resolving, loading, playing, ended, error }

@immutable
class PlaybackUiState {
  const PlaybackUiState({
    required this.phase,
    required this.episode,
    this.stream,
    this.offline = false,
    this.message,
    this.toast,
    this.skips = const [],
    this.activeSkip,
    this.countdown,
    this.volume = 100,
    this.resolvedIn,
  });

  final PlaybackPhase phase;
  final int episode;
  final ValidatedStream? stream;
  final bool offline;

  /// Status or error text for the current phase.
  final String? message;

  /// Transient one-liner (failover, quality switch, auto-skip).
  final String? toast;
  final List<SkipInterval> skips;
  final SkipInterval? activeSkip;

  /// Seconds until auto-next fires.
  final int? countdown;
  final double volume;
  final Duration? resolvedIn;

  PlaybackUiState copyWith({
    PlaybackPhase? phase,
    int? episode,
    ValidatedStream? stream,
    bool? offline,
    String? message,
    bool clearMessage = false,
    String? toast,
    bool clearToast = false,
    List<SkipInterval>? skips,
    SkipInterval? activeSkip,
    bool clearSkip = false,
    int? countdown,
    bool clearCountdown = false,
    double? volume,
    Duration? resolvedIn,
  }) {
    return PlaybackUiState(
      phase: phase ?? this.phase,
      episode: episode ?? this.episode,
      stream: stream ?? this.stream,
      offline: offline ?? this.offline,
      message: clearMessage ? null : (message ?? this.message),
      toast: clearToast ? null : (toast ?? this.toast),
      skips: skips ?? this.skips,
      activeSkip: clearSkip ? null : (activeSkip ?? this.activeSkip),
      countdown: clearCountdown ? null : (countdown ?? this.countdown),
      volume: volume ?? this.volume,
      resolvedIn: resolvedIn ?? this.resolvedIn,
    );
  }
}

/// Owns the libmpv [Player] for one viewing session and implements the
/// ani-cli behaviours on top of it: instant open on a pre-validated stream,
/// silent failover on error or a >N-second stall, AniSkip markers, auto-next,
/// offline playback with auto-cleanup, progress persistence and 200% gain.
class PlaybackController {
  PlaybackController({
    required AnimeModel anime,
    required ProviderOrchestrator orchestrator,
    required WatchHistoryNotifier history,
    required OfflineCacheNotifier offline,
    required AniSkipService aniSkip,
    required ReachabilityTester reachability,
    required AppSettings Function() readSettings,
  })  : _anime = anime,
        _orchestrator = orchestrator,
        _history = history,
        _offline = offline,
        _aniSkip = aniSkip,
        _reachability = reachability,
        _readSettings = readSettings {
    player = Player(
      configuration: const PlayerConfiguration(
        title: 'Ani',
        bufferSize: 64 * 1024 * 1024,
        logLevel: MPVLogLevel.warn,
      ),
    );
    video = VideoController(player);
    _ready = _configureMpv();
    _subscriptions.addAll([
      player.stream.position.listen(_onPosition),
      player.stream.playing.listen(_onPlaying),
      player.stream.completed.listen((done) {
        if (done) _onCompleted();
      }),
      player.stream.error.listen(_onError),
      player.stream.buffer.listen(_onBuffer),
    ]);
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  late final Player player;
  late final VideoController video;

  final ValueNotifier<PlaybackUiState> ui = ValueNotifier(
    const PlaybackUiState(phase: PlaybackPhase.resolving, episode: 1),
  );

  AnimeModel _anime;
  final ProviderOrchestrator _orchestrator;
  final WatchHistoryNotifier _history;
  final OfflineCacheNotifier _offline;
  final AniSkipService _aniSkip;
  final ReachabilityTester _reachability;
  final AppSettings Function() _readSettings;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  late final Future<void> _ready;
  Timer? _watchdog;
  Timer? _toastTimer;
  Timer? _countdownTimer;

  int _episode = 1;
  int _openGeneration = 0;
  ResolveSession? _session;
  ValidatedStream? _current;
  final Set<String> _failed = {};
  final Set<String> _failedProviders = {};
  bool _switching = false;
  bool _disposed = false;

  Duration _lastPosition = Duration.zero;
  Duration _lastBuffer = Duration.zero;
  DateTime _lastProgressAt = DateTime.now();
  DateTime _lastSavedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _pendingStart = Duration.zero;
  bool _hasStarted = false;
  bool _finishedMarked = false;
  bool _prefetchedNext = false;
  final Set<SkipInterval> _autoSkipped = {};

  AnimeModel get anime => _anime;
  int get episode => _episode;
  ResolveSession? get session => _session;

  /// Candidates that already failed during this episode (shown dimmed in
  /// the source menu).
  Set<String> get failedIds => Set.unmodifiable(_failed);
  bool get hasNext => _anime.availableEpisodes > 0 && _episode < _anime.availableEpisodes;
  bool get hasPrevious => _episode > 1;

  // ------------------------------------------------------------------ setup

  Future<void> _configureMpv() async {
    final native = player.platform;
    if (native is NativePlayer) {
      // mpv clamps volume to 130 by default; lift it for the 200% boost.
      await native.setProperty('volume-max', '200');
      await native.setProperty('cache', 'yes');
      await native.setProperty('demuxer-readahead-secs', '30');
      await native.setProperty('network-timeout', '12');
      // Offline HLS mirrors keep original segment names; don't let ffmpeg
      // reject unusual extensions.
      await native.setProperty('demuxer-lavf-o', 'extension_picky=0');
    }
    final boost = _readSettings().boostByDefault;
    await player.setVolume(boost ? 200 : 100);
    _set(ui.value.copyWith(volume: boost ? 200 : 100));
  }

  /// Better metadata arrived (e.g. full AniList details).
  void updateAnime(AnimeModel anime) {
    final hadMal = _anime.idMal != null;
    _anime = anime;
    if (!hadMal && anime.idMal != null && ui.value.skips.isEmpty) _loadSkips(_episode);
  }

  // ---------------------------------------------------------------- opening

  Future<void> openEpisode(int episode, {Duration? start}) async {
    if (_disposed) return;
    final generation = ++_openGeneration;
    _leaveEpisode();
    _episode = episode;
    _session = null;
    _current = null;
    _failed.clear();
    _failedProviders.clear();
    _autoSkipped.clear();
    _finishedMarked = false;
    _prefetchedNext = false;
    _hasStarted = false;
    _countdownTimer?.cancel();

    _set(PlaybackUiState(
      phase: PlaybackPhase.resolving,
      episode: episode,
      volume: ui.value.volume,
      message: 'RESOLVING SOURCES',
    ));

    final saved = _history.progressFor(_anime.id, episode);
    final startAt = start ??
        ((saved != null && !saved.isFinished && saved.positionMs > 5000) ? saved.position : Duration.zero);
    _pendingStart = startAt;
    unawaited(_loadSkips(episode));
    await _ready;

    final cached = _offline.playable(_anime.id, episode);
    if (cached != null) {
      await _play(
        ValidatedStream(source: offlineSource(cached), latency: Duration.zero, providerPriority: 0),
        startAt,
        offline: true,
      );
      return;
    }

    final settings = _readSettings();
    try {
      final session = await _orchestrator.resolve(
        EpisodeRequest.fromAnime(_anime, episode, settings.translation),
        preferredQuality: settings.preferredQuality,
      );
      if (_disposed || generation != _openGeneration) return;
      _session = session;
      final best = session.best();
      if (best == null) throw const NoStreamsException('NO PLAYABLE SOURCE FOUND');
      _set(ui.value.copyWith(resolvedIn: session.resolvedIn));
      await _play(best, startAt);
    } catch (e) {
      if (_disposed || generation != _openGeneration) return;
      final online = await _reachability.isOnline();
      _set(ui.value.copyWith(
        phase: PlaybackPhase.error,
        message: online ? describeError(e) : 'OFFLINE · EP ${episode.toString().padLeft(2, '0')} IS NOT CACHED',
      ));
    }
  }

  Future<void> _play(ValidatedStream stream, Duration start, {bool offline = false}) async {
    if (_disposed) return;
    _current = stream;
    _pendingStart = start;
    _lastPosition = Duration.zero;
    _lastBuffer = Duration.zero;
    _hasStarted = false;
    // Short grace for the first frame: until it shows, data arriving in the
    // demuxer cache counts as progress (see [_onBuffer]), so only a source
    // that delivers nothing is dropped, after grace + the stall timeout.
    _lastProgressAt = DateTime.now().add(_startupGrace);

    final src = stream.source;
    final native = player.platform;
    if (native is NativePlayer) {
      await native.setProperty('hls-bitrate', src.bandwidthCap?.toString() ?? 'max');
    }
    _set(ui.value.copyWith(
      phase: PlaybackPhase.loading,
      stream: stream,
      offline: offline,
      message: 'BUFFERING',
      clearCountdown: true,
    ));

    await player.open(
      Media(
        src.url,
        httpHeaders: src.isLocal ? null : HttpDefaults.merge(src.headers),
        start: start > Duration.zero ? start : null,
      ),
      play: true,
    );

    if (src.subtitles.isNotEmpty) {
      final s = src.subtitles.first;
      await player.setSubtitleTrack(SubtitleTrack.uri(s.url, title: s.label, language: s.language));
    }
  }

  // --------------------------------------------------------------- failover

  void _onError(String error) {
    if (_disposed || _current == null) return;
    // Once frames are flowing, transient demuxer warnings are left to the
    // stall watchdog; before that, any error means this source is dead.
    if (_hasStarted) return;
    unawaited(_failover('ERROR'));
  }

  static const Duration _startupGrace = Duration(seconds: 2);

  /// Before the first frame, a growing demuxer cache means the source is
  /// slow but alive, which is not a reason to switch.
  void _onBuffer(Duration buffered) {
    if (_disposed || _hasStarted || _current == null) return;
    if (buffered <= _lastBuffer) return;
    _lastBuffer = buffered;
    final now = DateTime.now();
    if (_lastProgressAt.isBefore(now)) _lastProgressAt = now;
  }

  /// Whether failing over could land on another source right now.
  bool get _hasAlternative {
    final session = _session;
    if (session == null) return true; // an offline copy falls back to streaming
    final current = _current;
    return session.best(exclude: {..._failed, if (current != null) current.id}) != null;
  }

  void _tick() {
    if (_disposed || _current == null || _switching) return;
    final phase = ui.value.phase;
    if (phase == PlaybackPhase.error || phase == PlaybackPhase.ended) return;
    final state = player.state;
    final now = DateTime.now();
    if (!state.playing || state.completed) {
      // Paused is not stalled. Keep any remaining start-up grace.
      if (_lastProgressAt.isBefore(now)) _lastProgressAt = now;
      return;
    }
    final limit = Duration(seconds: _orchestrator.stallTimeoutSeconds);
    if (now.difference(_lastProgressAt) > limit) {
      // Still opening and nothing else to try: a slow start beats an error.
      if (!_hasStarted && !_hasAlternative) {
        _lastProgressAt = now;
        return;
      }
      unawaited(_failover('STALLED ${limit.inSeconds}S'));
    }
  }

  Future<void> _failover(String reason) async {
    if (_switching || _disposed) return;
    _switching = true;
    try {
      final failed = _current;
      if (failed != null) {
        _failed.add(failed.id);
        _failedProviders.add(failed.providerId);
      }
      final position = player.state.position;
      final resumeAt = position > Duration.zero ? position : _pendingStart;

      // An offline copy failed: fall back to streaming.
      if (_session == null) {
        final settings = _readSettings();
        try {
          _session = await _orchestrator.resolve(
            EpisodeRequest.fromAnime(_anime, _episode, settings.translation),
            preferredQuality: settings.preferredQuality,
            fresh: true,
          );
        } catch (e) {
          _set(ui.value.copyWith(phase: PlaybackPhase.error, message: '${failed?.source.providerName ?? 'SOURCE'} FAILED · ${describeError(e)}'));
          return;
        }
      }

      final next = await _session!.nextAfterFailure(exclude: _failed, avoidProviders: _failedProviders);
      if (_disposed) return;
      if (next == null) {
        _set(ui.value.copyWith(phase: PlaybackPhase.error, message: 'ALL SOURCES FAILED · $reason'));
        return;
      }
      _showToast('${failed?.source.providerName ?? 'SOURCE'} $reason  →  ${next.source.providerName} ${next.source.qualityLabel}');
      await _play(next, resumeAt);
    } finally {
      _switching = false;
    }
  }

  /// Manual pick from the quality/source menu.
  Future<void> switchTo(ValidatedStream stream) async {
    if (stream.id == _current?.id) return;
    HapticFeedback.lightImpact();
    final position = player.state.position;
    _showToast('SWITCHED  →  ${stream.source.providerName} ${stream.source.qualityLabel}');
    await _play(stream, position > Duration.zero ? position : _pendingStart);
  }

  Future<void> retry() async {
    _orchestrator.invalidate(
      EpisodeRequest.fromAnime(_anime, _episode, _readSettings().translation),
      _readSettings().preferredQuality,
    );
    await openEpisode(_episode, start: _pendingStart);
  }

  // --------------------------------------------------------------- progress

  void _onPosition(Duration position) {
    if (_disposed) return;
    if (position != _lastPosition) {
      _lastPosition = position;
      _lastProgressAt = DateTime.now();
      if (position > Duration.zero && !_hasStarted) {
        _hasStarted = true;
        _set(ui.value.copyWith(phase: PlaybackPhase.playing, clearMessage: true));
      }
    }

    final duration = player.state.duration;
    if (duration > Duration.zero) {
      final fraction = position.inMilliseconds / duration.inMilliseconds;
      if (!_prefetchedNext && fraction >= 0.8) {
        _prefetchedNext = true;
        _prefetchNext();
      }
      if (!_finishedMarked && fraction >= 0.9) _finishedMarked = true;
      if (DateTime.now().difference(_lastSavedAt) > const Duration(seconds: 5)) _saveProgress();
    }

    _updateSkip(position);
  }

  void _onPlaying(bool playing) {
    if (!playing) _saveProgress();
  }

  /// [deferred] pushes the provider write to the next event-loop turn; it is
  /// used from `dispose`, where Riverpod forbids modifying providers while
  /// the widget tree is being torn down.
  void _saveProgress({bool finished = false, bool deferred = false}) {
    final duration = player.state.duration;
    if (duration <= Duration.zero || !_hasStarted) return;
    _lastSavedAt = DateTime.now();
    final anime = _anime.toSnapshot();
    final episode = _episode;
    final position = finished ? duration : player.state.position;
    void write() => _history.saveProgress(anime: anime, episode: episode, position: position, duration: duration);
    if (deferred) {
      Future<void>(write);
    } else {
      write();
    }
  }

  /// Persist and clean up before moving off the current episode.
  void _leaveEpisode({bool deferred = false}) {
    if (_current == null) return;
    _saveProgress(deferred: deferred);
    if (_finishedMarked) {
      final animeId = _anime.id;
      final episode = _episode;
      if (deferred) {
        Future<void>(() => _offline.onEpisodeWatched(animeId, episode));
      } else {
        unawaited(_offline.onEpisodeWatched(animeId, episode));
      }
    }
  }

  void _prefetchNext() {
    if (!hasNext) return;
    final next = _episode + 1;
    if (_offline.playable(_anime.id, next) != null) return;
    final settings = _readSettings();
    _orchestrator.prefetch(
      EpisodeRequest.fromAnime(_anime, next, settings.translation),
      preferredQuality: settings.preferredQuality,
    );
  }

  // ------------------------------------------------------------------ skips

  Future<void> _loadSkips(int episode) async {
    final mal = _anime.idMal;
    if (mal == null) return;
    final skips = await _aniSkip.fetch(mal, episode);
    if (_disposed || episode != _episode) return;
    _set(ui.value.copyWith(skips: skips));
  }

  void _updateSkip(Duration position) {
    SkipInterval? active;
    for (final s in ui.value.skips) {
      if (s.isActiveAt(position)) {
        active = s;
        break;
      }
    }
    if (active != null &&
        active.type == SkipType.op &&
        _readSettings().autoSkipOp &&
        !_autoSkipped.contains(active)) {
      _autoSkipped.add(active);
      unawaited(player.seek(active.end));
      _showToast('SKIPPED OP');
      return;
    }
    if (active != ui.value.activeSkip) {
      _set(active == null ? ui.value.copyWith(clearSkip: true) : ui.value.copyWith(activeSkip: active));
    }
  }

  Future<void> skipActive() async {
    final s = ui.value.activeSkip;
    if (s == null) return;
    HapticFeedback.lightImpact();
    _autoSkipped.add(s);
    await player.seek(s.end);
    _set(ui.value.copyWith(clearSkip: true));
  }

  // -------------------------------------------------------------- auto-next

  void _onCompleted() {
    if (_disposed || ui.value.phase == PlaybackPhase.ended || _current == null) return;
    if (!_hasStarted) {
      // End-of-file before a single frame: the source is broken.
      unawaited(_failover('EMPTY STREAM'));
      return;
    }
    _finishedMarked = true;
    _saveProgress(finished: true);
    if (!hasNext || !_readSettings().autoNext) {
      _set(ui.value.copyWith(phase: PlaybackPhase.ended, message: hasNext ? 'EPISODE ENDED' : 'SERIES FINISHED'));
      return;
    }
    var remaining = 3;
    _set(ui.value.copyWith(phase: PlaybackPhase.ended, countdown: remaining, clearMessage: true));
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      remaining--;
      if (remaining <= 0) {
        t.cancel();
        unawaited(next());
      } else {
        _set(ui.value.copyWith(countdown: remaining));
      }
    });
  }

  void cancelCountdown() {
    _countdownTimer?.cancel();
    _set(ui.value.copyWith(clearCountdown: true, message: 'AUTO-NEXT CANCELLED'));
  }

  Future<void> next() async {
    if (!hasNext) return;
    HapticFeedback.lightImpact();
    await openEpisode(_episode + 1, start: Duration.zero);
  }

  Future<void> previous() async {
    if (!hasPrevious) return;
    HapticFeedback.lightImpact();
    await openEpisode(_episode - 1);
  }

  // ---------------------------------------------------------------- control

  Future<void> togglePlay() => player.playOrPause();

  Future<void> seekRelative(Duration delta) async {
    final duration = player.state.duration;
    var target = player.state.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration - const Duration(seconds: 1);
    await player.seek(target);
  }

  Future<void> seekTo(Duration position) => player.seek(position);

  Future<void> setVolume(double volume) async {
    final v = volume.clamp(0.0, 200.0).toDouble();
    await player.setVolume(v);
    _set(ui.value.copyWith(volume: v));
  }

  Future<void> toggleBoost() async {
    HapticFeedback.lightImpact();
    await setVolume(ui.value.volume > 100 ? 100 : 200);
    _showToast(ui.value.volume > 100 ? 'GAIN 200% · SOFTWARE BOOST' : 'GAIN 100%');
  }

  // ------------------------------------------------------------------ utils

  void _showToast(String text) {
    _toastTimer?.cancel();
    _set(ui.value.copyWith(toast: text));
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      if (!_disposed) _set(ui.value.copyWith(clearToast: true));
    });
  }

  void _set(PlaybackUiState state) {
    if (!_disposed) ui.value = state;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _leaveEpisode(deferred: true);
    final history = _history;
    Future<void>(history.flush);
    _disposed = true;
    _watchdog?.cancel();
    _toastTimer?.cancel();
    _countdownTimer?.cancel();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await player.dispose();
    ui.dispose();
  }
}
