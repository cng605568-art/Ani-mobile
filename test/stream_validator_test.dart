import 'dart:typed_data';

import 'package:ani_mobile/core/network/reachability.dart';
import 'package:ani_mobile/data/models/stream_source.dart';
import 'package:ani_mobile/data/providers/stream_validator.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const _muxedMaster = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360
360/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2400000,RESOLUTION=1280x720
https://cdn2.example.com/720/index.m3u8?token=abc
''';

const _splitAudioMaster = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",DEFAULT=YES,URI="audio/en.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,AUDIO="aud"
360/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2400000,RESOLUTION=1280x720,AUDIO="aud"
720/index.m3u8
''';

class _PlaylistAdapter implements HttpClientAdapter {
  _PlaylistAdapter(this.body);

  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        body,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/vnd.apple.mpegurl'],
        },
      );

  @override
  void close({bool force = false}) {}
}

Future<List<ValidatedStream>> _validate(String master) {
  final dio = Dio()..httpClientAdapter = _PlaylistAdapter(master);
  return StreamValidator(ReachabilityTester(dio)).validate(
    const StreamSource(
      url: 'https://cdn.example.com/show/master.m3u8',
      providerId: 'p',
      providerName: 'P',
      kind: StreamKind.hls,
      headers: {'Referer': 'https://ref.example.com/'},
    ),
    priority: 10,
  );
}

void main() {
  group('StreamValidator', () {
    test('muxed-audio variants are played from their own playlist', () async {
      final streams = await _validate(_muxedMaster)
        ..sort((a, b) => (a.source.height ?? 0).compareTo(b.source.height ?? 0));

      expect(streams.map((s) => s.source.height), [360, 720]);
      expect(streams.map((s) => s.source.url), [
        'https://cdn.example.com/show/360/index.m3u8',
        'https://cdn2.example.com/720/index.m3u8?token=abc',
      ]);
      expect(streams.map((s) => s.source.bandwidthCap), [800000, 2400000]);
      expect(streams.first.source.headers['Referer'], 'https://ref.example.com/');
      expect(streams.first.providerPriority, 10);
    });

    test('variants with a separate audio rendition keep the master', () async {
      final streams = await _validate(_splitAudioMaster);

      expect(streams, hasLength(2));
      expect(streams.map((s) => s.source.url).toSet(), {'https://cdn.example.com/show/master.m3u8'});
      expect(streams.map((s) => s.source.bandwidthCap).toSet(), {800000, 2400000});
    });
  });
}
