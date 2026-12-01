import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'material.dart';

/// A question with Cancel apart from the button that does it. True to go on.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String line,
  required String yes,
  bool destructive = false,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: SizedBox(width: 400, child: Text(line, style: EncoreType.of(context).body)),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(autofocus: destructive, onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            autofocus: !destructive,
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError)
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(yes),
          ),
        ],
      );
    },
  );
  return answer ?? false;
}

/// A name, with `start` selected so typing replaces it. Null when cancelled or empty.
Future<String?> askName(BuildContext context, {required String title, required String start, required String yes}) {
  return showDialog<String>(context: context, builder: (context) => _NameDialog(title: title, start: start, yes: yes));
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.start, required this.yes});

  final String title;
  final String start;
  final String yes;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.start)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.start.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: TextField(
          key: const Key('name-field'),
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Playlist name'),
          onSubmitted: (_) => _done(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _done, child: Text(widget.yes)),
      ],
    );
  }
}

// ------------------------------------------------------------ add to playlist

/// Add to playlist: a tap saves at once, the ticks say where the songs are, and
/// another tap takes them out. Several can be ticked, and a new one made.
Future<void> showAddToPlaylist(BuildContext context, List<Song> songs) =>
    showDialog<void>(context: context, builder: (context) => _AddToPlaylist(songs: songs));

class _AddToPlaylist extends ConsumerStatefulWidget {
  const _AddToPlaylist({required this.songs});

  final List<Song> songs;

  @override
  ConsumerState<_AddToPlaylist> createState() => _AddToPlaylistState();
}

class _AddToPlaylistState extends ConsumerState<_AddToPlaylist> {
  final _find = TextEditingController();
  final _name = TextEditingController();
  bool _naming = false;

  /// The recent playlists as the dialog opened, so rows don't jump while it is used.
  late final List<int> _recent = ref.read(actionsProvider).recentPlaylists();

  @override
  void dispose() {
    _find.dispose();
    _name.dispose();
    super.dispose();
  }

  Int64List get _ids => Int64List.fromList([for (final s in widget.songs) s.id]);

  Future<void> _toggle(PlaylistSummary p, bool there) async {
    final actions = ref.read(actionsProvider);
    if (!there) {
      await actions.drop(context, DropPlace.playlist(p.id, p.name), widget.songs);
      return;
    }
    final List<PlaylistEntry> entries;
    try {
      entries = ref.read(coreProvider).playlist(playlistId: p.id).entries;
    } on ApiError {
      return;
    }
    // The same song, here or as another server has it.
    final ids = {for (final s in widget.songs) s.id};
    final names = {for (final s in widget.songs) '${s.title}\n${s.artist}'.toLowerCase()};
    final positions = [
      for (final e in entries)
        if (e.song case final s? when ids.contains(s.id) || names.contains('${s.title}\n${s.artist}'.toLowerCase()))
          e.position,
    ];
    if (positions.isNotEmpty) actions.removeFromPlaylist(p.id, positions, p.name);
  }

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (ref.read(actionsProvider).createPlaylist(name, widget.songs) == null) return;
    setState(() {
      _naming = false;
      _name.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final core = ref.watch(coreProvider);
    ref.watch(playlistsProvider);
    var all = const <PlaylistSummary>[];
    try {
      all = core.playlists(offset: 0, limit: 500);
    } on ApiError {
      all = const [];
    }
    final wanted = _find.text.trim().toLowerCase();
    final recent = wanted.isEmpty ? [for (final id in _recent) ...all.where((p) => p.id == id)] : <PlaylistSummary>[];
    final rest = [
      for (final p in all)
        if (!recent.contains(p) && p.name.toLowerCase().contains(wanted)) p,
    ];

    Widget row(PlaylistSummary p) {
      DropPreview? preview;
      try {
        preview = core.dropPreview(target: DropPlace.playlist(p.id, p.name).target, songIds: _ids);
      } on ApiError {
        preview = null;
      }
      final already = preview?.alreadyThere ?? 0;
      final there = already >= widget.songs.length;
      final refused = preview?.refusal != null && !there;
      return ListTile(
        key: ValueKey('add-${p.id}'),
        enabled: !refused,
        leading: Artwork(of: ArtworkOf.playlist, id: p.id, size: 40, radius: 8),
        title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.listRowTitle),
        subtitle: Text(
          refused
              ? preview?.refusalReason ?? "Songs can't be added here"
              : there
                  ? widget.songs.length > 1
                      ? 'All $already already here'
                      : 'Added'
                  : already > 0
                      ? '$already of ${widget.songs.length} already here'
                      : songsCount(p.songCount),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: type.caption,
        ),
        trailing: Icon(
          there ? Icons.check_circle_rounded : Icons.circle_outlined,
          color: there ? scheme.primary : scheme.outline,
          semanticLabel: there ? 'Added' : 'Not added',
        ),
        onTap: refused ? null : () => _toggle(p, there),
      );
    }

    Widget label(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(text, style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
        );

    return AlertDialog(
      key: const Key('add-to-playlist'),
      title: Text(
        widget.songs.length == 1 ? 'Add “${widget.songs.first.title}”' : 'Add ${widget.songs.length} songs',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: type.sectionHeader.copyWith(fontSize: 22),
      ),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            TextField(
              controller: _find,
              decoration: const InputDecoration(hintText: 'Find a playlist', prefixIcon: Icon(Icons.search_rounded)),
              onChanged: (_) => setState(() {}),
            ),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  children: [
                    if (_naming)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const Key('new-playlist-name'),
                                controller: _name,
                                autofocus: true,
                                decoration: const InputDecoration(labelText: 'Playlist name'),
                                onSubmitted: (_) => _create(),
                              ),
                            ),
                            IconButton(tooltip: 'Create playlist', onPressed: _create, icon: const Icon(Icons.check_rounded)),
                          ],
                        ),
                      )
                    else
                      ListTile(
                        leading: const Icon(Icons.add_rounded),
                        title: Text('New playlist', style: type.listRowTitle),
                        onTap: () => setState(() => _naming = true),
                      ),
                    if (recent.isNotEmpty) ...[label('Recent'), ...recent.map(row)],
                    if (rest.isNotEmpty) ...[
                      label(wanted.isEmpty ? 'All playlists' : 'Playlists'),
                      ...rest.map(row),
                    ] else if (wanted.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('No playlist called “${_find.text.trim()}”', style: type.body),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
    );
  }
}

