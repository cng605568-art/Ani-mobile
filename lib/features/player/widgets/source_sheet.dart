import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/primitives.dart';
import '../../../data/models/stream_source.dart';
import '../playback_controller.dart';

/// Optional manual override. Auto-selection is the default; this exists for
/// the rare moment you want a different quality or mirror.
Future<void> showSourceSheet(BuildContext context, PlaybackController controller) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (sheet) => _SourceSheet(controller: controller),
  );
}

class _SourceSheet extends StatelessWidget {
  const _SourceSheet({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final session = controller.session;
    final current = controller.ui.value.stream;

    void pick(ValidatedStream s) {
      Navigator.pop(context);
      controller.switchTo(s);
    }

    final qualities = (session != null && current != null) ? session.qualitiesFor(current.providerId) : <ValidatedStream>[];
    final providers = session?.bestPerProvider() ?? const <ValidatedStream>[];
    final failures = session?.failures ?? const <String, String>{};
    final failed = controller.failedIds;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: Gap.lg),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, 0),
              child: Text(
                session == null
                    ? 'PLAYING OFFLINE COPY'
                    : 'AUTO-SELECTED · RESOLVED IN ${session.resolvedIn?.inMilliseconds ?? 0}MS',
                style: AppType.mono(size: 10.5, color: AppColors.muted),
              ),
            ),
            if (qualities.length > 1) ...[
              const SectionHeader('QUALITY', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.sm)),
              for (final q in qualities)
                _Row(
                  selected: q.id == current?.id,
                  failed: failed.contains(q.id),
                  title: q.source.qualityLabel,
                  meta: q.source.bandwidthCap != null ? '${(q.source.bandwidthCap! / 1000).round()} KBPS' : q.source.kind.label,
                  onTap: () => pick(q),
                ),
            ],
            if (providers.isNotEmpty) ...[
              const SectionHeader('SOURCE', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.sm)),
              for (final p in providers)
                _Row(
                  selected: p.providerId == current?.providerId,
                  failed: failed.contains(p.id),
                  title: p.source.providerName,
                  meta: failed.contains(p.id)
                      ? 'FAILED IN PLAYBACK'
                      : '${p.source.qualityLabel} · ${p.source.kind.label} · ${p.latency.inMilliseconds}MS',
                  onTap: () => pick(p),
                ),
            ],
            if (failures.isNotEmpty) ...[
              const SectionHeader('UNAVAILABLE', padding: EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.sm)),
              for (final f in failures.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(LucideIcons300.circleDashed, size: 14, color: AppColors.faint),
                      const SizedBox(width: Gap.md),
                      Expanded(child: Text(f.key.toUpperCase(), style: AppType.mono(size: 10.5, color: AppColors.faint))),
                      Text(f.value, style: AppType.mono(size: 10, color: AppColors.faint)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.selected, required this.title, required this.meta, required this.onTap, this.failed = false});

  final bool selected;
  final bool failed;
  final String title;
  final String meta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: selected ? null : onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.hairline))),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: selected ? const StatusDot(size: 6) : const SizedBox.shrink(),
            ),
            Expanded(
              child: Text(
                title,
                style: AppType.mono(
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: failed ? AppColors.faint : (selected ? AppColors.text : AppColors.muted),
                ),
              ),
            ),
            Text(meta, style: AppType.mono(size: 10, color: failed ? AppColors.faint : AppColors.muted)),
            if (selected) ...[
              const SizedBox(width: Gap.sm),
              const Icon(LucideIcons300.check, size: 14, color: AppColors.text),
            ],
          ],
        ),
      ),
    );
  }
}
