enum Translation {
  sub,
  dub;

  String get label => name.toUpperCase();

  static Translation parse(String? value) =>
      value == 'dub' ? Translation.dub : Translation.sub;
}

enum StreamKind {
  hls,
  mp4,
  unknown;

  static StreamKind guess(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
    if (path.endsWith('.m3u8') || path.contains('.m3u8')) return StreamKind.hls;
    if (path.endsWith('.mp4') || path.endsWith('.mkv') || path.endsWith('.webm')) {
      return StreamKind.mp4;
    }
    return StreamKind.unknown;
  }

  static StreamKind parse(String? value) => switch (value?.toLowerCase()) {
        'hls' || 'm3u8' => StreamKind.hls,
        'mp4' || 'file' || 'progressive' => StreamKind.mp4,
        _ => StreamKind.unknown,
      };

  String get label => switch (this) {
        StreamKind.hls => 'HLS',
        StreamKind.mp4 => 'MP4',
        StreamKind.unknown => 'STREAM',
      };
}

class ExternalSubtitle {
  const ExternalSubtitle({required this.url, this.language, this.label});

  final String url;
  final String? language;
  final String? label;
}

/// One playable URL returned by a provider.
class StreamSource {
  const StreamSource({
    required this.url,
    required this.providerId,
    required this.providerName,
    this.kind = StreamKind.unknown,
    this.height,
    this.bandwidthCap,
    this.headers = const {},
    this.translation = Translation.sub,
    this.subtitles = const [],
    this.label,
    this.isLocal = false,
  });

  final String url;
  final String providerId;
  final String providerName;
  final StreamKind kind;

  /// Vertical resolution if known (1080, 720, ...).
  final int? height;

  /// For HLS masters: tells libmpv to pick the best variant at or below this
  /// bitrate (`hls-bitrate`), which keeps separate audio renditions working.
  final int? bandwidthCap;

  /// Sent with every request, e.g. `Referer` and `User-Agent`.
  final Map<String, String> headers;
  final Translation translation;
  final List<ExternalSubtitle> subtitles;

  /// Free-form label from the provider, used when [height] is unknown.
  final String? label;

  /// A file inside the offline cache.
  final bool isLocal;

  String get qualityLabel {
    if (height != null) return '${height}P';
    final l = label?.trim();
    if (l != null && l.isNotEmpty) return l.toUpperCase();
    return 'AUTO';
  }

  StreamSource copyWith({
    String? url,
    StreamKind? kind,
    int? height,
    int? bandwidthCap,
    Map<String, String>? headers,
    String? label,
  }) {
    return StreamSource(
      url: url ?? this.url,
      providerId: providerId,
      providerName: providerName,
      kind: kind ?? this.kind,
      height: height ?? this.height,
      bandwidthCap: bandwidthCap ?? this.bandwidthCap,
      headers: headers ?? this.headers,
      translation: translation,
      subtitles: subtitles,
      label: label ?? this.label,
      isLocal: isLocal,
    );
  }
}

/// A [StreamSource] that passed a live reachability check.
class ValidatedStream {
  const ValidatedStream({
    required this.source,
    required this.latency,
    required this.providerPriority,
  });

  final StreamSource source;
  final Duration latency;
  final int providerPriority;

  String get id => '${source.providerId}|${source.url}|${source.bandwidthCap ?? 0}';

  String get providerId => source.providerId;

  /// `1080P · HLS · DEMO·MUX · 182MS`
  String get summary =>
      '${source.qualityLabel} · ${source.kind.label} · ${source.providerName} · ${latency.inMilliseconds}MS';
}
