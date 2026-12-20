import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/constants/http_defaults.dart';
import '../../models/stream_source.dart';
import '../stream_provider.dart';

/// A rules-driven provider whose behaviour lives entirely in the remote
/// `providers.json`, so endpoints and extraction rules can be changed on
/// GitHub and reach every install without an app update.
///
/// Placeholders available in URLs: `{anilistId}`, `{malId}`, `{episode}`,
/// `{translation}` (`sub`/`dub`), `{query}` / `{title}` (URL-encoded best
/// title) and `{showId}` (result of the optional search step).
///
/// ```json
/// {
///   "headers": {"Referer": "https://example.com/"},
///   "search": {
///     "url": "https://example.com/api/search?q={query}",
///     "listPath": "results",
///     "idField": "id",
///     "titleField": "title"
///   },
///   "episode": {
///     "url": "https://example.com/api/episode/{showId}/{episode}?lang={translation}",
///     "listPath": "sources",
///     "urlField": "url",
///     "qualityField": "quality",
///     "kindField": "type",
///     "regex": "https?://[^\"'\\s]+\\.m3u8[^\"'\\s]*"
///   }
/// }
/// ```
/// `listPath` uses dot notation (`data.sources`, `results.0.items`). When it
/// is absent or yields nothing, `regex` is applied to the raw response body.
class TemplateStreamProvider extends StreamProvider {
  TemplateStreamProvider(super.spec, this._dio);

  final Dio _dio;

  Map<String, String> get _headers => headersFrom(spec.params['headers']);

  @override
  Future<List<StreamSource>> resolve(EpisodeRequest request, {CancelToken? cancelToken}) async {
    final episodeRule = (spec.params['episode'] as Map?)?.cast<String, dynamic>();
    final urlTemplate = episodeRule?['url'] as String?;
    if (episodeRule == null || urlTemplate == null) return const [];

    final vars = <String, String>{
      'anilistId': '${request.anilistId}',
      'malId': '${request.malId ?? ''}',
      'episode': '${request.episode}',
      'translation': request.translation.name,
      'query': request.primaryTitle,
      'title': request.primaryTitle,
    };

    if (urlTemplate.contains('{showId}')) {
      final showId = await _searchShowId(request, vars, cancelToken);
      if (showId == null) return const [];
      vars['showId'] = showId;
    }

    final body = await _fetch(_fill(urlTemplate, vars), episodeRule['method'] as String?, cancelToken);
    return _extractSources(body, episodeRule, request.translation);
  }

  Future<String?> _searchShowId(
    EpisodeRequest request,
    Map<String, String> vars,
    CancelToken? cancelToken,
  ) async {
    final rule = (spec.params['search'] as Map?)?.cast<String, dynamic>();
    final url = rule?['url'] as String?;
    if (rule == null || url == null) return null;

    for (final title in request.titles.take(3)) {
      final body = await _fetch(_fill(url, {...vars, 'query': title, 'title': title}), rule['method'] as String?, cancelToken);
      final regex = rule['regex'] as String?;
      final listPath = rule['listPath'] as String?;

      if (listPath != null) {
        final decoded = _tryJson(body);
        final list = _dig(decoded, listPath);
        if (list is List && list.isNotEmpty) {
          final idField = (rule['idField'] as String?) ?? 'id';
          final titleField = (rule['titleField'] as String?) ?? 'title';
          final best = _bestTitleMatch(list, title, titleField) ?? list.first;
          final id = _dig(best, idField);
          if (id != null) return id.toString();
        }
      }
      if (regex != null) {
        final m = RegExp(regex).firstMatch(body);
        if (m != null) return m.groupCount >= 1 ? m.group(1) : m.group(0);
      }
    }
    return null;
  }

  List<StreamSource> _extractSources(String body, Map<String, dynamic> rule, Translation translation) {
    final out = <StreamSource>[];
    final listPath = rule['listPath'] as String?;
    if (listPath != null) {
      final list = _dig(_tryJson(body), listPath);
      if (list is List) {
        final urlField = (rule['urlField'] as String?) ?? 'url';
        final qualityField = (rule['qualityField'] as String?) ?? 'quality';
        final kindField = (rule['kindField'] as String?) ?? 'type';
        for (final item in list) {
          final url = _dig(item, urlField);
          if (url is! String || url.isEmpty) continue;
          final quality = _dig(item, qualityField)?.toString();
          out.add(
            StreamSource(
              url: url,
              providerId: id,
              providerName: name,
              kind: StreamKind.parse(_dig(item, kindField)?.toString()),
              height: _heightFrom(quality),
              headers: {..._headers, ...headersFrom(_dig(item, 'headers'))},
              translation: translation,
              label: quality,
            ),
          );
        }
      }
    }
    final regex = rule['regex'] as String?;
    if (out.isEmpty && regex != null) {
      for (final m in RegExp(regex).allMatches(body)) {
        final url = (m.groupCount >= 1 ? m.group(1) : m.group(0))?.replaceAll(r'\/', '/');
        if (url == null || out.any((s) => s.url == url)) continue;
        out.add(StreamSource(url: url, providerId: id, providerName: name, headers: _headers, translation: translation));
      }
    }
    return out;
  }

  Future<String> _fetch(String url, String? method, CancelToken? cancelToken) async {
    final res = await _dio.request<String>(
      url,
      cancelToken: cancelToken,
      options: Options(
        method: (method ?? 'GET').toUpperCase(),
        headers: HttpDefaults.merge(_headers),
        responseType: ResponseType.plain,
      ),
    );
    return res.data ?? '';
  }

  static String _fill(String template, Map<String, String> vars) {
    return template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final value = vars[m.group(1)];
      return value == null ? m.group(0)! : Uri.encodeComponent(value);
    });
  }

  static Object? _tryJson(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// Walk `a.b.0.c` through decoded JSON.
  static Object? _dig(Object? node, String path) {
    var current = node;
    for (final part in path.split('.')) {
      if (part.isEmpty) continue;
      if (current is Map) {
        current = current[part];
      } else if (current is List) {
        final i = int.tryParse(part);
        if (i == null || i < 0 || i >= current.length) return null;
        current = current[i];
      } else {
        return null;
      }
    }
    return current;
  }

  static Object? _bestTitleMatch(List<dynamic> list, String title, String field) {
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final wanted = norm(title);
    Object? contains;
    for (final item in list) {
      final t = _dig(item, field);
      if (t is! String) continue;
      final n = norm(t);
      if (n == wanted) return item;
      if (contains == null && (n.contains(wanted) || wanted.contains(n))) contains = item;
    }
    return contains;
  }

  static int? _heightFrom(String? quality) {
    if (quality == null) return null;
    final m = RegExp(r'(\d{3,4})').firstMatch(quality);
    return m == null ? null : int.tryParse(m.group(1)!);
  }
}
