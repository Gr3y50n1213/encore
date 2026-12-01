// The ways into the recap: Home's row in its season, and the page that lists the
// years and months, with the switch and Delete past recaps. The story itself is
// ui/recap/story.dart.
import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:encore_core/encore_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/hemisphere.dart';
import '../recap/colours.dart';
import '../recap/document.dart';
import '../recap/library.dart';
import '../recap/pages.dart';
import '../recap/season.dart';
import '../theme/encore_theme.dart';
import 'dialogs.dart';
import 'material.dart';
import 'recap/parts.dart';
import 'settings/common.dart';

export 'recap/story.dart' show RecapStory;

String recapPath(int year, [int? month]) => '/recap/story?year=$year${month == null ? '' : '&month=$month'}';

/// The computer's day, for the recap's season (tests set their own).
final todayProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// What Home's card shows of a year.
typedef _Season = ({RecapView view, bool fresh, int more});

/// Null: no card. Nothing for Guest, for Recap off or with too few plays.
final _seasonProvider = FutureProvider.autoDispose.family<_Season?, int>((ref, year) async {
  final profile = ref.watch(appProvider.select((s) => s.profileId));
  ref.watch(syncProvider.select((s) => s.generation));
  ref.watch(listeningProvider);
  ref.watch(recapLookedProvider);
  final core = ref.watch(coreProvider);
  if (profile == null || tryRead(core.listeningState)?.guest != false || tryRead(core.recapEnabled) != true) {
    return null;
  }
  try {
    final json = await core.recap(
      year: year,
      packs: EncoreTokens.recap.variation.packsAtLaunch,
      southern: southernHere,
      utcOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
    );
    final view = RecapView(Recap.parse(json, year: year));
    if (view.pages.isEmpty) return null;
    final seen = ref.read(preferencesProvider).recapPlays(profile, year);
    final late = inFinalRun(ref.read(todayProvider)()) && seen != null;
    return (
      view: view,
      // The dot clears on every device once the story was finished on one.
      fresh: tryRead(() => core.recapProgress(year: year))?.finished != true,
      more: late ? max(0, view.recap.plays - seen) : 0,
    );
  } on ApiError {
    return null;
  } on FormatException {
    return null;
  }
});

/// Board 41, "When it is ready": on Home from 1 December ("so far") to 8 January (the
/// final run), the year's card, which opens the story. A New dot until the story is
/// finished; in the final run, how many plays arrived since it was last opened here.
class RecapEntry extends ConsumerWidget {
  const RecapEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = seasonYear(ref.watch(todayProvider)());
    if (year == null) return const SizedBox.shrink();
    final season = ref.watch(_seasonProvider(year)).value;
    if (season == null) return const SizedBox.shrink();
    final (:view, :fresh, :more) = season;
    final recap = view.recap;
    final line = more > 0
        ? '$more more ${more == 1 ? 'play' : 'plays'} since you last looked'
        : recap.soFar
            ? 'So far, to ${RecapFormat.countedThrough(recap)}'
            : 'Your ${recap.year} is ready';
    void open() => unawaited(context.push(recapPath(recap.year)));
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2, vertical: EncoreSpace.grid),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: RecapSkin(
            tones: view.tones(RecapRole.welcome),
            child: Builder(builder: (context) {
              final scheme = Theme.of(context).colorScheme;
              return Semantics(
                button: true,
                label: 'Your ${recap.year} in music. $line.${fresh ? ' New.' : ''}',
                onTap: open,
                excludeSemantics: true,
                child: Material(
                  key: const Key('recap-card'),
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(32),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: open,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 88,
                                height: 88,
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                decoration: ShapeDecoration(color: scheme.primary, shape: RecapShapes.cookie),
                                child: Headline(RecapWords.mark(recap), 30,
                                    color: scheme.onPrimary, oneLine: true, centred: true, fixed: true),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (fresh) Words('New', 13, 800, color: scheme.tertiary),
                                    Headline(RecapWords.welcomeTitle(recap), 24, smallest: 20, heading: true),
                                    const SizedBox(height: 2),
                                    Words(line, 14, 600),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // The whole card is the button; this shows what a click does.
                          Container(
                            constraints: const BoxConstraints(minHeight: 48),
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                            decoration: ShapeDecoration(color: scheme.primary, shape: const StadiumBorder()),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_arrow_rounded, size: 20, color: scheme.onPrimary),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Words(fresh ? 'Play your year' : 'Play it again', 16, 800,
                                      color: scheme.onPrimary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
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
              ref.read(recapLookedProvider.notifier).bump();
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
