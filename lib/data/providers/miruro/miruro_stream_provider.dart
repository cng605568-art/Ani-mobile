import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../../../core/constants/http_defaults.dart';
import '../../../core/network/app_exception.dart';
import '../../models/stream_source.dart';
import '../stream_provider.dart';

/// Resolves streams straight from Miruro's server-rendered pages, with the
/// same two steps ani-cli uses, so no backend API is involved:
///
/// 1. **Show lookup.** `GET {baseUrl}/search?q={title}` and pick the result
///    whose `external_ids.anilist` equals the requested AniList id (MAL id as
///    a fallback when a result carries no AniList id). The show path
///    (`/watch/{miruroId}`) is cached per AniList id, so switching episodes
///    costs a single request.
/// 2. **Episode.** `GET {baseUrl}{showPath}/x?ep={episode}` and read the
///    SvelteKit payload: `tracks` → `providers` → `servers` → `streams`,
///    plus per-provider subtitles and per-server `Referer`/`Origin` headers.
///    If that structure ever changes, raw `.m3u8` URLs are scraped instead.
///
/// Every server comes back as its own candidate (provider id
/// `miruro:{upstream}:{server}`), so the validator can rank them and a dead
/// host only takes its own streams out of the failover order.
///
/// Config params (all optional), hot-updatable through `providers.json`:
/// ```json
/// {
///   "baseUrl": "https://miruro.cx",
///   "headers": {"Cookie": "..."}
/// }
/// ```
class MiruroStreamProvider extends StreamProvider {
  MiruroStreamProvider(super.spec, this._dio, {Map<String, String>? showPaths})
      : _showPaths = showPaths ?? _sharedShowPaths;

  static const String defaultBaseUrl = 'https://miruro.cx';

  /// Search attempts per show (best title first).
  static const int _maxSearchTitles = 3;

  final Dio _dio;

  /// `{baseUrl}#{anilistId}` → Miruro show path, e.g.
  /// `/watch/wHWR9m4VQ8GLW4GP9_ZTblQXn9f0phB8`. Shared by every instance,
  /// because the orchestrator rebuilds providers when the config refreshes.
  static final Map<String, String> _sharedShowPaths = {};
  final Map<String, String> _showPaths;

  late final String _baseUrl = _normalizeBaseUrl(spec.params['baseUrl']);

  late final Map<String, String> _pageHeaders = HttpDefaults.merge({
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
    'Referer': '$_baseUrl/',
    'Origin': _baseUrl,
    ...headersFrom(spec.params['headers']),
  });

  @override
  Future<List<StreamSource>> resolve(EpisodeRequest request, {CancelToken? cancelToken}) async {
    final showPath = await _findShowPath(request, cancelToken);
    if (showPath == null) return const [];

    final String page;
    try {
      page = await _get('$showPath/x', {'ep': '${request.episode}'}, cancelToken);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      // The show moved: search again next time instead of failing forever.
      if (code == 404 || code == 410) _showPaths.remove(_cacheKey(request));
      rethrow;
    }
    return _parseEpisodePage(page, request);
  }

  // ------------------------------------------------------------ step 1: show

