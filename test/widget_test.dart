// Pure-Dart tests for the parsing and ranking logic that playback depends on.
// (Named widget_test.dart so `flutter create` never drops its template test
// here when CI scaffolds the platform folders.)

import 'dart:io';

import 'package:ani_mobile/core/network/hls_playlist.dart';
import 'package:ani_mobile/core/utils/format.dart';
import 'package:ani_mobile/data/models/anime_model.dart';
import 'package:ani_mobile/data/models/stream_source.dart';
import 'package:ani_mobile/data/models/watch_progress.dart';
import 'package:ani_mobile/data/providers/provider_config.dart';
import 'package:flutter_test/flutter_test.dart';

const _master = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",DEFAULT=YES,URI="audio/en.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,AUDIO="aud"
360/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2400000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",AUDIO="aud"
720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,AUDIO="aud"
https://cdn.example.com/1080/index.m3u8
''';

void main() {
  group('HlsPlaylist', () {
    final base = Uri.parse('https://example.com/show/ep1/master.m3u8');

    test('parses variants, resolutions and absolute URIs', () {
      expect(HlsPlaylist.looksLikeHls(_master), isTrue);
      expect(HlsPlaylist.isMaster(_master), isTrue);
      final master = HlsPlaylist.parseMaster(_master, base);
      expect(master.variants.map((v) => v.height), [360, 720, 1080]);
      expect(master.variants[1].uri.toString(), 'https://example.com/show/ep1/720/index.m3u8');
      expect(master.variants[2].uri.toString(), 'https://cdn.example.com/1080/index.m3u8');
      expect(master.variants[1].codecs, 'avc1.4d401f,mp4a.40.2');
    });

    test('finds the default audio rendition for a group', () {
      final master = HlsPlaylist.parseMaster(_master, base);
      final audio = master.audioFor('aud');
      expect(audio, isNotNull);
      expect(audio!.uri.toString(), 'https://example.com/show/ep1/audio/en.m3u8');
    });

    test('picks the closest variant at or below the preference', () {
      final variants = HlsPlaylist.parseMaster(_master, base).variants;
      expect(HlsPlaylist.pickVariant(variants, 720).height, 720);
      expect(HlsPlaylist.pickVariant(variants, 900).height, 720);
      expect(HlsPlaylist.pickVariant(variants, 240).height, 360);
    });
  });

  group('format', () {
    test('clock is zero padded', () {
      expect(formatClock(const Duration(minutes: 14, seconds: 2)), '14:02');
      expect(formatClock(const Duration(hours: 1, minutes: 2, seconds: 9)), '1:02:09');
    });

    test('bytes', () {
      expect(formatBytes(0), '0 MB');
      expect(formatBytes(5 * 1024 * 1024), '5 MB');
      expect(formatBytes(3 * 1024 * 1024 * 1024 ~/ 2), '1.5 GB');
    });
  });

  group('StreamKind', () {
    test('guesses from the URL', () {
      expect(StreamKind.guess('https://a.b/x/master.m3u8?token=1'), StreamKind.hls);
      expect(StreamKind.guess('https://a.b/video.mp4'), StreamKind.mp4);
      expect(StreamKind.guess('https://a.b/play'), StreamKind.unknown);
    });
  });

  group('ProviderConfig', () {
    test('bundled config parses and contains enabled providers', () {
      final raw = File('assets/config/providers.json').readAsStringSync();
      final config = ProviderConfig.parse(raw, ConfigOrigin.bundled);
      expect(config.providers, isNotEmpty);
      expect(config.providers.where((p) => p.enabled), isNotEmpty);
      expect(config.stallTimeoutSeconds, inInclusiveRange(2, 30));
    });

    test('malformed entries are skipped, not fatal', () {
      final config = ProviderConfig.parse(
        '{"version": 2, "providers": [{"id": "ok", "type": "demo"}, {"name": "no id"}]}',
        ConfigOrigin.remote,
      );
      expect(config.providers.map((p) => p.id), ['ok']);
      expect(config.providers.single.name, 'OK');
    });
  });

  group('AnimeModel', () {
    test('available episodes follow the airing schedule', () {
      final airing = AnimeModel.fromAniList({
        'id': 1,
        'title': {'romaji': 'Airing Show'},
        'episodes': 24,
        'status': 'RELEASING',
        'nextAiringEpisode': {'episode': 8, 'airingAt': 0},
      });
      expect(airing.availableEpisodes, 7);

      final finished = AnimeModel.fromAniList({
        'id': 2,
        'title': {'romaji': 'Done', 'english': 'Done (EN)'},
        'episodes': 12,
        'status': 'FINISHED',
      });
      expect(finished.availableEpisodes, 12);
      expect(finished.displayTitle, 'Done (EN)');
    });

    test('streaming episode titles are parsed', () {
      final e = StreamingEpisode.fromAniList({'title': 'Episode 3 - The Third One', 'thumbnail': null});
      expect(e.number, 3);
      expect(e.title, 'The Third One');
    });
  });

  group('HistoryEntry', () {
    HistoryEntry entry(int last, int pos, int dur, {int? total}) => HistoryEntry(
          anime: AnimeSnapshot(id: 1, title: 'X', totalEpisodes: total),
          lastEpisode: last,
          updatedAt: DateTime(2026),
          episodes: {
            last: WatchProgress(episode: last, positionMs: pos, durationMs: dur, updatedAt: DateTime(2026)),
          },
        );

    test('resumes an unfinished episode', () {
      expect(entry(4, 300000, 1400000).nextUp(), 4);
    });

    test('moves on after 90%', () {
      expect(entry(4, 1300000, 1400000, total: 12).nextUp(), 5);
    });

    test('stays on the final episode', () {
      final e = entry(12, 1400000, 1400000, total: 12);
      expect(e.nextUp(), 12);
      expect(e.isCompleted, isTrue);
    });
  });
}
