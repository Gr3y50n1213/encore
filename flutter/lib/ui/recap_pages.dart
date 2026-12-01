// The ways into the recap: Home's row in its season, and the page that lists the
// years and months, with the switch and Delete past recaps. The story itself is
// ui/recap/story.dart.
import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../recap/document.dart' show monthNames;
import 'dialogs.dart';
import 'material.dart';
import 'settings/common.dart';

export 'recap/story.dart' show RecapStory;

String recapPath(int year, [int? month]) => '/recap/story?year=$year${month == null ? '' : '&month=$month'}';

/// Home's way in, in December and January.
class RecapEntry extends ConsumerWidget {
  const RecapEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    if (now.month != 12 && now.month != 1) return const SizedBox.shrink();
    final year = now.month == 12 ? now.year : now.year - 1;
    if (tryRead(ref.watch(coreProvider).recapEnabled) != true) return const SizedBox.shrink();
    return SettingsRow(
      'Your $year recap',
      line: 'Your year in music',
      icon: Icons.celebration_rounded,
      onTap: () => unawaited(context.push(recapPath(year))),
    );
  }
}

/// The recaps there are, and the switch for them.
class RecapListPage extends ConsumerStatefulWidget {
  const RecapListPage({super.key});

  @override
  ConsumerState<RecapListPage> createState() => _RecapListPageState();
}

class _RecapListPageState extends ConsumerState<RecapListPage> {
  List<int> _kept = const [];

  Encore get _core => ref.read(coreProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final years = await ref.read(coreProvider).recapKeptYears();
      if (mounted) setState(() => _kept = years.toList());
    } on ApiError {
      // This year's is still offered.
    }
  }

  Future<void> _delete() async {
    final yes = await confirm(
      context,
      title: 'Delete past recaps?',
      line: 'Every year before this one is deleted on every device and your server, and is never built again.',
      yes: 'Delete',
      destructive: true,
    );
    if (!yes) return;
    await run(ref, _core.deletePastRecaps, done: 'Past recaps deleted');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = tryRead(_core.recapEnabled);
    final now = DateTime.now();
    final years = {now.year, ..._kept}.toList()..sort((a, b) => b.compareTo(a));
    return SettingsPage(
      title: 'Your recap',
      children: [
        if (enabled != null)
          SettingsSwitch(
            'Recap',
            line: 'Off: nothing is built, on any device',
            value: enabled,
            onChanged: (on) async {
              await run(ref, () => _core.setRecapEnabled(enabled: on));
              await _load();
              if (mounted) setState(() {});
            },
          ),
        if (enabled != false) ...[
          const SettingsGroup('Years'),
          for (final y in years)
            SettingsRow(
              y == now.year ? '$y so far' : '$y',
              icon: Icons.celebration_outlined,
              onTap: () => unawaited(context.push(recapPath(y))),
            ),
          SettingsGroup('Months of ${now.year}'),
          for (var m = now.month; m >= 1; m--)
            SettingsRow(
              monthNames[m - 1],
              icon: Icons.calendar_month_outlined,
              onTap: () => unawaited(context.push(recapPath(now.year, m))),
            ),
        ],
        SettingsRow('Delete past recaps', icon: Icons.delete_outline_rounded, destructive: true, onTap: () => unawaited(_delete())),
      ],
    );
  }
}
