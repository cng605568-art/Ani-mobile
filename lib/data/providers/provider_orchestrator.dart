import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide StreamProvider;

import '../../core/constants/http_defaults.dart';
import '../../core/network/app_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/network/reachability.dart';
import '../../core/storage/preferences.dart';
import '../../core/storage/settings_repository.dart';
import '../models/stream_source.dart';
import 'miruro/miruro_stream_provider.dart';
import 'provider_config.dart';
import 'sample/demo_stream_provider.dart';
import 'stream_provider.dart';
import 'stream_validator.dart';
import 'template/template_stream_provider.dart';

/// Instantiate a provider implementation from its config entry.
StreamProvider? buildStreamProvider(ProviderSpec spec, Dio dio) {
  return switch (spec.type) {
    'demo' => DemoStreamProvider(spec),
    'template' => TemplateStreamProvider(spec, dio),
    'miruro' => MiruroStreamProvider(spec, dio),
    _ => null,
  };
}

/// The live, ranked set of playable candidates for one episode.
///
/// Candidates keep arriving after [ProviderOrchestrator.resolve] returns
/// (slower providers are still validating); the player asks for the next
/// best one whenever the active stream fails or stalls.
class ResolveSession {
  ResolveSession({required this.request, required this.preferredQuality});

  final EpisodeRequest request;
  final int preferredQuality;
  final Map<String, String> failures = {};
  final List<ValidatedStream> _candidates = [];
  final Completer<void> _done = Completer<void>();
  final Stopwatch _clock = Stopwatch()..start();
  final Set<int> _pendingPriorities = {};

  /// How long it took to have something playable.
  Duration? resolvedIn;

  List<ValidatedStream> get candidates => List.unmodifiable(_candidates);
  bool get isDone => _done.isCompleted;
  Future<void> get done => _done.future;

  void _add(Iterable<ValidatedStream> items) {
    for (final item in items) {
      if (_candidates.any((c) => c.id == item.id)) continue;
      _candidates.add(item);
    }
    _candidates.sort(_compare);
  }

  void _finish() {
    if (!_done.isCompleted) _done.complete();
  }

  /// Lower is better. Prefer the requested quality, then never-higher over
  /// higher (saves data), then provider priority, then measured latency.
  int _qualityScore(int? height) {
    if (height == null) return 500;
    if (height == preferredQuality) return 0;
    if (height < preferredQuality) return preferredQuality - height;
    return 1000 + (height - preferredQuality);
  }

  int _compare(ValidatedStream a, ValidatedStream b) {
    final q = _qualityScore(a.source.height).compareTo(_qualityScore(b.source.height));
    if (q != 0) return q;
    final p = a.providerPriority.compareTo(b.providerPriority);
    if (p != 0) return p;
    return a.latency.compareTo(b.latency);
  }

  /// True when nothing still pending could beat the current best.
  bool get _isIdeal {
    if (_candidates.isEmpty) return false;
    final best = _candidates.first;
    if (best.source.height != preferredQuality) return false;
    return _pendingPriorities.every((p) => p >= best.providerPriority);
  }

  /// Best candidate not in [exclude]; candidates from [avoidProviders] are
  /// only used when nothing else is left (a dead host usually takes all of
  /// its variants down with it).
  ValidatedStream? best({Set<String> exclude = const {}, Set<String> avoidProviders = const {}}) {
    ValidatedStream? fallback;
    for (final c in _candidates) {
      if (exclude.contains(c.id)) continue;
      if (avoidProviders.contains(c.providerId)) {
        fallback ??= c;
        continue;
      }
      return c;
    }
    return fallback;
  }

  /// Like [best], but waits for slower providers if nothing is left yet.
  Future<ValidatedStream?> nextAfterFailure({
    required Set<String> exclude,
    Set<String> avoidProviders = const {},
  }) async {
    final now = best(exclude: exclude, avoidProviders: avoidProviders);
    if (now != null || isDone) return now;
    await done.timeout(const Duration(seconds: 10), onTimeout: () {});
    return best(exclude: exclude, avoidProviders: avoidProviders);
  }

  /// One entry per quality for a provider (quality menu).
  List<ValidatedStream> qualitiesFor(String providerId) {
    final list = _candidates.where((c) => c.providerId == providerId).toList()
      ..sort((a, b) => (b.source.height ?? 0).compareTo(a.source.height ?? 0));
    return list;
  }

