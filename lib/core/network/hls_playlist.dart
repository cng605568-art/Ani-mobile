/// Minimal HLS (m3u8) parsing: just enough to pick qualities, follow audio
/// renditions and rewrite playlists for offline playback.
library;

class HlsVariant {
  const HlsVariant({
    required this.uri,
    required this.bandwidth,
    this.width,
    this.height,
    this.audioGroup,
    this.codecs,
  });

  final Uri uri;
  final int bandwidth;
  final int? width;
  final int? height;
  final String? audioGroup;
  final String? codecs;
}

class HlsRendition {
  const HlsRendition({
    required this.type,
    required this.groupId,
    required this.rawLine,
    this.uri,
    this.isDefault = false,
    this.language,
    this.name,
  });

  /// AUDIO, SUBTITLES, CLOSED-CAPTIONS or VIDEO.
  final String type;
  final String groupId;
  final Uri? uri;
  final bool isDefault;
  final String? language;
  final String? name;

  /// The original `#EXT-X-MEDIA:` line, used when rewriting a master.
  final String rawLine;
}

class HlsMasterPlaylist {
  const HlsMasterPlaylist({required this.variants, required this.renditions});

  final List<HlsVariant> variants;
  final List<HlsRendition> renditions;

  /// The default (or first) audio rendition of [group] that has its own URI.
  HlsRendition? audioFor(String? group) {
    if (group == null) return null;
    final matches = renditions
        .where((r) => r.type == 'AUDIO' && r.groupId == group && r.uri != null)
        .toList();
    if (matches.isEmpty) return null;
    return matches.firstWhere((r) => r.isDefault, orElse: () => matches.first);
  }
}

abstract final class HlsPlaylist {
  static bool looksLikeHls(String body) => body.trimLeft().startsWith('#EXTM3U');

  static bool isMaster(String body) => body.contains('#EXT-X-STREAM-INF');

  static final RegExp _attr = RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^,]*)');

  /// Parse an attribute list such as `BANDWIDTH=1280000,RESOLUTION=1280x720`.
  static Map<String, String> parseAttributes(String list) {
    final out = <String, String>{};
    for (final m in _attr.allMatches(list)) {
      var value = m.group(2) ?? '';
      if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
        value = value.substring(1, value.length - 1);
      }
      out[m.group(1)!] = value;
    }
    return out;
  }

  static String _afterColon(String line) {
    final i = line.indexOf(':');
    return i < 0 ? '' : line.substring(i + 1);
  }

  static HlsMasterPlaylist parseMaster(String body, Uri base) {
    final lines = body.split(RegExp(r'\r?\n')).map((l) => l.trim()).toList();
    final variants = <HlsVariant>[];
    final renditions = <HlsRendition>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.startsWith('#EXT-X-MEDIA:')) {
        final a = parseAttributes(_afterColon(line));
        final uri = a['URI'];
        renditions.add(
          HlsRendition(
            type: a['TYPE'] ?? '',
            groupId: a['GROUP-ID'] ?? '',
            uri: uri == null ? null : base.resolve(uri),
            isDefault: a['DEFAULT'] == 'YES',
            language: a['LANGUAGE'],
            name: a['NAME'],
            rawLine: line,
          ),
        );
      } else if (line.startsWith('#EXT-X-STREAM-INF:')) {
        final a = parseAttributes(_afterColon(line));
        String? uriLine;
        for (var j = i + 1; j < lines.length; j++) {
          final next = lines[j];
          if (next.isEmpty) continue;
          if (next.startsWith('#')) {
            if (next.startsWith('#EXT-X-STREAM-INF')) break;
            continue;
          }
          uriLine = next;
          i = j;
          break;
        }
        if (uriLine == null) continue;

        int? width;
        int? height;
        final res = a['RESOLUTION'];
        if (res != null && res.contains('x')) {
          final parts = res.toLowerCase().split('x');
          width = int.tryParse(parts[0]);
          height = int.tryParse(parts[1]);
        }
        variants.add(
          HlsVariant(
            uri: base.resolve(uriLine),
            bandwidth: int.tryParse(a['BANDWIDTH'] ?? '') ??
                int.tryParse(a['AVERAGE-BANDWIDTH'] ?? '') ??
                0,
            width: width,
            height: height,
            audioGroup: a['AUDIO'],
            codecs: a['CODECS'],
          ),
        );
      }
    }
    return HlsMasterPlaylist(variants: variants, renditions: renditions);
  }

  /// Pick the variant closest to [preferredHeight] without exceeding it,
  /// falling back to the smallest one above it.
  static HlsVariant pickVariant(List<HlsVariant> variants, int preferredHeight) {
    final sorted = [...variants]
      ..sort((a, b) {
        final h = (a.height ?? 0).compareTo(b.height ?? 0);
        return h != 0 ? h : a.bandwidth.compareTo(b.bandwidth);
      });
    HlsVariant? best;
    for (final v in sorted) {
      final h = v.height ?? 0;
      if (h <= preferredHeight) best = v;
    }
    return best ?? sorted.first;
  }
}
