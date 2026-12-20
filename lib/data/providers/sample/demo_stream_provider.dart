import 'package:dio/dio.dart';

import '../../models/stream_source.dart';
import '../stream_provider.dart';

/// Sample provider: serves openly licensed test streams (Blender open
/// movies and vendor test assets) for any episode, so the full pipeline
/// (validation, quality ranking, silent failover, offline caching and the
/// player) can be exercised end to end.
///
/// Config params:
/// ```json
/// {
///   "rotate": true,
///   "headers": {"Referer": "..."},
///   "streams": [
///     {"url": "https://.../master.m3u8", "kind": "hls", "height": 1080, "label": "..."}
///   ]
/// }
/// ```
/// With `rotate`, episode N gets stream `(N - 1) % streams.length`;
/// otherwise every stream is returned as a candidate.
class DemoStreamProvider extends StreamProvider {
  DemoStreamProvider(super.spec);

  @override
  Future<List<StreamSource>> resolve(EpisodeRequest request, {CancelToken? cancelToken}) async {
    final raw = spec.params['streams'];
    if (raw is! List || raw.isEmpty) return const [];
    final streams = raw.whereType<Map>().toList();
    if (streams.isEmpty) return const [];

    final rotate = spec.params['rotate'] != false;
    final picked = rotate ? [streams[(request.episode - 1) % streams.length]] : streams;
    final shared = headersFrom(spec.params['headers']);

    return [
      for (final s in picked)
        if (s['url'] is String)
          StreamSource(
            url: s['url'] as String,
            providerId: id,
            providerName: name,
            kind: StreamKind.parse(s['kind'] as String?),
            height: (s['height'] as num?)?.toInt(),
            headers: {...shared, ...headersFrom(s['headers'])},
            translation: request.translation,
            label: s['label'] as String?,
          ),
    ];
  }
}
