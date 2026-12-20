import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_client.dart';
import '../models/anime_model.dart';
import 'anilist_client.dart';

final aniListClientProvider = Provider<AniListClient>(
  (ref) => AniListClient(ref.watch(dioProvider)),
);

final trendingProvider = FutureProvider<List<AnimeModel>>(
  (ref) => ref.watch(aniListClientProvider).trending(),
);

final animeDetailsProvider = FutureProvider.family<AnimeModel, int>(
  (ref, id) => ref.watch(aniListClientProvider).details(id),
);
