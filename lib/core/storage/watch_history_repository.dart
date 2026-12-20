import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/anime_model.dart';
import '../../data/models/watch_progress.dart';
import 'preferences.dart';

/// Watch history and per-episode timestamps, persisted to shared_preferences.
///
/// The state is a map of AniList id -> [HistoryEntry], so the Continue
/// Watching strip and episode lists rebuild as progress is saved.
class WatchHistoryNotifier extends Notifier<Map<int, HistoryEntry>> {
  static const int _maxEntries = 80;
  Timer? _persistTimer;
  late SharedPreferences _prefs;

  @override
  Map<int, HistoryEntry> build() {
    _prefs = ref.read(sharedPreferencesProvider);
    ref.onDispose(() => _persistTimer?.cancel());
    final raw = _prefs.getString(PrefKeys.history);
    if (raw == null) return const {};
    try {
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      return {
        for (final j in list)
          (j['anime'] as Map)['id'] as int: HistoryEntry.fromJson(j),
      };
    } catch (_) {
      return const {};
    }
  }

  /// Entries newest first.
  List<HistoryEntry> get sorted =>
      state.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  /// Shows worth offering in Continue Watching.
  List<HistoryEntry> continueWatching() =>
      sorted.where((e) => !e.isCompleted).take(20).toList();

  /// The episode Instant Resume should reopen.
  HistoryEntry? lastWatched() {
    final list = sorted;
    return list.isEmpty ? null : list.first;
  }

  WatchProgress? progressFor(int animeId, int episode) => state[animeId]?.episodes[episode];

  void saveProgress({
    required AnimeSnapshot anime,
    required int episode,
    required Duration position,
    required Duration duration,
  }) {
    if (duration <= Duration.zero) return;
    final now = DateTime.now();
    final existing = state[anime.id];
    final progress = WatchProgress(
      episode: episode,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      updatedAt: now,
    );
    final episodes = <int, WatchProgress>{...?existing?.episodes, episode: progress};
    final entry = HistoryEntry(
      anime: anime,
      lastEpisode: episode,
      updatedAt: now,
      episodes: episodes,
    );
    state = {...state, anime.id: entry};
    _schedulePersist();
  }

  void remove(int animeId) {
    if (!state.containsKey(animeId)) return;
    state = {...state}..remove(animeId);
    _schedulePersist();
  }

  void clear() {
    state = const {};
    _schedulePersist();
  }

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 800), _persistNow);
  }

  /// Write immediately (used when the player closes).
  void flush() {
    _persistTimer?.cancel();
    _persistNow();
  }

  void _persistNow() {
    final entries = sorted.take(_maxEntries).map((e) => e.toJson()).toList();
    _prefs.setString(PrefKeys.history, jsonEncode(entries));
  }
}

final watchHistoryProvider =
    NotifierProvider<WatchHistoryNotifier, Map<int, HistoryEntry>>(WatchHistoryNotifier.new);
