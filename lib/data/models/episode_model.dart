import 'anime_model.dart';

class EpisodeModel {
  const EpisodeModel({required this.number, this.title, this.thumbnail});

  final int number;
  final String? title;
  final String? thumbnail;

  /// `EP 01`, `EP 12`, `EP 104`. Always two digits minimum so the column of
  /// tabular numbers lines up.
  String get label => formatEpisode(number);

  String get displayTitle => title ?? 'Episode $number';

  static List<EpisodeModel> listFor(AnimeModel anime) {
    final count = anime.availableEpisodes;
    return List<EpisodeModel>.generate(
      count,
      (i) => EpisodeModel(
        number: i + 1,
        title: anime.episodeTitle(i + 1),
        thumbnail: anime.episodeThumbnail(i + 1),
      ),
    );
  }
}

String formatEpisode(int number) => 'EP ${number.toString().padLeft(2, '0')}';
