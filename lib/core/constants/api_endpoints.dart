/// Remote endpoints. Neither service needs an API key.
abstract final class ApiEndpoints {
  /// AniList GraphQL: trending, search, details, cover art, `idMal`.
  static const String anilistGraphql = 'https://graphql.anilist.co';

  /// AniSkip v2: community OP/ED timestamps keyed by MyAnimeList id.
  static const String aniskipBase = 'https://api.aniskip.com/v2';

  static String aniskipSkipTimes(int malId, int episode) =>
      '$aniskipBase/skip-times/$malId/$episode'
      '?types[]=op&types[]=ed&types[]=recap&episodeLength=0';

  /// Remote provider config. Edit this file in the repo and every installed
  /// app picks up the new scraper rules on its next launch; no rebuild needed.
  static const String defaultProviderConfigUrl =
      'https://raw.githubusercontent.com/cng605568-art/Ani-mobile/ci-smoke/assets/config/providers.json';

  /// Bundled fallback used on first launch and whenever the remote config is
  /// unreachable and nothing is cached yet.
  static const String providerConfigAsset = 'assets/config/providers.json';
}
