import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/anime_model.dart';
import '../../features/details/details_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/player/player_screen.dart';
import '../../features/search/search_screen.dart';
import '../storage/settings_repository.dart';
import '../storage/watch_history_repository.dart';

/// Route builders, so screens never hand-assemble paths.
abstract final class Routes {
  static const home = '/';
  static const search = '/search';

  static String details(int animeId) => '/anime/$animeId';

  static String watch(int animeId, int episode, {bool resume = false}) =>
      '/watch/$animeId/$episode${resume ? '?resume=1' : ''}';
}

/// Decided once at cold start: with Instant Resume on and something in the
/// history, the app opens straight into the player (`ani-cli -c`).
final initialLocationProvider = Provider<String>((ref) {
  final settings = ref.read(settingsProvider);
  if (!settings.instantResumeOnLaunch) return Routes.home;
  final last = ref.read(watchHistoryProvider.notifier).lastWatched();
  if (last == null) return Routes.home;
  return Routes.watch(last.anime.id, last.lastEpisode, resume: true);
});

CustomTransitionPage<void> _fadePage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 160),
    reverseTransitionDuration: const Duration(milliseconds: 120),
    transitionsBuilder: (context, animation, secondary, child) =>
        FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut), child: child),
  );
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: ref.read(initialLocationProvider),
    routes: [
      GoRoute(
        path: Routes.home,
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: Routes.search,
        pageBuilder: (context, state) => _fadePage(state, const SearchScreen()),
      ),
      GoRoute(
        path: '/anime/:id',
        builder: (context, state) => DetailsScreen(
          animeId: int.parse(state.pathParameters['id']!),
          initial: state.extra is AnimeModel ? state.extra as AnimeModel : null,
        ),
      ),
      GoRoute(
        path: '/watch/:id/:ep',
        pageBuilder: (context, state) => _fadePage(
          state,
          PlayerScreen(
            animeId: int.parse(state.pathParameters['id']!),
            episode: int.parse(state.pathParameters['ep']!),
            resumeMode: state.uri.queryParameters['resume'] == '1',
            initialAnime: state.extra is AnimeModel ? state.extra as AnimeModel : null,
          ),
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
