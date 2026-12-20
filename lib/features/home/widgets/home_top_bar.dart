import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/router/app_router.dart';
import '../../../core/storage/settings_repository.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/primitives.dart';
import '../../settings/settings_sheet.dart';

/// Minimal floating top bar: wordmark, instant search trigger, view toggle,
/// settings. No bottom navigation anywhere in the app.
class HomeTopBar extends ConsumerWidget {
  const HomeTopBar({super.key});

  static const double height = 56;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final mode = ref.watch(settingsProvider.select((s) => s.viewMode));

    return Container(
      padding: EdgeInsets.only(top: top),
      decoration: const BoxDecoration(
        color: Color(0xF0000000),
        border: Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            const SizedBox(width: Gap.lg),
            const _Wordmark(),
            const SizedBox(width: Gap.md),
            Expanded(child: _SearchTrigger(onTap: () => context.push(Routes.search))),
            const SizedBox(width: Gap.xs),
            IconTap(
              icon: mode == ViewMode.grid ? LucideIcons300.rows3 : LucideIcons300.layoutGrid,
              tooltip: mode == ViewMode.grid ? 'TUI list' : 'Cinema grid',
              onTap: () => ref.read(settingsProvider.notifier).update(
                    (s) => s.copyWith(viewMode: s.viewMode == ViewMode.grid ? ViewMode.list : ViewMode.grid),
                  ),
            ),
            IconTap(
              icon: LucideIcons300.slidersHorizontal,
              tooltip: 'Settings',
              onTap: () => showSettingsSheet(context),
            ),
            const SizedBox(width: Gap.xs),
          ],
        ),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text('ani', style: AppType.mono(size: 16, weight: FontWeight.w800, color: AppColors.text, letterSpacing: -0.2)),
        const SizedBox(width: 2),
        Container(width: 7, height: 15, color: AppColors.text),
      ],
    );
  }
}

class _SearchTrigger extends StatelessWidget {
  const _SearchTrigger({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface1,
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadii.controlRadius,
        side: BorderSide(color: AppColors.hairline),
      ),
      child: InkWell(
        borderRadius: AppRadii.controlRadius,
        onTap: onTap,
        child: SizedBox(
          height: 36,
          child: Row(
            children: [
              const SizedBox(width: 10),
              const Icon(LucideIcons300.search, size: 16, color: AppColors.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Search anime',
                  overflow: TextOverflow.ellipsis,
                  style: AppType.sans(size: 13.5, color: AppColors.faint, weight: FontWeight.w500),
                ),
              ),
              const MonoBadge('/'),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
