// Offline tests for the Miruro provider: a fake Dio adapter serves pages that
// mirror the structure of miruro.cx's server-rendered SvelteKit payloads
// (captured 2026-12-20), with the stream hosts swapped for example.com ones.

import 'dart:io';
import 'dart:typed_data';

import 'package:ani_mobile/core/constants/http_defaults.dart';
import 'package:ani_mobile/core/network/app_exception.dart';
import 'package:ani_mobile/data/models/stream_source.dart';
import 'package:ani_mobile/data/providers/miruro/miruro_stream_provider.dart';
import 'package:ani_mobile/data/providers/provider_config.dart';
import 'package:ani_mobile/data/providers/provider_orchestrator.dart';
import 'package:ani_mobile/data/providers/stream_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// `/search?q=frieren`: plain (non-hoisted) kit.start data with JS escapes.
const _searchPage = r'''<!doctype html>
<html><head><title>frieren - Anime Search - Miruro</title></head><body>
<script>
  {
    __sveltekit_t3st = {
      base: new URL(".", location).pathname.slice(0, -1),
      env: {"PUBLIC_URL":"https://miruro.cx"}
    };
    const element = document.currentScript.parentElement;
    Promise.all([import("./app.js")]).then(([kit, app]) => {
      kit.start(app, element, {
        node_ids: [0, 4],
        data: [{type:"data",data:{providers:[{name:"sun",sub:false,ssub:false}],sourceStatusProvider:"sun",baseUrl:"https://miruro.cx"},uses:{}},{type:"data",data:{mode:"anime",items:[{id:"wHWR9m4VQ8GLW4GP9_ZTblQXn9f0phB8",external_ids:{mal:["52991"],imdb:["tt22248376"],anilist:["154587"],tmdb_tv:["209867"]},title:{romaji:"Sousou no Frieren",english:"Frieren: Beyond Journey’s End",native:"葬送のフリーレン"},format:"TV",status:"FINISHED",episode_count:28,episode_counts:{raw:28,sub:28,dub:28},average_score:91,description:"Elf mage Frieren and her {courageous} party defeated the \"Demon King\".\n\n(Source: Crunchyroll)",next_airing:null,show_cluster_id:null},{id:"_qKR1QS2YHUdVPZ9FKqrsoPSWjCR0dBd",external_ids:{mal:["59978"],anilist:["182255"]},title:{romaji:"Sousou no Frieren 2nd Season",english:"Frieren: Beyond Journey’s End Season 2",native:"葬送のフリーレン 第2期"},format:"TV",next_airing:void 0},{id:"NoAnilistId_onlyMal",external_ids:{mal:["40000"]},title:{romaji:"Mal Only"},format:"OVA"}],entityItems:[],nextCursor:"abc",hasMore:true,limit:15},uses:{search_params:["q"]}}],
        form: null,
        error: null
      });
    });
  }
</script>
</body></html>''';

