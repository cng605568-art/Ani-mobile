import 'anime_model.dart';

/// Playback position for a single episode.
class WatchProgress {
  const WatchProgress({
    required this.episode,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
  });

  final int episode;
  final int positionMs;
  final int durationMs;
  final DateTime updatedAt;

  Duration get position => Duration(milliseconds: positionMs);
  Duration get duration => Duration(milliseconds: durationMs);
  Duration get remaining => Duration(milliseconds: (durationMs - positionMs).clamp(0, durationMs).toInt());

  double get fraction => durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0).toDouble();

  /// Watched far enough to count as finished (credits are skippable).
  bool get isFinished => fraction >= 0.9;

  Map<String, dynamic> toJson() => {
        'e': episode,
        'p': positionMs,
        'd': durationMs,
        'u': updatedAt.millisecondsSinceEpoch,
      };

  factory WatchProgress.fromJson(Map<String, dynamic> j) => WatchProgress(
        episode: j['e'] as int,
        positionMs: j['p'] as int,
        durationMs: j['d'] as int,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(j['u'] as int),
      );
}

/// Everything remembered about one show.
class HistoryEntry {
  const HistoryEntry({
    required this.anime,
    required this.lastEpisode,
    required this.updatedAt,
    required this.episodes,
  });

  final AnimeSnapshot anime;
  final int lastEpisode;
  final DateTime updatedAt;
  final Map<int, WatchProgress> episodes;

  WatchProgress? get lastProgress => episodes[lastEpisode];

  /// Episode to offer next: the last one if unfinished, otherwise the one
  /// after it (bounded by [available] when known).
  int nextUp({int? available}) {
    final last = lastProgress;
    if (last == null || !last.isFinished) return lastEpisode;
    final next = lastEpisode + 1;
    final cap = available ?? anime.totalEpisodes;
    if (cap != null && cap > 0 && next > cap) return lastEpisode;
    return next;
  }

  /// True when the last episode is finished and there is nothing after it.
  bool get isCompleted {
    final last = lastProgress;
    final total = anime.totalEpisodes;
    return last != null && last.isFinished && total != null && lastEpisode >= total;
  }

  HistoryEntry copyWith({
    AnimeSnapshot? anime,
    int? lastEpisode,
    DateTime? updatedAt,
    Map<int, WatchProgress>? episodes,
  }) {
    return HistoryEntry(
      anime: anime ?? this.anime,
      lastEpisode: lastEpisode ?? this.lastEpisode,
      updatedAt: updatedAt ?? this.updatedAt,
      episodes: episodes ?? this.episodes,
    );
  }

  Map<String, dynamic> toJson() => {
        'anime': anime.toJson(),
        'last': lastEpisode,
        'u': updatedAt.millisecondsSinceEpoch,
        'eps': episodes.values.map((p) => p.toJson()).toList(),
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> j) {
    final eps = <int, WatchProgress>{};
    for (final raw in (j['eps'] as List? ?? const [])) {
      final p = WatchProgress.fromJson((raw as Map).cast<String, dynamic>());
      eps[p.episode] = p;
    }
    return HistoryEntry(
      anime: AnimeSnapshot.fromJson((j['anime'] as Map).cast<String, dynamic>()),
      lastEpisode: j['last'] as int,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(j['u'] as int),
      episodes: eps,
    );
  }
}
