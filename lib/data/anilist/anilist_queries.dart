/// GraphQL documents for https://graphql.anilist.co (no API key required).
abstract final class AniListQueries {
  static const String _card = '''
fragment card on Media {
  id
  idMal
  title { romaji english native }
  synonyms
  coverImage { extraLarge large color }
  bannerImage
  episodes
  duration
  status
  format
  season
  seasonYear
  averageScore
  genres
  nextAiringEpisode { episode airingAt }
}
''';

  static const String trending = '''
query Trending(\$page: Int, \$perPage: Int) {
  Page(page: \$page, perPage: \$perPage) {
    media(type: ANIME, sort: [TRENDING_DESC, POPULARITY_DESC], isAdult: false) {
      ...card
    }
  }
}
$_card''';

  static const String search = '''
query Search(\$search: String, \$format: MediaFormat, \$perPage: Int) {
  Page(page: 1, perPage: \$perPage) {
    media(type: ANIME, search: \$search, format: \$format, isAdult: false, sort: [SEARCH_MATCH, POPULARITY_DESC]) {
      ...card
    }
  }
}
$_card''';

  static const String details = '''
query Details(\$id: Int) {
  Media(id: \$id, type: ANIME) {
    ...card
    description(asHtml: false)
    studios(isMain: true) { nodes { name } }
    streamingEpisodes { title thumbnail }
  }
}
$_card''';
}
