import 'package:dio/dio.dart';

import '../../core/network/hls_playlist.dart';
import '../../core/network/reachability.dart';
import '../models/stream_source.dart';

/// Proves a source is alive before the player ever sees it, and expands HLS
/// master playlists into one candidate per available resolution.
class StreamValidator {
  StreamValidator(this._tester);

  final ReachabilityTester _tester;

  Future<List<ValidatedStream>> validate(
    StreamSource source, {
    required int priority,
    CancelToken? cancelToken,
  }) async {
    if (source.isLocal) {
      return [ValidatedStream(source: source, latency: Duration.zero, providerPriority: priority)];
    }

    var kind = source.kind;
    if (kind == StreamKind.unknown) kind = StreamKind.guess(source.url);

    if (kind == StreamKind.hls) {
      final probe = await _tester.probeManifest(source.url, headers: source.headers, cancelToken: cancelToken);
      if (!probe.ok) return const [];
      return _expandHls(source.copyWith(kind: StreamKind.hls), probe, priority);
    }

    if (kind == StreamKind.mp4) {
      final probe = await _tester.probeMedia(source.url, headers: source.headers, cancelToken: cancelToken);
      if (!probe.ok) return const [];
      return [
        ValidatedStream(
          source: source.copyWith(kind: StreamKind.mp4),
          latency: probe.latency,
          providerPriority: priority,
        ),
      ];
    }

    // Unknown extension: try it as a playlist first, then as a plain file.
    final manifest = await _tester.probeManifest(source.url, headers: source.headers, cancelToken: cancelToken);
    if (manifest.ok) return _expandHls(source.copyWith(kind: StreamKind.hls), manifest, priority);
    final media = await _tester.probeMedia(source.url, headers: source.headers, cancelToken: cancelToken);
    if (!media.ok) return const [];
    return [
      ValidatedStream(
        source: source.copyWith(kind: StreamKind.mp4),
        latency: media.latency,
        providerPriority: priority,
      ),
    ];
  }

  List<ValidatedStream> _expandHls(StreamSource source, ProbeResult probe, int priority) {
    final body = probe.body ?? '';
    if (!HlsPlaylist.isMaster(body)) {
      return [ValidatedStream(source: source, latency: probe.latency, providerPriority: priority)];
    }
    final master = HlsPlaylist.parseMaster(body, probe.finalUri ?? Uri.parse(source.url));
    if (master.variants.isEmpty) {
      return [ValidatedStream(source: source, latency: probe.latency, providerPriority: priority)];
    }

    // One candidate per resolution. A variant whose audio is muxed in is
    // played from its own playlist: handed the master, libmpv (ffmpeg) first
    // downloads every variant's playlist and first segment, which is most of
    // the wait before the first frame. Variants with a separate audio
    // rendition keep the master, capped at their bitrate so libmpv selects
    // them together with the matching audio.
    final byHeight = <int, HlsVariant>{};
    for (final v in master.variants) {
      final h = v.height ?? 0;
      final current = byHeight[h];
      if (current == null || current.bandwidth < v.bandwidth) byHeight[h] = v;
    }
    return byHeight.entries.map((e) {
      final variant = e.value;
      final direct = master.audioFor(variant.audioGroup) == null;
      final base = direct ? source.copyWith(url: variant.uri.toString()) : source;
      return ValidatedStream(
        source: e.key == 0
            ? base.copyWith(bandwidthCap: variant.bandwidth)
            : base.copyWith(height: e.key, bandwidthCap: variant.bandwidth),
        latency: probe.latency,
        providerPriority: priority,
      );
    }).toList();
  }
}
