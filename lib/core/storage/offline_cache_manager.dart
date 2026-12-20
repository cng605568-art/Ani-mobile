import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide StreamProvider;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/anime_model.dart';
import '../../data/models/cached_episode.dart';
import '../../data/models/stream_source.dart';
import '../../data/providers/provider_orchestrator.dart';
import '../../data/providers/stream_provider.dart';
import '../network/app_exception.dart';
import 'media_downloader.dart';
import 'preferences.dart';
import 'settings_repository.dart';

/// Commute Mode: a small, self-cleaning offline queue.
///
/// Episodes are resolved through the same orchestrator as streaming (so they
/// benefit from failover too), downloaded one at a time in the background
/// with parallel segment fetches, and deleted automatically once watched to
/// 90% so storage never bloats.
class OfflineCacheNotifier extends Notifier<Map<String, CachedEpisode>> {
  late SharedPreferences _prefs;
  final List<String> _queue = [];
  final Map<String, AnimeModel> _models = {};
  bool _running = false;
  String? _activeKey;
  CancelToken? _activeToken;
  DateTime _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Map<String, CachedEpisode> build() {
    _prefs = ref.read(sharedPreferencesProvider);
    ref.onDispose(() => _activeToken?.cancel());
    final raw = _prefs.getString(PrefKeys.offlineIndex);
    if (raw == null) return const {};
    try {
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      final map = <String, CachedEpisode>{};
      for (final j in list) {
        final e = CachedEpisode.fromJson(j);
        if (e.status == CacheStatus.done && (e.path == null || !File(e.path!).existsSync())) continue;
        // Downloads interrupted by the app closing resume automatically.
        map[e.key] = e.status.isActive ? e.copyWith(status: CacheStatus.queued, progress: 0) : e;
      }
      final pending = map.values.where((e) => e.status == CacheStatus.queued).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      if (pending.isNotEmpty) {
        _queue.addAll(pending.map((e) => e.key));
        Future<void>.delayed(const Duration(seconds: 3), _pump);
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  // ---------------------------------------------------------------- queries

  /// A finished download that can be played right now.
  CachedEpisode? playable(int animeId, int episode) {
    final e = state[CachedEpisode.keyFor(animeId, episode)];
    if (e == null || e.status != CacheStatus.done || e.path == null) return null;
    return File(e.path!).existsSync() ? e : null;
  }

  List<CachedEpisode> forAnime(int animeId) =>
      state.values.where((e) => e.anime.id == animeId).toList()..sort((a, b) => a.episode.compareTo(b.episode));

  int doneCountFor(int animeId) =>
      state.values.where((e) => e.anime.id == animeId && e.status == CacheStatus.done).length;

  int get totalBytes => state.values.fold(0, (sum, e) => sum + e.bytes);

  // ---------------------------------------------------------------- actions

  /// Queue the next [count] episodes starting at [fromEpisode].
  /// Returns how many were newly queued.
  int cacheNext(AnimeModel anime, {required int fromEpisode, int count = 3}) {
    final available = anime.availableEpisodes;
    var queued = 0;
    for (var ep = fromEpisode; ep < fromEpisode + count; ep++) {
      if (available > 0 && ep > available) break;
      if (_enqueue(anime, ep)) queued++;
    }
    if (queued > 0) _pump();
    return queued;
  }

  bool cacheEpisode(AnimeModel anime, int episode) {
    final added = _enqueue(anime, episode);
    if (added) _pump();
    return added;
  }

  bool _enqueue(AnimeModel anime, int episode) {
    final key = CachedEpisode.keyFor(anime.id, episode);
    final existing = state[key];
    if (existing != null && (existing.status == CacheStatus.done || existing.status.isActive)) {
      return false;
    }
    _models[key] = anime;
    state = {
      ...state,
      key: CachedEpisode(
        anime: anime.toSnapshot(),
        episode: episode,
        status: CacheStatus.queued,
        createdAt: DateTime.now(),
      ),
    };
    _queue.add(key);
    _persist();
    return true;
  }

  Future<void> remove(int animeId, int episode) async {
    final key = CachedEpisode.keyFor(animeId, episode);
    _queue.remove(key);
    if (_activeKey == key) _activeToken?.cancel();
    if (!state.containsKey(key)) return;
    state = {...state}..remove(key);
    _persist();
    await _deleteDir(animeId, episode);
  }

  /// Called by the player when an episode reaches 90% and is closed.
  Future<void> onEpisodeWatched(int animeId, int episode) async {
    final e = state[CachedEpisode.keyFor(animeId, episode)];
    if (e != null && e.status == CacheStatus.done) await remove(animeId, episode);
  }

  Future<void> clearAll() async {
    _queue.clear();
    _activeToken?.cancel();
    state = const {};
    _persist();
    try {
      final root = await _root();
      if (root.existsSync()) await root.delete(recursive: true);
    } catch (_) {}
  }

  // ---------------------------------------------------------------- worker

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (_queue.isNotEmpty) {
        final key = _queue.removeAt(0);
        final entry = state[key];
        if (entry == null || entry.status != CacheStatus.queued) continue;
        await _process(entry);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _process(CachedEpisode entry) async {
    final key = entry.key;
    final token = CancelToken();
    _activeKey = key;
    _activeToken = token;
    _update(key, (e) => e.copyWith(status: CacheStatus.resolving, progress: 0));

    final settings = ref.read(settingsProvider);
    final orchestrator = ref.read(providerOrchestratorProvider);
    final downloader = ref.read(mediaDownloaderProvider);
    final anime = _models[key] ?? AnimeModel.fromSnapshot(entry.anime);
    final request = EpisodeRequest.fromAnime(anime, entry.episode, settings.translation);

    String? lastError;
    try {
      final session = await orchestrator.resolve(request, preferredQuality: settings.cacheQuality);
      final tried = <String>{};
      for (var attempt = 0; attempt < 3; attempt++) {
        if (token.isCancelled) return;
        final candidate = await session.nextAfterFailure(exclude: tried);
        if (candidate == null) break;
        tried.add(candidate.id);
        final dir = await _dirFor(entry.anime.id, entry.episode);
        if (dir.existsSync()) await dir.delete(recursive: true);
        _update(
          key,
          (e) => e.copyWith(
            status: CacheStatus.downloading,
            progress: 0,
            qualityLabel: candidate.source.qualityLabel,
            providerName: candidate.source.providerName,
          ),
        );
        try {
          final result = await downloader.download(
            source: candidate.source,
            dir: dir,
            preferredHeight: settings.cacheQuality,
            cancelToken: token,
            onProgress: (p) => _onProgress(key, p),
          );
          _update(
            key,
            (e) => e.copyWith(status: CacheStatus.done, progress: 1, path: result.path, bytes: result.bytes),
          );
          _persist();
          return;
        } on DioException catch (e) {
          if (e.type == DioExceptionType.cancel) return;
          lastError = describeError(e);
        } catch (e) {
          lastError = describeError(e);
        }
      }
    } catch (e) {
      lastError = describeError(e);
    } finally {
      if (_activeKey == key) {
        _activeKey = null;
        _activeToken = null;
      }
    }

    if (state.containsKey(key) && state[key]!.status != CacheStatus.done) {
      _update(key, (e) => e.copyWith(status: CacheStatus.failed, error: lastError ?? 'DOWNLOAD FAILED'));
      _persist();
      await _deleteDir(entry.anime.id, entry.episode);
    }
  }

  void _onProgress(String key, double p) {
    final now = DateTime.now();
    if (p < 1 && now.difference(_lastProgressEmit) < const Duration(milliseconds: 250)) return;
    _lastProgressEmit = now;
    _update(key, (e) => e.copyWith(progress: p.clamp(0.0, 1.0).toDouble()));
  }

  void _update(String key, CachedEpisode Function(CachedEpisode e) change) {
    final current = state[key];
    if (current == null) return;
    state = {...state, key: change(current)};
  }

  void _persist() {
    final list = state.values.map((e) => e.toJson()).toList();
    _prefs.setString(PrefKeys.offlineIndex, jsonEncode(list));
  }

  Future<Directory> _root() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/offline');
  }

  Future<Directory> _dirFor(int animeId, int episode) async {
    final root = await _root();
    return Directory('${root.path}/$animeId/$episode');
  }

  Future<void> _deleteDir(int animeId, int episode) async {
    try {
      final dir = await _dirFor(animeId, episode);
      if (dir.existsSync()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}

final offlineCacheProvider =
    NotifierProvider<OfflineCacheNotifier, Map<String, CachedEpisode>>(OfflineCacheNotifier.new);

/// A playable local source for an offline episode.
StreamSource offlineSource(CachedEpisode e) => StreamSource(
      url: e.path!,
      providerId: 'offline',
      providerName: 'OFFLINE',
      kind: e.path!.endsWith('.m3u8') ? StreamKind.hls : StreamKind.mp4,
      label: e.qualityLabel,
      isLocal: true,
    );