  /// The top candidate of each provider (source menu).
  List<ValidatedStream> bestPerProvider() {
    final seen = <String>{};
    return [
      for (final c in _candidates)
        if (seen.add(c.providerId)) c,
    ];
  }
}

class OrchestratorStatus {
  const OrchestratorStatus({
    this.configVersion,
    this.origin,
    this.providerCount = 0,
    this.enabledCount = 0,
    this.unknownTypes = const [],
    this.lastRefresh,
    this.refreshing = false,
  });

  final int? configVersion;
  final ConfigOrigin? origin;
  final int providerCount;
  final int enabledCount;
  final List<String> unknownTypes;
  final DateTime? lastRefresh;
  final bool refreshing;

  OrchestratorStatus copyWith({bool? refreshing}) => OrchestratorStatus(
        configVersion: configVersion,
        origin: origin,
        providerCount: providerCount,
        enabledCount: enabledCount,
        unknownTypes: unknownTypes,
        lastRefresh: lastRefresh,
        refreshing: refreshing ?? this.refreshing,
      );
}

class _CachedSession {
  _CachedSession(this.future) : createdAt = DateTime.now();

  final Future<ResolveSession> future;
  final DateTime createdAt;

  bool get isExpired => DateTime.now().difference(createdAt) > const Duration(minutes: 8);
}

/// Silent auto-failover stream resolver.
///
/// Every enabled provider is queried in parallel; each returned URL is
/// validated (and timed) in parallel; the first playable result is returned
/// after a short grace window that lets a better-ranked source win; and the
/// rest stay available as ordered backups for the player.
class ProviderOrchestrator {
  ProviderOrchestrator({
    required Dio dio,
    required StreamValidator validator,
    required ProviderConfigLoader loader,
  })  : _dio = dio,
        _validator = validator,
        _loader = loader;

  final Dio _dio;
  final StreamValidator _validator;
  final ProviderConfigLoader _loader;

  final ValueNotifier<OrchestratorStatus> status = ValueNotifier(const OrchestratorStatus());

  ProviderConfig? _config;
  List<StreamProvider> _providers = const [];
  Future<void>? _localLoad;
  final Map<String, _CachedSession> _sessions = {};

  ProviderConfig? get config => _config;
  List<StreamProvider> get providers => _providers;
  int get stallTimeoutSeconds => _config?.stallTimeoutSeconds ?? 5;

  /// Load the local config right away, then refresh from [remoteUrl] in the
  /// background (stale-while-revalidate).
  Future<void> init(String remoteUrl) {
    _localLoad ??= _loader.loadLocal().then(_apply).catchError((Object _) {});
    unawaited(_localLoad!.then((_) => refresh(remoteUrl)));
    return _localLoad!;
  }

  Future<bool> refresh(String remoteUrl) async {
    status.value = status.value.copyWith(refreshing: true);
    final remote = await _loader.fetchRemote(remoteUrl);
    if (remote != null) {
      _apply(remote);
    } else {
      status.value = status.value.copyWith(refreshing: false);
    }
    return remote != null;
  }

  /// Forget the cached remote copy and fall back to the bundled rules.
  Future<void> resetToBundled() async {
    await _loader.clearCache();
    _localLoad = null;
    _apply(await _loader.loadLocal());
  }

  void _apply(ProviderConfig config) {
    final previous = _config;
    _config = config;
    if (previous != null && config.fingerprint != null && previous.fingerprint == config.fingerprint) {
      // Same rules (the remote copy usually matches the cache): keep the
      // providers and every warmed-up session instead of starting cold.
      final s = status.value;
      status.value = OrchestratorStatus(
        configVersion: config.version,
        origin: config.origin,
        providerCount: s.providerCount,
        enabledCount: s.enabledCount,
        unknownTypes: s.unknownTypes,
        lastRefresh: DateTime.now(),
      );
      return;
    }
    final unknown = <String>[];
    final built = <StreamProvider>[];
    for (final spec in config.providers) {
      final p = buildStreamProvider(spec, _dio);
      if (p == null) {
        unknown.add(spec.type);
      } else {
        built.add(p);
      }
    }
    built.sort((a, b) => a.priority.compareTo(b.priority));
    _providers = built;
    _sessions.clear();
    status.value = OrchestratorStatus(
      configVersion: config.version,
      origin: config.origin,
      providerCount: built.length,
      enabledCount: built.where((p) => p.spec.enabled).length,
      unknownTypes: unknown,
      lastRefresh: DateTime.now(),
    );
  }

