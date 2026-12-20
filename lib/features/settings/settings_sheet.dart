import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' hide StreamProvider;
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/api_endpoints.dart';
import '../../core/constants/app_colors.dart';
import '../../core/storage/offline_cache_manager.dart';
import '../../core/storage/settings_repository.dart';
import '../../core/storage/watch_history_repository.dart';
import '../../core/theme/typography.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/ani_switch.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/mono_segmented.dart';
import '../../core/widgets/primitives.dart';
import '../../data/models/cached_episode.dart';
import '../../data/providers/provider_orchestrator.dart';

Future<void> showSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const SettingsSheet(),
  );
}

class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({super.key});

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  late final TextEditingController _url =
      TextEditingController(text: ref.read(settingsProvider).providerConfigUrl);
  String? _configMessage;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _reloadConfig() async {
    final url = _url.text.trim().isEmpty ? ApiEndpoints.defaultProviderConfigUrl : _url.text.trim();
    ref.read(settingsProvider.notifier).update((s) => s.copyWith(providerConfigUrl: url));
    setState(() => _configMessage = 'FETCHING…');
    final ok = await ref.read(providerOrchestratorProvider).refresh(url);
    if (!mounted) return;
    HapticFeedback.lightImpact();
    setState(() => _configMessage = ok ? 'REMOTE CONFIG APPLIED' : 'UNREACHABLE · KEPT CURRENT RULES');
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final offline = ref.watch(offlineCacheProvider);
    final orchestrator = ref.watch(providerOrchestratorProvider);
    final doneCount = offline.values.where((e) => e.status == CacheStatus.done).length;
    final activeCount = offline.values.where((e) => e.status.isActive).length;
    final bytes = ref.read(offlineCacheProvider.notifier).totalBytes;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom + Gap.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.sm, 0),
              child: Row(
                children: [
                  Text('SETTINGS', style: AppType.mono(size: 12, weight: FontWeight.w700, color: AppColors.text, letterSpacing: 1.6)),
                  const Spacer(),
                  IconTap(icon: LucideIcons300.x, onTap: () => Navigator.pop(context)),
                ],
              ),
            ),
            const SectionHeader('PLAYBACK', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.md)),
            const _Label('PREFERRED QUALITY'),
            _Pad(
              MonoSegmented<int>(
                options: kQualityOptions,
                value: settings.preferredQuality,
                labelOf: (q) => '${q}P',
                onChanged: (q) => notifier.update((s) => s.copyWith(preferredQuality: q)),
              ),
            ),
            _ToggleRow(
              title: 'AUTO-NEXT',
              subtitle: 'Play the next episode when one ends.',
              value: settings.autoNext,
              onChanged: (v) => notifier.update((s) => s.copyWith(autoNext: v)),
            ),
            _ToggleRow(
              title: 'AUTO-SKIP OPENING',
              subtitle: 'Jump past AniSkip OP markers without a tap.',
              value: settings.autoSkipOp,
              onChanged: (v) => notifier.update((s) => s.copyWith(autoSkipOp: v)),
            ),
            _ToggleRow(
              title: 'START AT 200% GAIN',
              subtitle: 'libmpv software boost for noisy commutes.',
              value: settings.boostByDefault,
              onChanged: (v) => notifier.update((s) => s.copyWith(boostByDefault: v)),
            ),
            _ToggleRow(
              title: 'INSTANT RESUME',
              subtitle: 'Cold launch opens your last episode directly.',
              value: settings.instantResumeOnLaunch,
              onChanged: (v) => notifier.update((s) => s.copyWith(instantResumeOnLaunch: v)),
            ),
            const SectionHeader('COMMUTE MODE', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.xl, Gap.lg, Gap.md)),
            const _Label('CACHE QUALITY'),
            _Pad(
              MonoSegmented<int>(
                options: kQualityOptions,
                value: settings.cacheQuality,
                labelOf: (q) => '${q}P',
                onChanged: (q) => notifier.update((s) => s.copyWith(cacheQuality: q)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, 0),
              child: Row(
                children: [
                  const Icon(LucideIcons300.hardDrive, size: 16, color: AppColors.muted),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(
                      '${pad2(doneCount)} CACHED · ${formatBytes(bytes)}${activeCount > 0 ? ' · ${pad2(activeCount)} IN QUEUE' : ''}',
                      style: AppType.mono(size: 10.5, color: AppColors.text),
                    ),
                  ),
                  HairlineButton(
                    label: 'CLEAR',
                    height: 32,
                    onTap: offline.isEmpty ? null : () => ref.read(offlineCacheProvider.notifier).clearAll(),
                  ),
                ],
              ),
            ),
            const SectionHeader('APPEARANCE', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.xl, Gap.lg, Gap.md)),
            const _Label('ACCENT'),
            _Pad(
              MonoSegmented<AccentChoice>(
                options: AccentChoice.values,
                value: settings.accent,
                labelOf: (a) => a.label,
                onChanged: (a) => notifier.update((s) => s.copyWith(accent: a)),
              ),
            ),
            const SectionHeader('SOURCES', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.xl, Gap.lg, Gap.md)),
            ValueListenableBuilder<OrchestratorStatus>(
              valueListenable: orchestrator.status,
              builder: (context, status, _) {
                final line = [
                  'CONFIG v${status.configVersion ?? '-'}',
                  status.origin?.label ?? 'LOADING',
                  '${status.enabledCount}/${status.providerCount} ENABLED',
                  if (status.unknownTypes.isNotEmpty) '${status.unknownTypes.length} UNKNOWN TYPE',
                ].join(' · ');
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          StatusDot(size: 6, pulse: status.refreshing),
                          const SizedBox(width: Gap.sm),
                          Expanded(child: Text(line, style: AppType.mono(size: 10.5, color: AppColors.text))),
                        ],
                      ),
                      const SizedBox(height: Gap.md),
                      for (final p in orchestrator.providers)
                        Container(
                          height: 34,
                          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.hairline))),
                          child: Row(
                            children: [
                              SizedBox(width: 34, child: Text(pad2(p.priority), style: AppType.mono(size: 10, color: AppColors.faint))),
                              Expanded(child: Text(p.name, style: AppType.mono(size: 10.5, color: p.spec.enabled ? AppColors.text : AppColors.faint))),
                              MonoBadge(p.spec.type.toUpperCase()),
                              const SizedBox(width: 6),
                              MonoBadge(p.spec.enabled ? 'ON' : 'OFF'),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: Gap.md),
            const _Label('REMOTE CONFIG URL'),
            _Pad(
              TextField(
                controller: _url,
                style: AppType.mono(size: 11, color: AppColors.text),
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(hintText: ApiEndpoints.defaultProviderConfigUrl),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, 0),
              child: Row(
                children: [
                  HairlineButton(label: 'RELOAD', icon: LucideIcons300.refreshCw, height: 34, onTap: _reloadConfig),
                  const SizedBox(width: Gap.sm),
                  HairlineButton(
                    label: 'USE BUNDLED',
                    height: 34,
                    onTap: () async {
                      await ref.read(providerOrchestratorProvider).resetToBundled();
                      if (mounted) setState(() => _configMessage = 'BUNDLED RULES APPLIED');
                    },
                  ),
                ],
              ),
            ),
            if (_configMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, 0),
                child: Text(_configMessage!, style: AppType.mono(size: 10)),
              ),
            const SectionHeader('DATA', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.xl, Gap.lg, Gap.md)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
              child: Row(
                children: [
                  Expanded(child: Text('WATCH HISTORY', style: AppType.mono(size: 10.5, color: AppColors.text))),
                  HairlineButton(
                    label: 'CLEAR',
                    height: 32,
                    onTap: () {
                      ref.read(watchHistoryProvider.notifier).clear();
                      HapticFeedback.lightImpact();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gap.xl),
            Center(child: Text('ANI 0.1.0 · LIBMPV · ANILIST · ANISKIP', style: AppType.mono(size: 9.5, color: AppColors.faint))),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.sm),
        child: Text(text, style: AppType.label()),
      );
}

class _Pad extends StatelessWidget {
  const _Pad(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: Gap.lg), child: child);
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.sm, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppType.mono(size: 11, weight: FontWeight.w600, color: AppColors.text, letterSpacing: 0.9)),
                const SizedBox(height: 3),
                Text(subtitle, style: AppType.sans(size: 12, color: AppColors.muted, weight: FontWeight.w400)),
              ],
            ),
          ),
          AniSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
