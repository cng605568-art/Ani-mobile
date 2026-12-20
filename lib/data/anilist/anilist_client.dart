import 'dart:collection';

import 'package:dio/dio.dart';

import '../../core/constants/api_endpoints.dart';
import '../../core/network/app_exception.dart';
import '../models/anime_model.dart';
import 'anilist_queries.dart';

/// Search filters offered by the search screen.
enum FormatFilter {
  all(null, 'ALL'),
  tv('TV', 'TV'),
  movie('MOVIE', 'MOVIE'),
  ova('OVA', 'OVA'),
  ona('ONA', 'ONA');

  const FormatFilter(this.value, this.label);

  final String? value;
  final String label;
}

/// Thin AniList GraphQL client with small in-memory caches, so moving back
/// and forth between screens never re-fetches what was just on screen.
class AniListClient {
  AniListClient(this._dio);

  final Dio _dio;

  final Map<int, AnimeModel> _details = {};
  final LinkedHashMap<String, List<AnimeModel>> _searchCache = LinkedHashMap();
  List<AnimeModel>? _trending;
  DateTime? _trendingAt;

  /// Return a previously fetched details object, if any.
  AnimeModel? cachedDetails(int id) => _details[id];

  /// Return cached search results, if any (used for zero-latency retyping).
  List<AnimeModel>? cachedSearch(String query, FormatFilter format) =>
      _searchCache[_searchKey(query, format)];

  Future<List<AnimeModel>> trending({bool force = false}) async {
    final fresh = _trendingAt != null &&
        DateTime.now().difference(_trendingAt!) < const Duration(minutes: 10);
    if (!force && fresh && _trending != null) return _trending!;
    final data = await _query(AniListQueries.trending, {'page': 1, 'perPage': 36});
    final list = _mediaList(data);
    _trending = list;
    _trendingAt = DateTime.now();
    return list;
  }

  Future<List<AnimeModel>> search(String query, {FormatFilter format = FormatFilter.all}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final key = _searchKey(q, format);
    final hit = _searchCache[key];
    if (hit != null) return hit;
    // Omit `format` entirely for "all": an explicit null is not the same as
    // "no filter" to every GraphQL server.
    final data = await _query(AniListQueries.search, {
      'search': q,
      if (format.value != null) 'format': format.value,
      'perPage': 30,
    });
    final list = _mediaList(data);
    _searchCache[key] = list;
    while (_searchCache.length > 60) {
      _searchCache.remove(_searchCache.keys.first);
    }
    return list;
  }

  Future<AnimeModel> details(int id, {bool force = false}) async {
    final hit = _details[id];
    if (!force && hit != null && hit.description != null) return hit;
    final data = await _query(AniListQueries.details, {'id': id});
    final media = data['Media'];
    if (media is! Map) throw const AppException('ANIME NOT FOUND');
    final anime = AnimeModel.fromAniList(media.cast<String, dynamic>());
    _details[id] = anime;
    return anime;
  }

  String _searchKey(String q, FormatFilter f) => '${f.name}|${q.trim().toLowerCase()}';

  List<AnimeModel> _mediaList(Map<String, dynamic> data) {
    final media = ((data['Page'] as Map?)?['media'] as List?) ?? const [];
    final out = <AnimeModel>[];
    for (final m in media) {
      if (m is! Map) continue;
      final anime = AnimeModel.fromAniList(m.cast<String, dynamic>());
      out.add(anime);
      _details.putIfAbsent(anime.id, () => anime);
    }
    return out;
  }

  Future<Map<String, dynamic>> _query(String query, Map<String, dynamic> variables) async {
    final res = await _dio.post<Map<String, dynamic>>(
      ApiEndpoints.anilistGraphql,
      data: {'query': query, 'variables': variables},
      options: Options(
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        responseType: ResponseType.json,
      ),
    );
    final body = res.data;
    if (body == null) throw const AppException('EMPTY RESPONSE FROM ANILIST');
    final errors = body['errors'];
    if (errors is List && errors.isNotEmpty) {
      final message = (errors.first as Map?)?['message']?.toString() ?? 'ANILIST ERROR';
      throw AppException(message.toUpperCase());
    }
    final data = body['data'];
    if (data is! Map) throw const AppException('MALFORMED ANILIST RESPONSE');
    return data.cast<String, dynamic>();
  }
}
