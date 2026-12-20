import 'anime_model.dart';

enum CacheStatus {
  queued,
  resolving,
  downloading,
  done,
  failed;

  bool get isActive => this == queued || this == resolving || this == downloading;

  static CacheStatus parse(String? v) =>
      CacheStatus.values.firstWhere((s) => s.name == v, orElse: () => CacheStatus.failed);
}

/// One episode in the Commute Mode offline cache.
class CachedEpisode {
  const CachedEpisode({
    required this.anime,
    required this.episode,
    required this.status,
    required this.createdAt,
    this.progress = 0,
    this.path,
    this.bytes = 0,
    this.qualityLabel,
    this.providerName,
    this.error,
  });

  final AnimeSnapshot anime;
  final int episode;
  final CacheStatus status;
  final DateTime createdAt;

  /// 0..1 while downloading.
  final double progress;

  /// Absolute path of the playable file (`index.m3u8`, `master.m3u8` or `video.mp4`).
  final String? path;
  final int bytes;
  final String? qualityLabel;
  final String? providerName;
  final String? error;

  String get key => keyFor(anime.id, episode);

  static String keyFor(int animeId, int episode) => '$animeId:$episode';

  CachedEpisode copyWith({
    CacheStatus? status,
    double? progress,
    String? path,
    int? bytes,
    String? qualityLabel,
    String? providerName,
    String? error,
  }) {
    return CachedEpisode(
      anime: anime,
      episode: episode,
      status: status ?? this.status,
      createdAt: createdAt,
      progress: progress ?? this.progress,
      path: path ?? this.path,
      bytes: bytes ?? this.bytes,
      qualityLabel: qualityLabel ?? this.qualityLabel,
      providerName: providerName ?? this.providerName,
      error: error,
    );
  }

  Map<String, dynamic> toJson() => {
        'anime': anime.toJson(),
        'ep': episode,
        'status': status.name,
        'created': createdAt.millisecondsSinceEpoch,
        'path': path,
        'bytes': bytes,
        'quality': qualityLabel,
        'provider': providerName,
        'error': error,
      };

  factory CachedEpisode.fromJson(Map<String, dynamic> j) => CachedEpisode(
        anime: AnimeSnapshot.fromJson((j['anime'] as Map).cast<String, dynamic>()),
        episode: j['ep'] as int,
        status: CacheStatus.parse(j['status'] as String?),
        createdAt: DateTime.fromMillisecondsSinceEpoch(j['created'] as int),
        path: j['path'] as String?,
        bytes: (j['bytes'] as int?) ?? 0,
        qualityLabel: j['quality'] as String?,
        providerName: j['provider'] as String?,
        error: j['error'] as String?,
      );
}
