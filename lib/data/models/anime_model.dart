/// An anime as described by AniList, plus a lightweight [AnimeSnapshot] that
/// is persisted with watch history and offline downloads so the player and
/// the home screen work without a network round-trip.
class AnimeModel {
  const AnimeModel({
    required this.id,
    required this.titleRomaji,
    this.idMal,
    this.titleEnglish,
    this.titleNative,
    this.synonyms = const [],
    this.coverLarge,
    this.coverExtraLarge,
    this.coverColor,
    this.bannerImage,
    this.description,
    this.episodes,
    this.nextAiringEpisode,
    this.nextAiringAt,
    this.status,
    this.format,
    this.season,
    this.seasonYear,
    this.averageScore,
    this.genres = const [],
    this.studios = const [],
    this.duration,
    this.streamingEpisodes = const [],
  });

  final int id;
  final int? idMal;
  final String titleRomaji;
  final String? titleEnglish;
  final String? titleNative;
  final List<String> synonyms;
  final String? coverLarge;
  final String? coverExtraLarge;
  final String? coverColor;
  final String? bannerImage;
  final String? description;

  /// Total planned episodes (null while unknown).
  final int? episodes;

  /// Number of the next episode to air, when the show is releasing.
  final int? nextAiringEpisode;

  /// Unix seconds.
  final int? nextAiringAt;
  final String? status;
  final String? format;
  final String? season;
  final int? seasonYear;
  final int? averageScore;
  final List<String> genres;
  final List<String> studios;

  /// Minutes per episode.
  final int? duration;
  final List<StreamingEpisode> streamingEpisodes;

  String get displayTitle =>
      (titleEnglish != null && titleEnglish!.trim().isNotEmpty) ? titleEnglish! : titleRomaji;

  String? get cover => coverExtraLarge ?? coverLarge;

  bool get isAiring => status == 'RELEASING';

  bool get notYetAired => status == 'NOT_YET_RELEASED';

  /// Episodes that can be played right now.
  int get availableEpisodes {
    if (nextAiringEpisode != null) return (nextAiringEpisode! - 1).clamp(0, 9999).toInt();
    if (episodes != null) return episodes!;
    final numbered = streamingEpisodes.map((e) => e.number ?? 0).fold<int>(0, (a, b) => a > b ? a : b);
    if (numbered > 0) return numbered;
    if (notYetAired) return 0;
    return format == 'MOVIE' ? 1 : 0;
  }