// ------------------------------------------------------------ smart picks

/// A reason in words, from its kind and fields (CORE-API "Smart picks").
String reasonWords(PickReason r) => switch (r.kind) {
      ReasonKind.finishedOften => r.count != null && r.of != null
          ? 'You finished it ${r.count} of ${r.of} times'
          : 'You usually play it to the end',
      ReasonKind.playedTogether =>
        r.song == null ? 'You often play these together' : 'You often play it with “${r.song!.title}”',
      ReasonKind.timeOfDay => r.timeOfDay == null
          ? 'You play it at this time of day'
          : 'You play it in the ${r.timeOfDay!.name.toLowerCase()}',
      ReasonKind.youLikedIt => 'You liked it',
      ReasonKind.rediscover =>
        r.days == null ? 'Something you loved a while ago' : "You loved it and haven't played it in ${r.days} days",
      ReasonKind.sameArtist => r.artist == null ? 'More from this artist' : 'More from ${r.artist}',
      ReasonKind.sameGenre => r.genre == null ? 'Like other songs you play' : 'Like the other ${r.genre} you play',
      ReasonKind.playedElsewhere => 'You played it on another device',
      ReasonKind.newToYou => 'New to you',
      ReasonKind.recentlyAdded => 'Recently added to your library',
    };

/// Board 38: why the app picked a song, and what to do about it.
Future<void> showWhyThisSong(BuildContext context, Song song) =>
    showDialog<void>(context: context, builder: (context) => _WhyThisSong(song: song));

class _WhyThisSong extends ConsumerWidget {
  const _WhyThisSong({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final actions = ref.watch(actionsProvider);
    WhyThisSong? why;
    String? problem;
    try {
      why = ref.watch(coreProvider).whyThisSong(songId: song.id);
    } on ApiError catch (e) {
      problem = e.message;
    }
    void close() => Navigator.of(context).pop();
    return AlertDialog(
      key: const Key('why-this-song'),
      title: const Text('Why this song'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${song.title} · ${song.artist}', style: type.body.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              if (problem != null)
                Text(problem, style: type.body.copyWith(color: scheme.error))
              else if (why == null || why.reasons.isEmpty)
                Text("It fits what you've been playing.", style: type.listRowTitle)
              else
                for (final r in why.reasons)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(reasonWords(r), style: type.listRowTitle),
                  ),
              if (why != null && why.soundsLike.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Sounds like', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
                for (final s in why.soundsLike)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Artwork(of: ArtworkOf.song, id: s.id, size: 40, radius: 8),
                    title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: s.albumId == null
                        ? null
                        : () {
                            final router = GoRouter.of(context);
                            close();
                            router.push('/album/${s.albumId}');
                          },
                  ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () {
                      if (actions.feedback(song, more: true)) close();
                    },
                    icon: const Icon(Icons.thumb_up_outlined),
                    label: const Text('More like this'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      if (actions.feedback(song, more: false)) close();
                    },
                    icon: const Icon(Icons.thumb_down_outlined),
                    label: const Text('Fewer like this'),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final host = Navigator.of(context, rootNavigator: true).context;
                      close();
                      await showNotInterested(host, song);
                    },
                    icon: const Icon(Icons.block_rounded),
                    label: const Text('Not interested'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: close, child: const Text('Close'))],
    );
  }
}

/// Not interested: this song or its whole artist, and why.
Future<void> showNotInterested(BuildContext context, Song song) =>
    showDialog<void>(context: context, builder: (context) => _NotInterested(song: song));

class _NotInterested extends ConsumerStatefulWidget {
  const _NotInterested({required this.song});

  final Song song;

  @override
  ConsumerState<_NotInterested> createState() => _NotInterestedState();
}

class _NotInterestedState extends ConsumerState<_NotInterested> {
  bool _artist = false;

  static const _reasons = [
    (NotInterestedReason.notMyTaste, 'Not my taste'),
    (NotInterestedReason.heardTooMuch, 'Heard it too much'),
    (NotInterestedReason.wrongMoment, 'Not right now'),
  ];

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const Key('not-interested'),
      title: const Text('Not interested'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ChoiceGroup<bool>(
                options: const [(false, 'This song'), (true, 'This artist')],
                selected: _artist,
                onSelect: (v) => setState(() => _artist = v),
              ),
              const SizedBox(height: 8),
              Text(
                _artist ? widget.song.artist : '${widget.song.title} · ${widget.song.artist}',
                style: type.body.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              for (final (reason, words) in _reasons)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(words, style: type.listRowTitle),
                  onTap: () {
                    ref.read(actionsProvider).notInterested(widget.song, reason, wholeArtist: _artist);
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel'))],
    );
  }
}