  String _key(EpisodeRequest r, int quality) => '${r.cacheKey}@$quality';

  /// Resolve playable candidates. Results are cached briefly so details
  /// screen warm-ups and next-episode prefetches make playback instant.
  Future<ResolveSession> resolve(
    EpisodeRequest request, {
    required int preferredQuality,
    bool fresh = false,
  }) {
    final key = _key(request, preferredQuality);
    final cached = _sessions[key];
    if (!fresh && cached != null && !cached.isExpired) return cached.future;

    final future = _run(request, preferredQuality);
    _sessions[key] = _CachedSession(future);
    future.then(
      (s) {
        if (s.candidates.isEmpty) _sessions.remove(key);
      },
      onError: (Object _) {
        _sessions.remove(key);
      },
    );
    return future;
  }

  /// Fire-and-forget warm-up.
  void prefetch(EpisodeRequest request, {required int preferredQuality}) {
    resolve(request, preferredQuality: preferredQuality).then((_) {}, onError: (Object _) {});
  }

  void invalidate(EpisodeRequest request, int preferredQuality) {
    _sessions.remove(_key(request, preferredQuality));
  }

  Future<ResolveSession> _run(EpisodeRequest request, int preferredQuality) async {
    if (_config == null) await (_localLoad ?? _loader.loadLocal().then(_apply));
    final active = _providers.where((p) => p.spec.enabled).toList();
    if (active.isEmpty) {
      throw const NoStreamsException('NO PROVIDERS ENABLED');
    }

    final session = ResolveSession(request: request, preferredQuality: preferredQuality);
    final firstHit = Completer<void>();
    final decided = Completer<void>();
    var pending = active.length;
    session._pendingPriorities.addAll(active.map((p) => p.priority));

    void settleIfIdeal() {
      if (session._isIdeal && !decided.isCompleted) decided.complete();
    }

    for (final provider in active) {
      unawaited(() async {
        try {
          final sources = await provider.resolve(request).timeout(HttpDefaults.providerTimeout);
          if (sources.isEmpty) session.failures[provider.id] = 'NO SOURCES';
          await Future.wait(
            sources.map((s) async {
              final validated = await _validator.validate(s, priority: provider.priority);
              if (validated.isEmpty) {
                session.failures.putIfAbsent(provider.id, () => 'UNREACHABLE');
                return;
              }
              session._add(validated);
              if (!firstHit.isCompleted) firstHit.complete();
              settleIfIdeal();
            }),
          );
        } catch (e) {
          session.failures[provider.id] = describeError(e);
        } finally {
          session._pendingPriorities.remove(provider.priority);
          pending--;
          if (pending == 0) {
            session._finish();
            if (!firstHit.isCompleted) firstHit.complete();
            if (!decided.isCompleted) decided.complete();
          } else {
            settleIfIdeal();
          }
        }
      }());
    }

    await firstHit.future;
    if (!decided.isCompleted) {
      await Future.any<void>([
        decided.future,
        Future<void>.delayed(HttpDefaults.resolveGraceWindow),
      ]);
    }
    session.resolvedIn = session._clock.elapsed;

    if (session.candidates.isEmpty) {
      final reasons = session.failures.entries.map((e) => '${e.key.toUpperCase()}: ${e.value}').join(' · ');
      throw NoStreamsException(
        reasons.isEmpty ? 'NO PLAYABLE SOURCE FOUND' : 'NO PLAYABLE SOURCE · $reasons',
        failures: Map.of(session.failures),
      );
    }
    return session;
  }
}

final providerConfigLoaderProvider = Provider<ProviderConfigLoader>(
  (ref) => ProviderConfigLoader(
    dio: ref.watch(dioProvider),
    prefs: ref.watch(sharedPreferencesProvider),
  ),
);

final streamValidatorProvider = Provider<StreamValidator>(
  (ref) => StreamValidator(ref.watch(reachabilityProvider)),
);

final providerOrchestratorProvider = Provider<ProviderOrchestrator>((ref) {
  final orchestrator = ProviderOrchestrator(
    dio: ref.watch(dioProvider),
    validator: ref.watch(streamValidatorProvider),
    loader: ref.watch(providerConfigLoaderProvider),
  );
  orchestrator.init(ref.read(settingsProvider).providerConfigUrl);
  ref.onDispose(orchestrator.status.dispose);
  return orchestrator;
});
