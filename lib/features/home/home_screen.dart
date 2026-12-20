import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_colors.dart';
import '../../core/network/app_exception.dart';
import '../../core/router/app_router.dart';
import '../../core/storage/settings_repository.dart';
import '../../core/storage/watch_history_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/typography.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/primitives.dart';
import '../../data/anilist/anilist_providers.dart';
import '../../data/providers/provider_orchestrator.dart';
import 'widgets/anime_views.dart';
import 'widgets/continue_watching_strip.dart';
import 'widgets/home_top_bar.dart';
import 'widgets/instant_resume_card.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    await ref.read(aniListClientProvider).trending(force: true);
    ref.invalidate(trendingProvider);
    await ref.read(trendingProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Start the orchestrator (config load + remote refresh) on first paint
    // so the first PLAY never waits on it.
    ref.watch(providerOrchestratorProvider);

    final viewMode = ref.watch(settingsProvider.select((s) => s.viewMode));
    final trending = ref.watch(trendingProvider);
    ref.watch(watchHistoryProvider);
    final continueList = ref.read(watchHistoryProvider.notifier).continueWatching();
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final grid = viewMode == ViewMode.grid;

    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.slash): () => context.push(Routes.search),
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              RefreshIndicator(
                onRefresh: () => _refresh(ref),
                color: context.accent,
                backgroundColor: AppColors.surface1,
                strokeWidth: 1.5,
                edgeOffset: top + HomeTopBar.height,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  slivers: [
                    SliverToBoxAdapter(child: SizedBox(height: top + HomeTopBar.height)),
                    const SliverToBoxAdapter(child: InstantResumeCard()),
                    if (continueList.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: SectionHeader(
                          'CONTINUE WATCHING',
                          trailing: Text(pad(continueList.length), style: AppType.mono(size: 10.5)),
                        ),
                      ),
                      SliverToBoxAdapter(child: ContinueWatchingStrip(entries: continueList)),
                    ],
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        'TRENDING',
                        trailing: Text(
                          trending.value == null ? '--' : pad(trending.value!.length),
                          style: AppType.mono(size: 10.5),
                        ),
                      ),
                    ),
                    trending.when(
                      data: (items) => items.isEmpty
                          ? const SliverToBoxAdapter(
                              child: EmptyState(icon: LucideIcons300.film, title: 'NOTHING TRENDING'),
                            )
                          : (grid ? CinemaGrid(items: items) : TuiList(items: items)),
                      loading: () => AnimeViewSkeleton(grid: grid),
                      error: (e, _) => SliverToBoxAdapter(
                        child: EmptyState(
                          icon: LucideIcons300.wifiOff,
                          title: describeError(e),
                          message: 'AniList could not be reached. Cached episodes still play offline.',
                          actionLabel: 'RETRY',
                          onAction: () => ref.invalidate(trendingProvider),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(child: SizedBox(height: bottom + Gap.xxl)),
                  ],
                ),
              ),
              const Positioned(top: 0, left: 0, right: 0, child: HomeTopBar()),
            ],
          ),
        ),
      ),
    );
  }

  static String pad(int n) => n.toString().padLeft(2, '0');
}