  /// Every known title, best first, for providers that search by name.
  List<String> get searchTitles {
    final seen = <String>{};
    return [titleEnglish, titleRomaji, ...synonyms, titleNative]
        .whereType<String>()
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty && seen.add(t.toLowerCase()))
        .toList();
  }

  String get formatLabel => switch (format) {
        'TV_SHORT' => 'TV SHORT',
        final String f => f,
        null => 'ANIME',
      };

  /// e.g. `TV · 2024 · 24 EP · 23 MIN`
  String get metaLine {
    final parts = <String>[
      formatLabel,
      if (seasonYear != null) '$seasonYear',
      if (episodes != null)
        '$episodes EP'
      else if (availableEpisodes > 0)
        '$availableEpisodes+ EP',
      if (duration != null) '$duration MIN',
    ];
    return parts.join(' · ');
  }

  String? episodeTitle(int number) {
    for (final e in streamingEpisodes) {
      if (e.number == number) return e.title;
    }
    return null;
  }

  String? episodeThumbnail(int number) {
    for (final e in streamingEpisodes) {
      if (e.number == number) return e.thumbnail;
    }
    return null;
  }

  factory AnimeModel.fromAniList(Map<String, dynamic> j) {
    final title = (j['title'] as Map?)?.cast<String, dynamic>() ?? const {};
    final cover = (j['coverImage'] as Map?)?.cast<String, dynamic>() ?? const {};
    final next = (j['nextAiringEpisode'] as Map?)?.cast<String, dynamic>();
    final studios = ((j['studios'] as Map?)?['nodes'] as List?)
            ?.map((n) => (n as Map)['name'] as String?)
            .whereType<String>()
            .toList() ??
        const <String>[];
    final streaming = (j['streamingEpisodes'] as List?)
            ?.map((e) => StreamingEpisode.fromAniList((e as Map).cast<String, dynamic>()))
            .toList() ??
        const <StreamingEpisode>[];

    return AnimeModel(
      id: j['id'] as int,
      idMal: j['idMal'] as int?,
      titleRomaji: (title['romaji'] as String?) ?? (title['english'] as String?) ?? 'Untitled',
      titleEnglish: title['english'] as String?,
      titleNative: title['native'] as String?,
      synonyms: (j['synonyms'] as List?)?.whereType<String>().toList() ?? const [],
      coverLarge: cover['large'] as String?,
      coverExtraLarge: cover['extraLarge'] as String?,
      coverColor: cover['color'] as String?,
      bannerImage: j['bannerImage'] as String?,
      description: _cleanDescription(j['description'] as String?),
      episodes: j['episodes'] as int?,
      nextAiringEpisode: next?['episode'] as int?,
      nextAiringAt: next?['airingAt'] as int?,
      status: j['status'] as String?,
      format: j['format'] as String?,
      season: j['season'] as String?,
      seasonYear: j['seasonYear'] as int?,
      averageScore: j['averageScore'] as int?,
      genres: (j['genres'] as List?)?.whereType<String>().toList() ?? const [],
      studios: studios,
      duration: j['duration'] as int?,
      streamingEpisodes: streaming,
    );
  }

  AnimeSnapshot toSnapshot() => AnimeSnapshot(
        id: id,
        idMal: idMal,
        title: displayTitle,
        titleRomaji: titleRomaji,
        cover: coverLarge ?? coverExtraLarge,
        banner: bannerImage,
        totalEpisodes: availableEpisodes == 0 ? episodes : availableEpisodes,
        format: format,
      );

  /// Rebuild a usable model from a snapshot (offline / Instant Resume).
  factory AnimeModel.fromSnapshot(AnimeSnapshot s) => AnimeModel(
        id: s.id,
        idMal: s.idMal,
        titleRomaji: s.titleRomaji ?? s.title,
        titleEnglish: s.title,
        coverLarge: s.cover,
        bannerImage: s.banner,
        episodes: s.totalEpisodes,
        format: s.format,
      );

  static String? _cleanDescription(String? raw) {
    if (raw == null) return null;
    final text = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return text.isEmpty ? null : text;
  }
}

class StreamingEpisode {
  const StreamingEpisode({required this.title, this.number, this.thumbnail});

  final int? number;
  final String title;
  final String? thumbnail;

  static final RegExp _pattern = RegExp(r'^Episode\s+(\d+)\s*(?:[-:–]\s*(.*))?$', caseSensitive: false);

  factory StreamingEpisode.fromAniList(Map<String, dynamic> j) {
    final raw = (j['title'] as String?)?.trim() ?? '';
    final m = _pattern.firstMatch(raw);
    final number = m == null ? null : int.tryParse(m.group(1)!);
    final cleaned = (m?.group(2)?.trim().isNotEmpty ?? false) ? m!.group(2)!.trim() : raw;
    return StreamingEpisode(number: number, title: cleaned, thumbnail: j['thumbnail'] as String?);
  }
}

/// The bits of an [AnimeModel] worth persisting locally.
class AnimeSnapshot {
  const AnimeSnapshot({
    required this.id,
    required this.title,
    this.idMal,
    this.titleRomaji,
    this.cover,
    this.banner,
    this.totalEpisodes,
    this.format,
  });

  final int id;
  final int? idMal;
  final String title;
  final String? titleRomaji;
  final String? cover;
  final String? banner;
  final int? totalEpisodes;
  final String? format;

  Map<String, dynamic> toJson() => {
        'id': id,
        'idMal': idMal,
        'title': title,
        'titleRomaji': titleRomaji,
        'cover': cover,
        'banner': banner,
        'totalEpisodes': totalEpisodes,
        'format': format,
      };

  factory AnimeSnapshot.fromJson(Map<String, dynamic> j) => AnimeSnapshot(
        id: j['id'] as int,
        idMal: j['idMal'] as int?,
        title: (j['title'] as String?) ?? 'Untitled',
        titleRomaji: j['titleRomaji'] as String?,
        cover: j['cover'] as String?,
        banner: j['banner'] as String?,
        totalEpisodes: j['totalEpisodes'] as int?,
        format: j['format'] as String?,
      );
}
