import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_colors.dart';
import '../../core/network/app_exception.dart';
import '../../core/storage/offline_cache_manager.dart';
import '../../core/storage/preferences.dart';
import '../../core/storage/settings_repository.dart';
import '../../core/storage/watch_history_repository.dart';
import '../../core/theme/typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/primitives.dart';
import '../../data/anilist/anilist_client.dart';
import '../../data/anilist/anilist_providers.dart';
import '../../data/models/anime_model.dart';
import '../../data/models/cached_episode.dart';
import '../../data/models/stream_source.dart';
import '../home/widgets/anime_views.dart';

/// Instant search: autofocused field, 250ms debounce, stale results stay on
/// screen while new ones load, and cached queries render with zero latency.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  int _seq = 0;

  String _query = '';
  FormatFilter _format = FormatFilter.all;
  List<AnimeModel> _results = const [];
  bool _loading = false;
  Object? _error;
  List<String> _recent = const [];

  @override
  void initState() {
    super.initState();
    final raw = ref.read(sharedPreferencesProvider).getString(PrefKeys.recentSearches);
    if (raw != null) {
      try {
        _recent = (jsonDecode(raw) as List).cast<String>();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    setState(() => _query = q);
    if (q.isEmpty) {
      setState(() {
        _results = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    final cached = ref.read(aniListClientProvider).cachedSearch(q, _format);
    if (cached != null) {
      setState(() {
        _results = cached;
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () => _run(q));
  }

  Future<void> _run(String q) async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await ref.read(aniListClientProvider).search(q, format: _format);
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _remember(String q) {
    final next = [q, ..._recent.where((r) => r.toLowerCase() != q.toLowerCase())].take(8).toList();
    _recent = next;
    ref.read(sharedPreferencesProvider).setString(PrefKeys.recentSearches, jsonEncode(next));
  }

  void _open(AnimeModel anime) {
    if (_query.isNotEmpty) _remember(_query);
    openDetails(context, anime);
  }

  void _setFormat(FormatFilter f) {
    setState(() => _format = f);
    if (_query.isNotEmpty) _onChanged(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final translation = ref.watch(settingsProvider.select((s) => s.translation));
    final history = ref.watch(watchHistoryProvider);
    final offline = ref.watch(offlineCacheProvider);
    final top = MediaQuery.paddingOf(context).top;

    return Scaffold(
      body: Column(
        children: [
          SizedBox(height: top),
          SizedBox(
            height: 56,
            child: Row(
              children: [
                const SizedBox(width: Gap.xs),
                IconTap(icon: LucideIcons300.arrowLeft, onTap: () => context.pop()),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: _onChanged,
                    onSubmitted: (_) {
                      if (_results.isNotEmpty) _open(_results.first);
                    },
                    style: AppType.sans(size: 15, weight: FontWeight.w500),
                    decoration: InputDecoration(
                      hintText: 'Search anime',
                      prefixIcon: const Icon(LucideIcons300.search, size: 16, color: AppColors.muted),
                      prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconTap(
                              icon: LucideIcons300.x,
                              size: 16,
                              boxSize: 36,
                              color: AppColors.muted,
                              onTap: () {
                                _controller.clear();
                                _onChanged('');
                                _focus.requestFocus();
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: Gap.md),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: 6),
              children: [
                for (final t in Translation.values) ...[
                  MonoChip(
                    label: t.label,
                    selected: translation == t,
                    onTap: () => ref.read(settingsProvider.notifier).update((s) => s.copyWith(translation: t)),
                  ),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 6),
                const Center(child: SizedBox(width: 1, height: 18, child: ColoredBox(color: AppColors.hairlineStrong))),
                const SizedBox(width: 12),
                for (final f in FormatFilter.values) ...[
                  MonoChip(label: f.label, selected: _format == f, onTap: () => _setFormat(f)),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          SizedBox(height: 2, child: _loading ? const LinearProgressIndicator(minHeight: 1) : const Hairline()),
          Expanded(child: _body(translation, history.keys.toSet(), offline)),
        ],
      ),
    );
  }

  Widget _body(Translation translation, Set<int> watched, Map<String, CachedEpisode> offline) {
    if (_query.isEmpty) return _recentList();
    if (_error != null && _results.isEmpty) {
      return EmptyState(
        icon: LucideIcons300.wifiOff,
        title: describeError(_error!),
        actionLabel: 'RETRY',
        onAction: () => _run(_query),
      );
    }
    if (!_loading && _results.isEmpty) {
      return EmptyState(icon: LucideIcons300.search, title: 'NO MATCHES', message: 'Nothing on AniList for "$_query".');
    }
    final history = ref.read(watchHistoryProvider);
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + Gap.xl),
      itemCount: _results.length,
      itemBuilder: (context, i) {
        final a = _results[i];
        final cached = offline.values.where((e) => e.anime.id == a.id && e.status == CacheStatus.done).length;
        return TuiAnimeRow(
          index: i + 1,
          anime: a,
          translationLabel: translation.label,
          cachedCount: cached,
          lastEpisode: watched.contains(a.id) ? history[a.id]?.lastEpisode : null,
          onTap: () => _open(a),
        );
      },
    );
  }

  Widget _recentList() {
    if (_recent.isEmpty) {
      return const EmptyState(
        icon: LucideIcons300.terminal,
        title: 'TYPE TO SEARCH',
        message: 'Results appear as you type. Press enter to open the top match.',
      );
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        SectionHeader(
          'RECENT',
          trailing: GestureDetector(
            onTap: () {
              setState(() => _recent = const []);
              ref.read(sharedPreferencesProvider).remove(PrefKeys.recentSearches);
            },
            child: Text('CLEAR', style: AppType.mono(size: 10.5)),
          ),
        ),
        for (final r in _recent)
          InkWell(
            onTap: () {
              _controller.text = r;
              _controller.selection = TextSelection.collapsed(offset: r.length);
              _onChanged(r);
            },
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.hairline))),
              child: Row(
                children: [
                  const Icon(LucideIcons300.history, size: 15, color: AppColors.muted),
                  const SizedBox(width: Gap.md),
                  Expanded(child: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14))),
                  const Icon(LucideIcons300.cornerDownLeft, size: 14, color: AppColors.faint),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
