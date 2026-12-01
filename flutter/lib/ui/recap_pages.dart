import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:encore_core/encore_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/folders.dart';
import '../core/hemisphere.dart';
import '../player/recap_snippet.dart';
import '../theme/encore_theme.dart';
import 'dialogs.dart';
import 'material.dart';
import 'recap_charts.dart';
import 'recap_look.dart';
import 'settings/common.dart';
import 'toast.dart';

/// The design packs this app draws (board 40).
const recapPacks = ['editorial', 'tide', 'bloom', 'glass'];

const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

String recapPath(int year, [int? month]) => '/recap/story?year=$year${month == null ? '' : '&month=$month'}';

/// One card of the story, read from the core's document (docs/core/recap-engine.md).
@immutable
class RecapCard {
  const RecapCard({
    required this.id,
    required this.title,
    this.headline,
    this.text = '',
    this.lines = const [],
    this.counts = const [],
    this.rule = '',
    this.songKeys = const [],
    this.charts = const [],
    this.snippet,
    this.layout = 0,
    this.seed = 0,
  });

  /// Which of the beat's layouts this year and person got: it turns the grounds.
  final int layout;

  /// Seeds the card's shapes, the same on every device.
  final int seed;

  /// The card's series, drawn in the pack's shapes.
  final List<RecapChart> charts;

  /// The song the card plays, and where the document says to start it.
  final ({String songKey, int? startMs})? snippet;

  final String id;
  final String title;

  /// The big words or number.
  final String? headline;
  final String text;
  final List<String> lines;

  /// "How this was counted".
  final List<String> counts;
  final String rule;

  /// The closer's songs.
  final List<String> songKeys;
}

@immutable
class Recap {
  const Recap({
    required this.kind,
    this.noneReason,
    this.soFar = false,
    this.counted,
    this.lead,
    this.cards = const [],
    this.pack,
    this.colours = const [],
  });

  /// The document's design pack.
  final String? pack;

  /// The year's colours, lead first ("#rrggbb").
  final List<String> colours;

  final String kind;
  final String? noneReason;
  final bool soFar;

  /// "Counted through 3 December".
  final String? counted;
  final Color? lead;
  final List<RecapCard> cards;

  static Recap parse(String json) {
    final doc = _map(jsonDecode(json));
    final through = doc['countedThroughUtcMs'];
    String? counted;
    if (through is int && through > 0) {
      final day = DateTime.fromMillisecondsSinceEpoch(through);
      counted = 'Counted through ${day.day} ${monthNames[day.month - 1]}';
    }
    final palette = _map(doc['palette']);
    final lead = palette['lead'];
    final colours = [for (final c in _list(palette['colours'])) '$c'];
    return Recap(
      pack: _map(doc['pack'])['id'] as String?,
      colours: [if (colours.isEmpty && lead is String) lead else ...colours],
      kind: doc['kind'] as String? ?? 'none',
      noneReason: doc['noneReason'] as String?,
      soFar: doc['soFar'] == true,
      counted: counted,
      lead: lead is String ? _colour(lead) : null,
      cards: [for (final beat in _list(doc['beats'])) _card(_map(beat))],
    );
  }

  static Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const {};
  static List<dynamic> _list(Object? v) => v is List ? v : const [];

  static Color? _colour(String hex) {
    final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }

  static const _titles = {
    'intro': 'Your year',
    'minutes': 'Minutes listened',
    'topSong': 'Your top song',
    'topArtist': 'Your top artist',
    'topAlbum': 'Your top album',
    'yourSound': 'Your sound',
    'personality': 'Your listening style',
    'closer': 'Your songs',
    'listeningClock': 'When you listen',
    'biggestDiscovery': 'Your biggest discovery',
    'comeback': 'The comeback',
    'obsessionWeek': 'Your obsession week',
    'longestStreak': 'Longest streak',
    'songOfEachSeason': 'A song for each season',
    'mostReplayedDay': 'Most replayed day',
    'moodArc': 'Your mood through the year',
    'mostSungLine': 'The line you came back to',
    'householdDeepCut': 'A household deep cut',
  };

  /// A song, artist or album of the document in one line.
  static String? _named(Object? v) {
    final m = _map(v);
    final name = m['title'] ?? m['name'] ?? _map(m['song'])['title'] ?? _map(m['artist'])['name'];
    if (name is! String) return null;
    final by = m['artist'] ?? _map(m['song'])['artist'];
    final plays = m['plays'] ?? _map(m['song'])['plays'];
    return [
      if (m['season'] case final String season) '$season:',
      name,
      if (by is String) 'by $by',
      if (plays is int) '· $plays plays',
    ].join(' ');
  }