/// `/watch/{id}/x?ep=N`: the streamed payload with devalue's hoisting
/// wrapper, shared subtitle arrays and iframe-only servers.
String _watchPage({int episode = 2}) => '''<!doctype html>
<html><head><title>Watch - Miruro</title></head><body>
<script>__sveltekit_t3st.resolve(4, () => (function(a,b){a.id="1";a.number=1;a.title="The Journey's End";b.id="2";b.number=2;return {episodes:[a,b]}}({},{})))</script>
<script>__sveltekit_t3st.resolve(5, () => (function(a,b,c,d){a[0]={kind:"intro",start:0,end:90.006583};c[0]={language:"ar",label:"Arabic",file:"https://subs.example.com/ara.vtt",format:"vtt",default:true};c[1]={language:"en",label:"English (United States, Forced)",file:"https://subs.example.com/eng-forced.jpeg",format:"vtt",default:false};c[2]={language:"en",label:"English (United States)",file:"https://subs.example.com/eng.jpeg",format:"vtt",default:true};d.vtt="https://thumbs.example.com/t.vtt";d.sprite=null;return [{episodeNumber:$episode,tracks:[{track:"ssub",providers:[{provider:"sun",skipTimes:a,servers:[{server:"icarus-3-1",headers:{Origin:"https://ultracloud.example.com",Referer:"https://ultracloud.example.com/"},embed:null,streams:[{url:"https://cdn-a.example.com/m/ssub-sun.m3u8",format:"hls",quality:null,resolution:null,codec:null,embed:null}]},{server:"cf01a14a6b814275aead07f5f050e72edf-cloudflare-3",headers:{Referer:"https://ultracloud.example.com/"},embed:null,streams:[{url:"https:\\/\\/cdn-b.example.com\\/m\\/ssub-cf.m3u8",format:"hls",quality:null,resolution:null,codec:null,embed:null}]}],subtitles:c,thumbnails:d,downloads:[]},{provider:"bun",skipTimes:a,servers:[{server:"Vidstream-1",headers:null,streams:[],embed:{url:"https://embed.example.com/e/1"}}],subtitles:c,thumbnails:d,downloads:b}]},{track:"dub",providers:[{provider:"sun",skipTimes:a,servers:[{server:"icarus-1-1",headers:{Referer:"https://ultracloud.example.com/"},embed:null,streams:[{url:"https://cdn-a.example.com/m/dub-sun.m3u8",format:"hls",quality:null,resolution:null,codec:null,embed:null}]}],subtitles:c,thumbnails:d,downloads:[]}]},{track:"sub",providers:[{provider:"hop",skipTimes:[],servers:[{server:"Vid",headers:{Referer:"https://krussdomi.example.com/"},streams:[{url:"https://cdn-c.example.com/v/hardsub.mp4",format:"mp4",quality:"720p",resolution:"1280x720",codec:null,embed:null}],embed:null}],subtitles:[],thumbnails:{vtt:"https://thumbs.example.com/t2.vtt",sprite:null},downloads:[]}]}],config:{sun:{capabilities:{sub:false,ssub:false},visible:true,hls:void 0,variantOrder:["ssub","sub","dub"],cors:false}},providerOrder:["sun","bun","hop"]}]}(Array(1),Array(0),Array(3),{})))</script>
</body></html>''';

/// A payload the structured reader can't follow (an expression where a
/// literal should be), so the raw `.m3u8` fallback has to kick in.
const _brokenWatchPage = '''<script>__sveltekit_t3st.resolve(5, () => (function(a){return [{episodeNumber:2,tracks:[{track:"sub",providers:[{provider:"sun",servers:[{server:"x",headers:{Referer:"https://ref.example.com/"},streams:[{url:"https://cdn-z.example.com/fallback/master.m3u8?t=1",format:"hls",expires:Date.now()+3600}]}]}]}],config:{}}]}({})))</script>''';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.respond);

  final (int, String) Function(Uri uri) respond;
  final List<RequestOptions> requests = [];

  int count(String path) => requests.where((r) => r.uri.path == path).length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = respond(options.uri);
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _spec = ProviderSpec(id: 'miruro', type: 'miruro', name: 'MIRURO', priority: 10);

EpisodeRequest _request({
  int anilistId = 154587,
  int? malId = 52991,
  int episode = 2,
  Translation translation = Translation.sub,
  List<String> titles = const ['Frieren: Beyond Journey’s End', 'Sousou no Frieren', '葬送のフリーレン'],
}) =>
    EpisodeRequest(
      anilistId: anilistId,
      malId: malId,
      episode: episode,
      titles: titles,
      translation: translation,
    );

(MiruroStreamProvider, _FakeAdapter) _provider({
  String Function(Uri uri)? watch,
  ProviderSpec spec = _spec,
}) {
  final adapter = _FakeAdapter((uri) {
    if (uri.path == '/search') return (200, _searchPage);
    if (uri.path.startsWith('/watch/')) {
      final ep = int.parse(uri.queryParameters['ep'] ?? '1');
      return (200, watch?.call(uri) ?? _watchPage(episode: ep));
    }
    return (404, 'not found');
  });
  final dio = Dio()..httpClientAdapter = adapter;
  return (MiruroStreamProvider(spec, dio, showPaths: {}), adapter);
}