  Future<String?> _findShowPath(EpisodeRequest request, CancelToken? cancelToken) async {
    final cached = _showPaths[_cacheKey(request)];
    if (cached != null) return cached;

    Object? lastError;
    for (final title in _searchTitles(request)) {
      final String page;
      try {
        page = await _get('/search', {'q': title}, cancelToken);
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) rethrow;
        lastError = e;
        continue;
      }
      final path = _matchShowPath(page, request);
      if (path != null) return _showPaths[_cacheKey(request)] = path;
    }
    if (lastError != null) throw lastError;
    return null;
  }

  String _cacheKey(EpisodeRequest request) => '$_baseUrl#${request.anilistId}';

  static List<String> _searchTitles(EpisodeRequest request) {
    final seen = <String>{};
    final titles = <String>[];
    for (final raw in [request.primaryTitle, ...request.titles]) {
      final title = raw.trim();
      if (title.isEmpty || !seen.add(title.toLowerCase())) continue;
      titles.add(title);
      if (titles.length == _maxSearchTitles) break;
    }
    return titles;
  }

  static String? _matchShowPath(String html, EpisodeRequest request) {
    for (final owner in _payloadsOwning(html, 'items')) {
      Map<String, Object?>? byMal;
      for (final item in (owner['items'] as List).whereType<Map<String, Object?>>()) {
        final miruroId = _str(item['id']);
        if (miruroId == null) continue;
        final external = item['external_ids'] ?? item['externalIds'];
        final ids = external is Map ? external : const <String, Object?>{};
        final anilist = {
          ..._idsOf(ids['anilist']),
          ..._idsOf(item['anilist']),
          ..._idsOf(item['anilistId']),
          ..._idsOf(item['anilist_id']),
        };
        if (anilist.contains(request.anilistId)) return _watchPath(miruroId);
        final malId = request.malId;
        if (byMal == null && anilist.isEmpty && malId != null) {
          final mal = {..._idsOf(ids['mal']), ..._idsOf(item['malId']), ..._idsOf(item['idMal'])};
          if (mal.contains(malId)) byMal = item;
        }
      }
      final fallback = _str(byMal?['id']);
      if (fallback != null) return _watchPath(fallback);
    }
    return null;
  }

  static String _watchPath(String miruroId) => '/watch/${Uri.encodeComponent(miruroId)}';

  /// `["154587"]`, `154587`, `"154587"` or `{id: 154587}` → `{154587}`.
  static Set<int> _idsOf(Object? value) {
    if (value is List) return {for (final v in value) ..._idsOf(v)};
    if (value is Map) return _idsOf(value['id']);
    if (value is num) return {value.toInt()};
    if (value is String) {
      final id = int.tryParse(value.trim());
      return id == null ? const {} : {id};
    }
    return const {};
  }

  // ---------------------------------------------------------- step 2: episode

  List<StreamSource> _parseEpisodePage(String html, EpisodeRequest request) {
    final owner = _payloadsOwning(html, 'tracks').firstOrNull;
    if (owner == null) return _sourcesFromRegex(html, request);
    // Miruro answers an unreleased episode with the latest one instead.
    if (!_isEpisode(owner['episodeNumber'] ?? owner['number'], request.episode)) return const [];
    return _sourcesFromTracks(owner['tracks'] as List, request);
  }

  static bool _isEpisode(Object? value, int episode) {
    final n = value is num ? value : num.tryParse('${value ?? ''}');
    return n == null || n == episode;
  }

  List<StreamSource> _sourcesFromTracks(List<dynamic> tracks, EpisodeRequest request) {
    // Soft subs first (ani-cli order), then hard subs, then unlabelled tracks.
    final wanted = <(int, int, Map<String, Object?>)>[];
    var index = 0;
    for (final track in tracks.whereType<Map<String, Object?>>()) {
      final label = _str(track['track'] ?? track['type'] ?? track['category'] ?? track['audio']);
      final rank = _trackRank(label, request.translation);
      if (rank != null) wanted.add((rank, index++, track));
    }
    wanted.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));

    final out = <StreamSource>[];
    final seen = <String>{};
    for (final (_, _, track) in wanted) {
      final providers = track['providers'];
      for (final upstream in _maps(providers is List ? providers : [track])) {
        final upstreamName = _str(upstream['provider'] ?? upstream['name']) ?? 'default';
        final subtitles = request.translation == Translation.dub
            ? const <ExternalSubtitle>[]
            : _subtitlesFrom(upstream['subtitles']);
        final servers = upstream['servers'];
        for (final server in _maps(servers is List ? servers : [upstream])) {
          final serverName = _str(server['server'] ?? server['name']);
          final headers = _streamHeaders(server['headers']);
          final streams = server['streams'] ?? server['sources'];
          if (streams is! List) continue; // iframe-only servers carry `embed` instead
          for (final stream in _maps(streams)) {
            final url = _absoluteUrl(_str(stream['url'] ?? stream['file'] ?? stream['src']));
            if (url == null || !seen.add(url)) continue;
            final quality = _str(stream['quality']);
            out.add(
              StreamSource(
                url: url,
                providerId: _sourceId(upstreamName, serverName),
                providerName: _sourceName(upstreamName, serverName),
                kind: _kindOf(_str(stream['format'] ?? stream['type']), url),
                height: _heightOf(stream['resolution']) ?? _heightOf(stream['height']) ?? _heightOf(quality),
                headers: {...headers, ...headersFrom(stream['headers'])},
                translation: request.translation,
                subtitles: subtitles,
                label: quality,
              ),
            );
          }
        }
      }
    }
    return out;
  }

  /// Where a Miruro track ranks for [translation], or null when it doesn't
  /// match. Unlabelled tracks are kept (last) so a renamed field still plays.
  static int? _trackRank(String? track, Translation translation) {
    final t = track?.trim().toLowerCase();
    if (t == null || t.isEmpty) return 2;
    final isDub = t.contains('dub');
    if (translation == Translation.dub) return isDub ? 0 : null;
    if (isDub || t == 'raw') return null;
    if (t == 'ssub' || t.contains('soft')) return 0; // separate subtitle files
    return 1; // `sub` / `hsub`: subtitles burned into the video
  }

  /// Raw `.m3u8` URLs, used only when the structured payload can't be read.
  List<StreamSource> _sourcesFromRegex(String html, EpisodeRequest request) {
    final marker = _episodeMarker.firstMatch(html);
    if (marker != null && !_isEpisode(marker.group(1), request.episode)) return const [];

    final start = html.indexOf('tracks:');
    final end = start < 0 ? -1 : html.indexOf('config:', start);
    final region = (start < 0 ? html : html.substring(start, end < 0 ? html.length : end))
        .replaceAll(r'\/', '/')
        .replaceAll(r'\u002F', '/');

    final out = <StreamSource>[];
    for (final m in _m3u8Url.allMatches(region)) {
      final url = m.group(0)!;
      if (out.any((s) => s.url == url)) continue;
      out.add(
        StreamSource(
          url: url,
          providerId: id,
          providerName: name,
          kind: StreamKind.hls,
          headers: _headersNear(region, m.start),
          translation: request.translation,
        ),
      );
    }
    return out;
  }

  /// The `Referer`/`Origin` of the server block a scraped URL sits in.
  Map<String, String> _headersNear(String region, int at) {
    final window = region.substring(math.max(0, at - 2000), at);
    String? last(RegExp pattern) {
      final matches = pattern.allMatches(window);
      return matches.isEmpty ? null : matches.last.group(1);
    }

    final headers = <String, String>{};
    final referer = last(_refererField);
    final origin = last(_originField);
    if (referer != null) headers['Referer'] = referer;
    if (origin != null) headers['Origin'] = origin;
    if (headers.isEmpty) return {'Referer': '$_baseUrl/', 'Origin': _baseUrl};
    return _streamHeaders(headers);
  }

  // ------------------------------------------------------------------ helpers

  Future<String> _get(String path, Map<String, String> query, CancelToken? cancelToken) async {
    try {
      final res = await _dio.get<String>(
        '$_baseUrl$path',
        queryParameters: query,
        cancelToken: cancelToken,
        options: Options(headers: _pageHeaders, responseType: ResponseType.plain),
      );
      final body = res.data ?? '';
      if (_isChallenge(body)) throw const AppException('BLOCKED BY CLOUDFLARE');
      return body;
    } on DioException catch (e) {
      final data = e.response?.data;
      if (data is String && _isChallenge(data)) throw AppException('BLOCKED BY CLOUDFLARE', cause: e);
      rethrow;
    }
  }

  static bool _isChallenge(String body) => body.contains('<title>Just a moment');

  String _sourceId(String upstream, String? server) => server == null ? '$id:$upstream' : '$id:$upstream:$server';

  /// `MIRURO·SUN·ICARUS-3-1`
  String _sourceName(String upstream, String? server) => [
        name,
        upstream.toUpperCase(),
        if (server != null) _shortServer(server),
      ].where((p) => p.isNotEmpty).join('·');

  /// `cf01a14a6b814275aead07f5f050e72edf-cloudflare-3` → `CLOUDFLARE-3`.
  static String _shortServer(String server) {
    final cleaned = server
        .replaceAll(_hexRun, '')
        .replaceAll(RegExp('-{2,}'), '-')
        .replaceAll(RegExp(r'^[-_.]+|[-_.]+$'), '');
    final label = (cleaned.isEmpty ? server : cleaned).toUpperCase();
    return label.length > 18 ? label.substring(0, 18) : label;
  }

  /// Copies the server's headers and derives `Origin` from `Referer` when
  /// only the latter is given (as ani-cli does).
  static Map<String, String> _streamHeaders(Object? raw) {
    final headers = {...headersFrom(raw)};
    final hasOrigin = headers.keys.any((k) => k.toLowerCase() == 'origin');
    final referer = headers['Referer'] ?? headers['referer'];
    if (!hasOrigin && referer != null) {
      final uri = Uri.tryParse(referer);
      if (uri != null && (uri.isScheme('http') || uri.isScheme('https')) && uri.host.isNotEmpty) {
        headers['Origin'] = uri.origin;
      }
    }
    return headers;
  }

  static List<ExternalSubtitle> _subtitlesFrom(Object? raw) {
    if (raw is! List) return const [];
    // The player loads the first track: English, not forced, default first.
    final scored = <(int, int, ExternalSubtitle)>[];
    var index = 0;
    for (final s in _maps(raw)) {
      final kind = _str(s['kind'])?.toLowerCase();
      if (kind == 'thumbnails' || kind == 'chapters') continue;
      final url = _absoluteUrl(_str(s['file'] ?? s['url'] ?? s['src']));
      if (url == null) continue;
      final language = _str(s['language'] ?? s['lang'] ?? s['srclang']);
      final label = _str(s['label'] ?? s['name']);
      final score = (_isEnglish(language, label) ? 0 : 4) +
          ((label ?? '').toLowerCase().contains('forced') ? 2 : 0) +
          (s['default'] == true ? 0 : 1);
      scored.add((score, index++, ExternalSubtitle(url: url, language: language, label: label)));
    }
    scored.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final s in scored) s.$3];
  }

  static bool _isEnglish(String? language, String? label) {
    final lang = language?.toLowerCase() ?? '';
    if (lang == 'en' || lang == 'eng' || lang == 'english' || lang.startsWith('en-')) return true;
    return (label ?? '').toLowerCase().startsWith('english');
  }

  static StreamKind _kindOf(String? format, String url) {
    final kind = StreamKind.parse(format);
    return kind == StreamKind.unknown ? StreamKind.guess(url) : kind;
  }

  /// `1080`, `"1080p"` or `"1920x1080"` → 1080.
  static int? _heightOf(Object? value) {
    if (value is num) return value > 0 ? value.toInt() : null;
    if (value is! String) return null;
    final m = _resolution.firstMatch(value) ?? _digits.firstMatch(value);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  static String? _absoluteUrl(String? url) {
    if (url == null) return null;
    if (url.startsWith('//')) return 'https:$url';
    return url.startsWith('http://') || url.startsWith('https://') ? url : null;
  }

  static String? _str(Object? value) {
    if (value is String) return value.trim().isEmpty ? null : value.trim();
    if (value is num) return '$value';
    return null;
  }

  static Iterable<Map<String, Object?>> _maps(List<dynamic> list) => list.whereType<Map<String, Object?>>();

  static String _normalizeBaseUrl(Object? raw) {
    final value = raw is String ? raw.trim() : '';
    final base = value.isEmpty ? defaultBaseUrl : value;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  static final RegExp _episodeMarker = RegExp(r'episodeNumber:\s*"?(\d+(?:\.\d+)?)');
  static final RegExp _m3u8Url = RegExp(r'''https?://[^"'\s<>\\]+?\.m3u8(?:\?[^"'\s<>\\]*)?''');
  static final RegExp _refererField = RegExp(r'''Referer"?\s*:\s*"([^"]*)"''', caseSensitive: false);
  static final RegExp _originField = RegExp(r'''Origin"?\s*:\s*"([^"]*)"''', caseSensitive: false);
  static final RegExp _hexRun = RegExp(r'[0-9a-f]{12,}', caseSensitive: false);
  static final RegExp _resolution = RegExp(r'\d+\s*[x×]\s*(\d{3,4})');
  static final RegExp _digits = RegExp(r'(\d{3,4})');

  // ----------------------------------------------------- SvelteKit payloads

  /// Every object in the page that has a list under [key], e.g. the
  /// `{episodeNumber: 2, tracks: [...]}` entry for `tracks`.
  ///
  /// SvelteKit inlines its data as JavaScript, not JSON. Streamed payloads
  /// hoist shared objects into a wrapper
  /// (`(function(a,b){a[0]={...};return {...}}(Array(1),{}))`), which is
  /// evaluated when [key] sits inside one; otherwise the literal right after
  /// `key:` is read in place.
  static Iterable<Map<String, Object?>> _payloadsOwning(String html, String key) sync* {
    final marker = '$key:';
    var from = 0;
    while (true) {
      final at = html.indexOf(marker, from);
      if (at < 0) return;
      from = at + marker.length;
      if (at > 0 && _JsReader.isIdentifierPart(html.codeUnitAt(at - 1))) continue;

      final script = html.lastIndexOf('<script', at);
      final wrapper = html.lastIndexOf('(function(', at);
      if (wrapper > script) {
        Map<String, Object?>? owner;
        try {
          owner = _findOwner(_JsReader.evaluateHoisted(html, wrapper), key);
        } on FormatException {
          owner = null;
        }
        if (owner != null) {
          yield owner;
          continue;
        }
      }

      Object? value;
      try {
        value = _JsReader(html, from).value();
      } on FormatException {
        continue;
      }
      if (value is! List) continue;
      final owner = <String, Object?>{key: value};
      // Keep the episode number that precedes `tracks:` in the same object.
      final before = html.substring(math.max(0, at - 160), at);
      final episode = _episodeMarker.allMatches(before);
      if (episode.isNotEmpty) owner['episodeNumber'] = num.tryParse(episode.last.group(1)!);
      yield owner;
    }
  }

  static Map<String, Object?>? _findOwner(Object? root, String key) {
    final queue = <Object?>[root];
    final seen = Set<Object>.identity();
    for (var i = 0; i < queue.length && i < 50000; i++) {
      final node = queue[i];
      if (node is Map<String, Object?>) {
        if (!seen.add(node)) continue;
        if (node[key] is List) return node;
        queue.addAll(node.values);
      } else if (node is List) {
        if (!seen.add(node)) continue;
        queue.addAll(node);
      }
    }
    return null;
  }
}

/// A bare identifier inside a payload: a reference to a hoisted variable.
class _JsRef {
  const _JsRef(this.name);

  final String name;
}

/// Reads the JavaScript literals that devalue (SvelteKit's serializer)
/// writes: unquoted keys, both quote styles, `void 0`, `Array(n)`,
/// `new Date(...)` and references to hoisted variables.
class _JsReader {
  _JsReader(this.src, this.pos);

  final String src;
  int pos;

  static const int _maxDepth = 128;
  static final RegExp _number = RegExp(r'-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?n?');

  static bool isIdentifierPart(int c) => isIdentifierStart(c) || (c >= 0x30 && c <= 0x39);

  static bool isIdentifierStart(int c) =>
      (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c == 0x5F || c == 0x24;

  /// Evaluates `(function(a,b){a[0]={...};b.k="v";return VALUE}(Array(1),{}))`
  /// starting at the `(` of `(function(`, and returns VALUE with every
  /// hoisted reference replaced by its object.
  static Object? evaluateHoisted(String src, int start) {
    final r = _JsReader(src, start)
      ..expect('(')
      ..expectWord('function')
      ..expect('(');
    final params = <String>[];
    while (!r.consume(')')) {
      params.add(r.identifier() ?? (throw FormatException('bad parameter', src, r.pos)));
      r.consume(',');
    }
    r.expect('{');

    final assignments = <(String, Object?, Object?)>[];
    while (!r.consumeWord('return')) {
      final target = r.identifier() ?? (throw FormatException('bad statement', src, r.pos));
      final Object? key;
      if (r.consume('[')) {
        key = r.value();
        r.expect(']');
      } else {
        r.expect('.');
        key = r.identifier();
      }
      r.expect('=');
      assignments.add((target, key, r.value()));
      r.consume(';');
    }
    final result = r.value();
    r.consume(';');
    r.expect('}');
    r.consume(')'); // the `(function(){...})(args)` spelling
    final args = r.peek('(') ? r.arguments(0) : const <Object?>[];

    final env = <String, Object?>{
      for (var i = 0; i < params.length; i++) params[i]: i < args.length ? args[i] : null,
    };
    for (final (name, key, value) in assignments) {
      final target = env[name] ?? (env[name] = key is num ? <Object?>[] : <String, Object?>{});
      if (target is List && key is num) {
        final i = key.toInt();
        if (i < 0 || i > 100000) continue;
        while (target.length <= i) {
          target.add(null);
        }
        target[i] = value;
      } else if (target is Map && key != null) {
        target['$key'] = value;
      }
    }

    final seen = Set<Object>.identity();
    _link(result, env, seen);
    for (final value in env.values) {
      _link(value, env, seen);
    }
    return result is _JsRef ? env[result.name] : result;
  }

  /// Replace [_JsRef]s with the hoisted objects they name, in place.
  static void _link(Object? node, Map<String, Object?> env, Set<Object> seen) {
    if (node is List) {
      if (!seen.add(node)) return;
      for (var i = 0; i < node.length; i++) {
        final v = node[i];
        if (v is _JsRef) node[i] = env[v.name];
        _link(node[i], env, seen);
      }
    } else if (node is Map) {
      if (!seen.add(node)) return;
      for (final k in node.keys.toList()) {
        final v = node[k];
        if (v is _JsRef) node[k] = env[v.name];
        _link(node[k], env, seen);
      }
    }
  }

  void skipWhitespace() {
    while (pos < src.length) {
      final c = src.codeUnitAt(pos);
      if (c != 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) return;
      pos++;
    }
  }

  bool peek(String token) {
    skipWhitespace();
    return src.startsWith(token, pos);
  }

  bool consume(String token) {
    if (!peek(token)) return false;
    pos += token.length;
    return true;
  }

  void expect(String token) {
    if (!consume(token)) throw FormatException('expected "$token"', src, pos);
  }

  /// Like [consume], but only matches a whole word (`return`, not `returned`).
  bool consumeWord(String word) {
    if (!peek(word)) return false;
    final end = pos + word.length;
    if (end < src.length && isIdentifierPart(src.codeUnitAt(end))) return false;
    pos = end;
    return true;
  }

  void expectWord(String word) {
    if (!consumeWord(word)) throw FormatException('expected "$word"', src, pos);
  }

  String? identifier() {
    skipWhitespace();
    final start = pos;
    if (pos < src.length && isIdentifierStart(src.codeUnitAt(pos))) {
      pos++;
      while (pos < src.length && isIdentifierPart(src.codeUnitAt(pos))) {
        pos++;
      }
    }
    return pos == start ? null : src.substring(start, pos);
  }

  Object? value([int depth = 0]) {
    if (depth > _maxDepth) throw FormatException('nested too deeply', src, pos);
    skipWhitespace();
    if (pos >= src.length) throw FormatException('unexpected end', src, pos);
    final c = src.codeUnitAt(pos);
    if (c == 0x7B) return _object(depth); // {
    if (c == 0x5B) return _array(depth); // [
    if (c == 0x22 || c == 0x27) return _string(c); // " '
    if (c == 0x2D || c == 0x2E || (c >= 0x30 && c <= 0x39)) return _numberValue(); // - . 0-9

    final word = identifier() ?? (throw FormatException('unexpected character', src, pos));
    switch (word) {
      case 'true':
        return true;
      case 'false':
        return false;
      case 'null' || 'undefined' || 'NaN' || 'Infinity':
        return null;
      case 'void':
        value(depth + 1);
        return null;
      case 'new':
        final type = identifier();
        final ctorArgs = peek('(') ? arguments(depth) : const <Object?>[];
        final first = ctorArgs.isEmpty ? null : ctorArgs.first;
        if (type == 'Map' && first is List) {
          return <String, Object?>{
            for (final entry in first.whereType<List<Object?>>())
              if (entry.length == 2) '${entry[0]}': entry[1],
          };
        }
        return first; // Date, Set, URL, RegExp, typed arrays: keep the payload
      case 'Array' when peek('('):
        final items = arguments(depth);
        final length = items.length == 1 ? items.first : null;
        if (length is num) return List<Object?>.filled(length.toInt().clamp(0, 100000).toInt(), null, growable: true);
        return items;
      case 'Object' when peek('.create'):
        pos += '.create'.length;
        arguments(depth);
        return <String, Object?>{};
    }
    if (peek('(')) {
      final callArgs = arguments(depth); // BigInt("1"), Symbol("x"), ...
      return callArgs.isEmpty ? null : callArgs.first;
    }
    return _JsRef(word);
  }

  List<Object?> arguments(int depth) {
    expect('(');
    final out = <Object?>[];
    while (!consume(')')) {
      out.add(value(depth + 1));
      if (!consume(',')) {
        expect(')');
        break;
      }
    }
    return out;
  }

  Map<String, Object?> _object(int depth) {
    expect('{');
    final out = <String, Object?>{};
    while (!consume('}')) {
      skipWhitespace();
      if (pos >= src.length) throw FormatException('unterminated object', src, pos);
      final c = src.codeUnitAt(pos);
      final String key;
      if (c == 0x22 || c == 0x27) {
        key = _string(c);
      } else if (c == 0x2D || (c >= 0x30 && c <= 0x39)) {
        key = '${_numberValue()}';
      } else {
        key = identifier() ?? (throw FormatException('expected a key', src, pos));
      }
      expect(':');
      out[key] = value(depth + 1);
      if (!consume(',')) {
        expect('}');
        break;
      }
    }
    return out;
  }

  List<Object?> _array(int depth) {
    expect('[');
    final out = <Object?>[];
    while (!consume(']')) {
      if (consume(',')) {
        out.add(null); // hole: [,1]
        continue;
      }
      out.add(value(depth + 1));
      if (!consume(',')) {
        expect(']');
        break;
      }
    }
    return out;
  }

  String _string(int quote) {
    pos++; // opening quote
    final out = StringBuffer();
    var run = pos;
    while (pos < src.length) {
      final c = src.codeUnitAt(pos);
      if (c == quote) {
        out.write(src.substring(run, pos));
        pos++;
        return out.toString();
      }
      if (c != 0x5C) {
        pos++;
        continue;
      }
      out.write(src.substring(run, pos));
      pos++; // backslash
      if (pos >= src.length) break;
      final e = src.codeUnitAt(pos++);
      switch (e) {
        case 0x6E: // n
          out.write('\n');
        case 0x74: // t
          out.write('\t');
        case 0x72: // r
          out.write('\r');
        case 0x62: // b
          out.write('\b');
        case 0x66: // f
          out.write('\f');
        case 0x76: // v
          out.write('\v');
        case 0x30: // 0
          out.writeCharCode(0);
        case 0x78: // xHH
          out.writeCharCode(_hex(2));
        case 0x75: // uHHHH or u{H...}
          if (pos < src.length && src.codeUnitAt(pos) == 0x7B) {
            final close = src.indexOf('}', pos);
            final code = close < 0 ? null : int.tryParse(src.substring(pos + 1, close), radix: 16);
            if (code == null) throw FormatException('bad escape', src, pos);
            out.writeCharCode(code);
            pos = close + 1;
          } else {
            out.writeCharCode(_hex(4));
          }
        case 0x0A || 0x0D: // line continuation
          break;
        default: // \" \' \\ \/ and anything else
          out.writeCharCode(e);
      }
      run = pos;
    }
    throw FormatException('unterminated string', src, pos);
  }

  int _hex(int digits) {
    final end = pos + digits;
    final code = end <= src.length ? int.tryParse(src.substring(pos, end), radix: 16) : null;
    if (code == null) throw FormatException('bad escape', src, pos);
    pos = end;
    return code;
  }

  num? _numberValue() {
    if (src.startsWith('-Infinity', pos)) {
      pos += '-Infinity'.length;
      return null;
    }
    final m = _number.matchAsPrefix(src, pos);
    if (m == null) throw FormatException('expected a number', src, pos);
    pos = m.end;
    final text = m.group(0)!;
    return num.tryParse(text.endsWith('n') ? text.substring(0, text.length - 1) : text);
  }
}