  static RecapCard _card(Map<String, dynamic> beat) {
    final id = beat['id'] as String? ?? '';
    final data = _map(beat['data']);
    final math = _map(beat['math']);
    final lines = <String>[
      for (final v in data.values)
        if (v is List)
          for (final item in v) ?_named(item),
    ];
    final headline = switch (id) {
      'intro' => data['yearLine'] as String? ?? '${data['year'] ?? ''}',
      'minutes' => '${data['minutes'] ?? ''}',
      'longestStreak' => '${data['days'] ?? ''} days',
      'topSong' || 'topArtist' || 'topAlbum' => _named(_list(data['top']).firstOrNull),
      _ => (data['name'] ?? data['title']) as String? ?? _named(data['song']) ?? _named(data['artist']),
    };
    return RecapCard(
      id: id,
      title: _titles[id] ?? 'Your year',
      headline: headline,
      text: beat['text'] as String? ?? '',
      // The headline names the first of a top list already.
      lines: id.startsWith('top') && lines.isNotEmpty ? lines.sublist(1) : lines,
      counts: [
        for (final c in _list(math['counts']))
          '${_map(c)['label']}: ${_amount(_map(c)['value'], _map(c)['unit'])}',
      ],
      rule: math['rule'] as String? ?? '',
      songKeys: [for (final k in _list(data['songKeys'])) '$k'],
      charts: RecapChart.of(id, data),
      snippet: _snippet(id, data),
      layout: beat['layout'] is int ? beat['layout'] as int : 0,
      seed: beat['shapeSeed'] is int ? beat['shapeSeed'] as int : id.codeUnits.fold(0, (a, b) => a + b),
    );
  }

  /// The song cards (board 39, item 5). The season card plays its first season's.
  static ({String songKey, int? startMs})? _snippet(String id, Map<String, dynamic> data) {
    final (song, start) = switch (id) {
      'topSong' => (_map(_list(data['top']).firstOrNull), data['snippetStartMs']),
      'songOfEachSeason' => (_map(_map(_list(data['seasons']).firstOrNull)['song']), null),
      'mostReplayedDay' || 'householdDeepCut' => (_map(data['song']), null),
      'mostSungLine' => (_map(data['song']), data['lineStartMs']),
      _ => (const <String, dynamic>{}, null),
    };
    final key = song['key'];
    return key is String ? (songKey: key, startMs: start is int ? start : null) : null;
  }

  static String _amount(Object? value, Object? unit) => switch (unit) {
        'permille' when value is int => '${(value + 5) ~/ 10}%',
        'count' => '$value',
        _ => '$value ${unit ?? ''}'.trim(),
      };
}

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
class RecapPage extends ConsumerStatefulWidget {
  const RecapPage({super.key});