void main() {
  group('MiruroStreamProvider', () {
    test('finds the show by AniList id, then reads soft-sub and hard-sub servers', () async {
      final (provider, http) = _provider();
      final sources = await provider.resolve(_request());

      expect(http.count('/search'), 1);
      expect(http.requests.first.uri.queryParameters['q'], 'Frieren: Beyond Journey’s End');
      final watch = http.requests.last.uri;
      expect(watch.path, '/watch/wHWR9m4VQ8GLW4GP9_ZTblQXn9f0phB8/x');
      expect(watch.queryParameters['ep'], '2');

      // ssub servers first, then the hard-sub track; no dub, no iframe embeds.
      expect(sources.map((s) => s.url), [
        'https://cdn-a.example.com/m/ssub-sun.m3u8',
        'https://cdn-b.example.com/m/ssub-cf.m3u8',
        'https://cdn-c.example.com/v/hardsub.mp4',
      ]);

      final sun = sources[0];
      expect(sun.providerId, 'miruro:sun:icarus-3-1');
      expect(sun.providerName, 'MIRURO·SUN·ICARUS-3-1');
      expect(sun.kind, StreamKind.hls);
      expect(sun.translation, Translation.sub);
      expect(sun.headers, {'Origin': 'https://ultracloud.example.com', 'Referer': 'https://ultracloud.example.com/'});
      // Hoisted subtitle array resolved; English, default, not forced first.
      expect(sun.subtitles.map((s) => s.url), [
        'https://subs.example.com/eng.jpeg',
        'https://subs.example.com/eng-forced.jpeg',
        'https://subs.example.com/ara.vtt',
      ]);
      expect(sun.subtitles.first.language, 'en');

      final cloudflare = sources[1];
      expect(cloudflare.providerName, 'MIRURO·SUN·CLOUDFLARE-3');
      expect(cloudflare.headers['Origin'], 'https://ultracloud.example.com', reason: 'derived from Referer');

      final hardsub = sources[2];
      expect(hardsub.kind, StreamKind.mp4);
      expect(hardsub.height, 720);
      expect(hardsub.qualityLabel, '720P');
      expect(hardsub.subtitles, isEmpty);
      expect(hardsub.headers['Referer'], 'https://krussdomi.example.com/');
    });

    test('dub returns only the dub track, without auto-loaded subtitles', () async {
      final (provider, _) = _provider();
      final sources = await provider.resolve(_request(translation: Translation.dub));

      expect(sources.map((s) => s.url), ['https://cdn-a.example.com/m/dub-sun.m3u8']);
      expect(sources.single.translation, Translation.dub);
      expect(sources.single.subtitles, isEmpty);
      expect(sources.single.headers['Origin'], 'https://ultracloud.example.com');
    });

    test('caches the show path so later episodes skip the search', () async {
      final (provider, http) = _provider();
      await provider.resolve(_request(episode: 2));
      final next = await provider.resolve(_request(episode: 3));

      expect(http.count('/search'), 1);
      expect(http.requests.last.uri.queryParameters['ep'], '3');
      expect(next, isNotEmpty);
    });

    test('the show path survives a provider rebuild (config refresh)', () async {
      final http = _FakeAdapter((uri) => uri.path == '/search' ? (200, _searchPage) : (200, _watchPage()));
      final dio = Dio()..httpClientAdapter = http;
      const spec = ProviderSpec(id: 'miruro', type: 'miruro', name: 'MIRURO', params: {'baseUrl': 'https://rebuild.example.com'});
      await MiruroStreamProvider(spec, dio).resolve(_request());
      await MiruroStreamProvider(spec, dio).resolve(_request());
      expect(http.count('/search'), 1);
    });

    test('matches the exact season by AniList id', () async {
      final (provider, http) = _provider();
      await provider.resolve(_request(anilistId: 182255, malId: 59978));
      expect(http.requests.last.uri.path, '/watch/_qKR1QS2YHUdVPZ9FKqrsoPSWjCR0dBd/x');
    });

    test('falls back to the MAL id only for results without an AniList id', () async {
      final (provider, http) = _provider();
      await provider.resolve(_request(anilistId: 1, malId: 40000));
      expect(http.requests.last.uri.path, '/watch/NoAnilistId_onlyMal/x');
    });

    test('tries the fallback titles, then gives up without guessing', () async {
      final (provider, http) = _provider();
      final sources = await provider.resolve(_request(anilistId: 999999, malId: null));

      expect(sources, isEmpty);
      expect(http.requests.map((r) => r.uri.queryParameters['q']), [
        'Frieren: Beyond Journey’s End',
        'Sousou no Frieren',
        '葬送のフリーレン',
      ]);
      expect(http.requests.where((r) => r.uri.path.startsWith('/watch/')), isEmpty);
    });

    test('an unreleased episode is not answered with the latest one', () async {
      // Miruro serves the last available episode for out-of-range numbers.
      final (provider, _) = _provider(watch: (_) => _watchPage(episode: 28));
      expect(await provider.resolve(_request(episode: 30)), isEmpty);
    });

    test('falls back to raw .m3u8 URLs when the payload cannot be read', () async {
      final (provider, _) = _provider(watch: (_) => _brokenWatchPage);
      final sources = await provider.resolve(_request());

      expect(sources.map((s) => s.url), ['https://cdn-z.example.com/fallback/master.m3u8?t=1']);
      expect(sources.single.kind, StreamKind.hls);
      expect(sources.single.providerId, 'miruro');
      expect(sources.single.headers, {'Referer': 'https://ref.example.com/', 'Origin': 'https://ref.example.com'});
    });

    test('baseUrl and extra headers come from the config', () async {
      final (provider, http) = _provider(
        spec: const ProviderSpec(
          id: 'miruro',
          type: 'miruro',
          name: 'MIRURO',
          params: {
            'baseUrl': 'https://mirror.example.com/',
            'headers': {'X-Test': '1'},
          },
        ),
      );
      await provider.resolve(_request());

      final search = http.requests.first;
      expect(search.uri.host, 'mirror.example.com');
      expect(search.headers['X-Test'], '1');
      expect(search.headers['Referer'], 'https://mirror.example.com/');
      expect(search.headers['Origin'], 'https://mirror.example.com');
      expect(search.headers['User-Agent'], HttpDefaults.userAgent);
    });

    test('a Cloudflare challenge is reported, not treated as "no results"', () async {
      final adapter = _FakeAdapter((_) => (403, '<html><head><title>Just a moment...</title></head></html>'));
      final provider = MiruroStreamProvider(_spec, Dio()..httpClientAdapter = adapter, showPaths: {});

      await expectLater(
        provider.resolve(_request()),
        throwsA(isA<AppException>().having((e) => e.message, 'message', 'BLOCKED BY CLOUDFLARE')),
      );
    });

    test('is the enabled primary provider in the bundled config', () {
      final raw = File('assets/config/providers.json').readAsStringSync();
      final config = ProviderConfig.parse(raw, ConfigOrigin.bundled);
      final enabled = config.providers.where((p) => p.enabled).toList()
        ..sort((a, b) => a.priority.compareTo(b.priority));

      expect(enabled.first.type, 'miruro');
      expect(enabled.first.params['baseUrl'], MiruroStreamProvider.defaultBaseUrl);
      expect(enabled.where((p) => p.type == 'demo'), isEmpty);
      expect(buildStreamProvider(enabled.first, Dio()), isA<MiruroStreamProvider>());
    });
  });
}
