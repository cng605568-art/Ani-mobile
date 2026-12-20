import 'package:dio/dio.dart';

import '../models/anime_model.dart';
import '../models/stream_source.dart';
import 'provider_config.dart';

/// Everything a provider might need to find an episode.
class EpisodeRequest {
  const EpisodeRequest({
    required this.anilistId,
    required this.episode,
    required this.titles,
    this.malId,
    this.translation = Translation.sub,
    this.totalEpisodes,
    this.year,
  });

  factory EpisodeRequest.fromAnime(AnimeModel anime, int episode, Translation translation) {
    return EpisodeRequest(
      anilistId: anime.id,
      malId: anime.idMal,
      episode: episode,
      titles: anime.searchTitles,
      translation: translation,
      totalEpisodes: anime.availableEpisodes == 0 ? anime.episodes : anime.availableEpisodes,
      year: anime.seasonYear,
    );
  }

  final int anilistId;
  final int? malId;
  final int episode;

  /// Best title first (English, Romaji, synonyms, native).
  final List<String> titles;
  final Translation translation;
  final int? totalEpisodes;
  final int? year;

  String get primaryTitle => titles.isEmpty ? '' : titles.first;

  String get cacheKey => '$anilistId:$episode:${translation.name}';

  EpisodeRequest withEpisode(int episode) => EpisodeRequest(
        anilistId: anilistId,
        malId: malId,
        episode: episode,
        titles: titles,
        translation: translation,
        totalEpisodes: totalEpisodes,
        year: year,
      );
}

/// A source of playable streams. Implementations are created from the
/// (hot-updatable) provider config, so new sources and new scraping rules can
/// ship without an app release.
///
/// Note: Riverpod also exports a `StreamProvider`; files that import both use
/// `hide StreamProvider` on the Riverpod import.
abstract class StreamProvider {
  StreamProvider(this.spec);

  final ProviderSpec spec;

  String get id => spec.id;
  String get name => spec.name;
  int get priority => spec.priority;

  /// Return candidate sources. They are validated (and timed) by the
  /// orchestrator, so returning a few extra mirrors is cheap and useful.
  Future<List<StreamSource>> resolve(EpisodeRequest request, {CancelToken? cancelToken});
}

/// Read a `{"Header": "value"}` map out of loosely-typed JSON.
Map<String, String> headersFrom(Object? raw) {
  if (raw is! Map) return const {};
  return {
    for (final e in raw.entries)
      if (e.key is String && e.value != null) e.key as String: e.value.toString(),
  };
}