  @override
  ConsumerState<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends ConsumerState<RecapPage> {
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

/// Boards 39 to 41: the story, a card at a time. Arrow keys and clicks move on.
class RecapStory extends ConsumerStatefulWidget {
  const RecapStory({required this.year, this.month, super.key});

  final int year;
  final int? month;

  @override
  ConsumerState<RecapStory> createState() => _RecapStoryState();
}

class _RecapStoryState extends ConsumerState<RecapStory> {
  /// The showing card's boundary, for its picture; a new one for each card, as the
  /// last is still on its way out.
  GlobalKey _picture = GlobalKey();
  Recap? _recap;
  String? _problem;
  int _at = 0;
  late bool _sound = ref.read(preferencesProvider).recapSound;
  late final RecapSnippet _snippet;

  @override
  void initState() {
    super.initState();
    _snippet = RecapSnippet(ref.read(coreProvider), ref.read(playerProvider), ref.read(audioBackendProvider));
    unawaited(_load());
  }

  @override
  void dispose() {
    // After the tree has settled: carrying on the music tells the player bar.
    scheduleMicrotask(_snippet.stop);
    super.dispose();
  }

  /// The card showing plays its song, or the last one's stops.
  void _hear() {
    final cards = _recap?.cards ?? const <RecapCard>[];
    final ask = _sound && _at < cards.length ? cards[_at].snippet : null;
    if (ask == null) {
      _snippet.stop();
    } else {
      _snippet.play(ask.songKey, ask.startMs);
    }
  }

  void _toggleSound() {
    setState(() => _sound = !_sound);
    ref.read(preferencesProvider).recapSound = _sound;
    _hear();
  }

  Future<void> _load() async {
    final core = ref.read(coreProvider);
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    final month = widget.month;
    try {
      final json = month == null
          ? await core.recap(year: widget.year, packs: recapPacks, southern: southernHere, utcOffsetMinutes: offset)
          : await core.recapMonth(
              year: widget.year, month: month, packs: recapPacks, southern: southernHere, utcOffsetMinutes: offset);
      final recap = Recap.parse(json);
      var at = 0;
      if (month == null) {
        final progress = tryRead(() => core.recapProgress(year: widget.year));
        if (progress != null && !progress.finished && progress.card < recap.cards.length) at = progress.card;
      }
      if (mounted) {
        setState(() {
          _recap = recap;
          _at = at;
        });
        _hear();
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on FormatException {
      if (mounted) setState(() => _problem = "This recap couldn't be read.");
    }
  }

  void _go(int to) {
    final cards = _recap?.cards.length ?? 0;
    if (to < 0 || to >= cards) return;
    setState(() {
      _at = to;
      _picture = GlobalKey();
    });
    _hear();
    if (widget.month != null) return;
    tryRead(() => ref.read(coreProvider).setRecapProgress(year: widget.year, card: to, finished: to == cards - 1));
  }

  void _close() => context.canPop() ? context.pop() : context.go('/home');

  /// The card as it shows, saved as a PNG in the Pictures folder. Nothing is sent.
  Future<void> _share() async {
    final toast = ref.read(toastProvider);
    final folder = ref.read(foldersProvider).pictures();
    final boundary = _picture.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    try {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      await folder.create(recursive: true);
      final name = 'recap-${widget.year}${widget.month == null ? '' : '-${widget.month}'}-${_at + 1}.png';
      final file = File('${folder.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      toast.show('Saved to ${file.path}', duration: const Duration(seconds: 12));
    } on IOException {
      toast.show("The picture couldn't be saved");
    }
  }

  Future<void> _songs(RecapCard card, {required bool play}) async {
    final core = ref.read(coreProvider);
    final player = ref.read(playerProvider);
    final found = tryRead(() => core.recapSongs(songKeys: card.songKeys)) ?? const <RecapSong>[];
    final songs = [for (final s in found) ?s.song];
    if (songs.isEmpty) {
      ref.read(toastProvider).show("Those songs aren't in the library now");
      return;
    }
    if (play) {
      _snippet.stop();
      player.playSongs(songs, 0, StartedFrom.mix);
      _close();
    } else {
      await showAddToPlaylist(context, songs);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recap = _recap;
    final base = Theme.of(context);
    final lead = recap?.lead;
    final scheme = lead == null ? base.colorScheme : ColorScheme.fromSeed(seedColor: lead, brightness: base.brightness);
    final type = EncoreType.of(context);
    final what = widget.month == null ? '${widget.year}' : '${monthNames[widget.month! - 1]} ${widget.year}';

    Widget body;
    if (_problem != null) {
      body = Center(child: Text(_problem!));
    } else if (recap == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (recap.kind == 'none' || recap.cards.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            recap.noneReason == 'off'
                ? 'The recap is off. Turn it on under Your recap.'
                : 'Not enough listening for $what yet. A recap needs 10 plays.',
            textAlign: TextAlign.center,
            style: type.sectionHeader.copyWith(color: scheme.onSurface),
          ),
        ),
      );
    } else {
      final at = _at.clamp(0, recap.cards.length - 1);
      final card = recap.cards[at];
      final look = RecapLook(recap.pack, recap.colours);
      body = Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: LinearProgressIndicator(value: (at + 1) / recap.cards.length),
          ),
          if (look.fallback)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Shown in a simpler look on this device', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
            ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                // Editorial wipes the next card in from the left; the others
                // cross-fade.
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 120 : 500),
                  transitionBuilder: (child, animation) =>
                      look.pack == RecapPack.editorial && !MediaQuery.disableAnimationsOf(context)
                          ? AnimatedBuilder(
                              animation: animation,
                              child: child,
                              builder: (context, child) => ClipRect(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: Curves.easeInOut.transform(animation.value),
                                  child: child,
                                ),
                              ),
                            )
                          : FadeTransition(opacity: animation, child: child),
                  child: RepaintBoundary(
                    key: _picture,
                    child: _Card(card: card, recap: recap, look: look, what: what),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Previous card',
                  onPressed: at == 0 ? null : () => _go(at - 1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Text('${at + 1} of ${recap.cards.length}'),
                IconButton.filledTonal(
                  tooltip: 'Next card',
                  onPressed: at == recap.cards.length - 1 ? null : () => _go(at + 1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
                TextButton.icon(
                  onPressed: () => unawaited(_share()),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('Save picture'),
                ),
                if (card.songKeys.isNotEmpty) ...[
                  FilledButton(onPressed: () => unawaited(_songs(card, play: true)), child: const Text('Play them')),
                  TextButton(onPressed: () => unawaited(_songs(card, play: false)), child: const Text('Add to playlist')),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(_at + 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(_at - 1),
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: Focus(
        autofocus: true,
        child: Theme(
          data: base.copyWith(colorScheme: scheme),
          child: Scaffold(
            backgroundColor: scheme.surface,
            appBar: AppBar(
              backgroundColor: scheme.surface,
              leading: IconButton(tooltip: 'Close', onPressed: _close, icon: const Icon(Icons.close_rounded)),
              title: Text('$what recap'),
              actions: [
                IconButton(
                  tooltip: _sound ? 'Sound off' : 'Sound on',
                  onPressed: _toggleSound,
                  icon: Icon(_sound ? Icons.volume_up_rounded : Icons.volume_off_rounded),
                ),
                const SizedBox(width: 8),
              ],
            ),
            body: SafeArea(child: body),
          ),
        ),
      ),
    );
  }
}

/// One card in the pack's ground, type and shapes.
class _Card extends StatelessWidget {
  const _Card({required this.card, required this.recap, required this.look, required this.what});

  final RecapCard card;
  final Recap recap;
  final RecapLook look;
  final String what;

  /// The cards about one song, artist or album carry a cover.
  static const _covered = {'topSong', 'topArtist', 'topAlbum', 'comeback', 'mostReplayedDay', 'householdDeepCut'};

  @override
  Widget build(BuildContext context) {
    final ground = look.ground(RecapLook.groundFor(card.id, card.layout));
    final words = card.title.toUpperCase();
    final label = [what, card.title, if (recap.soFar) 'So far'].join(' · ');
    final headline = card.headline;
    final size = headline == null
        ? 40.0
        : headline.length <= 6
            ? 76.0
            : headline.length <= 18
                ? 48.0
                : headline.length <= 40
                    ? 34.0
                    : 26.0;
    Widget lines = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, line) in card.lines.take(6).indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            // Editorial rules its lists with hairlines.
            decoration: look.pack == RecapPack.editorial && i > 0
                ? BoxDecoration(border: Border(top: BorderSide(color: ground.text.withValues(alpha: 0.28))))
                : null,
            child: Text(line, style: look.body(ground, 14)),
          ),
      ],
    );
    // A frosted cream card in Bloom, a lens in Glass.
    if (card.lines.isNotEmpty && (look.pack == RecapPack.bloom || look.pack == RecapPack.glass)) {
      final glass = look.pack == RecapPack.glass;
      lines = Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: glass ? Colors.white.withValues(alpha: RecapLook.lensWhite) : ground.top.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(24),
          border: glass ? Border.all(color: Colors.white.withValues(alpha: 0.38)) : null,
        ),
        child: lines,
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480, minHeight: 560, minWidth: 320),
      child: ClipRRect(
        key: Key('recap-${card.id}'),
        borderRadius: BorderRadius.circular(28),
        child: RecapGround(
          look: look,
          beat: card.id,
          layout: card.layout,
          seed: card.seed,
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  label: label,
                  excludeSemantics: true,
                  child: Text(
                    look.capitals ? '${what.toUpperCase()} · $words' : label,
                    style: look.label(ground),
                  ),
                ),
                const SizedBox(height: 24),
                if (_covered.contains(card.id)) ...[
                  Align(
                    alignment: look.pack == RecapPack.editorial ? Alignment.centerLeft : Alignment.center,
                    child: RecapCover(look: look, ground: ground, motif: card.seed.abs() % 4),
                  ),
                  const SizedBox(height: 20),
                ],
                if (headline != null) Text(headline, style: look.display(ground, size)),
                const SizedBox(height: 16),
                Text(card.text, style: look.body(ground, 17)),
                const SizedBox(height: 16),
                lines,
                for (final chart in card.charts) ...[
                  const SizedBox(height: 16),
                  RecapBars(chart: chart, look: look, ground: ground),
                ],
                const SizedBox(height: 24),
                if (card.counts.isNotEmpty) Text(card.counts.take(3).join('\n'), style: look.body(ground, 12)),
                if (card.rule.isNotEmpty) Text(card.rule, style: look.body(ground, 12)),
                if (recap.counted case final counted?) Text(counted, style: look.body(ground, 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
