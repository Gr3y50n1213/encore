import 'package:encore_core/encore_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'downloads_page.dart' show DownloadBadge;
import 'drag.dart';
import 'material.dart';
import 'menus.dart';

/// A song as a list shows it: `key` tells rows apart (the song's ID, or its place in
/// a playlist, which may hold a song twice).
class ListedSong {
  const ListedSong(this.key, this.song, {this.position});

  final int key;
  final Song song;

  /// Its place in the playlist.
  final int? position;
}

/// The selected rows (board 43, item 2): Ctrl toggles one, Shift extends a range,
/// Ctrl+A takes all in view, up to 500.
class SongSelection extends ChangeNotifier {
  static const most = 500;

  final Set<int> keys = {};
  int? _anchor;

  bool has(int key) => keys.contains(key);

  void click(int key, List<int> order, {bool toggle = false, bool range = false}) {
    final from = _anchor == null ? -1 : order.indexOf(_anchor!);
    final to = order.indexOf(key);
    if (range && from >= 0 && to >= 0) {
      if (!toggle) keys.clear();
      final step = to >= from ? 1 : -1;
      for (var i = from; keys.length < most; i += step) {
        keys.add(order[i]);
        if (i == to) break;
      }
    } else if (toggle) {
      if (!keys.remove(key) && keys.length < most) keys.add(key);
      _anchor = key;
    } else {
      keys
        ..clear()
        ..add(key);
      _anchor = key;
    }
    notifyListeners();
  }

  void all(List<int> order) {
    keys
      ..clear()
      ..addAll(order.take(most));
    notifyListeners();
  }

  void clear() {
    if (keys.isEmpty) return;
    keys.clear();
    _anchor = null;
    notifyListeners();
  }
}

class _Scope extends InheritedWidget {
  const _Scope({required this.state, required super.child});

  final _SongListScopeState state;

  @override
  bool updateShouldNotify(_Scope old) => true;
}

/// Gives the rows inside it a selection, the keyboard's keys for it, and their place
/// in a playlist.
class SongListScope extends ConsumerStatefulWidget {
  const SongListScope({required this.rows, required this.child, this.playlist, super.key});

  /// The rows in the order shown.
  final List<ListedSong> Function() rows;

  /// The playlist shown, when its rows can be moved and removed.
  final PlaylistSummary? playlist;
  final Widget child;

  @override
  ConsumerState<SongListScope> createState() => _SongListScopeState();
}

class _SongListScopeState extends ConsumerState<SongListScope> {
  final selection = SongSelection();
  final focus = FocusNode(debugLabel: 'song list', skipTraversal: true);

  @override
  void didUpdateWidget(SongListScope old) {
    super.didUpdateWidget(old);
    // A playlist's places move with every edit.
    if (old.playlist != null || widget.playlist != null) {
      final keys = {for (final r in widget.rows()) r.key};
      if (selection.keys.any((k) => !keys.contains(k)) || old.playlist != widget.playlist) selection.clear();
    }
  }

  @override
  void dispose() {
    selection.dispose();
    focus.dispose();
    super.dispose();
  }

  List<int> get order => [for (final r in widget.rows()) r.key];

  /// The row's selection when it is part of it, else the row alone.
  List<ListedSong> with_(ListedSong row) =>
      selection.has(row.key) ? [for (final r in widget.rows()) if (selection.has(r.key)) r] : [row];

  void removeSelected() {
    final list = widget.playlist;
    if (list == null) return;
    final positions = [for (final r in widget.rows()) if (selection.has(r.key)) ?r.position];
    if (positions.isEmpty) return;
    selection.clear();
    ref.read(actionsProvider).removeFromPlaylist(list.id, positions, list.name);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (HardwareKeyboard.instance.isControlPressed && key == LogicalKeyboardKey.keyA) {
      selection.all(order);
      return KeyEventResult.handled;
    }
    if (selection.keys.isEmpty) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape && !ref.read(draggingProvider).active) {
      selection.clear();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && widget.playlist != null) {
      removeSelected();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focus,
      onKeyEvent: _onKey,
      child: _Scope(state: this, child: widget.child),
    );
  }
}

/// A song row's behaviour, whatever it looks like: selection, the menu, dragging, and
/// a playlist's reordering.
class _SongBehaviour extends ConsumerStatefulWidget {
  const _SongBehaviour({
    required this.row,
    required this.onPlay,
    required this.builder,
    this.clickSelects = false,
    this.place = const SongPlace(),
  });

  final ListedSong row;
  final VoidCallback onPlay;

  /// A desktop table (board 30, item 3): a click selects, a double click or Enter
  /// plays. Else a click plays.
  final bool clickSelects;
  final SongPlace place;
  final Widget Function(BuildContext context, bool selected, VoidCallback onTap, MenuBuilder menu) builder;

  @override
  ConsumerState<_SongBehaviour> createState() => _SongBehaviourState();
}

class _SongBehaviourState extends ConsumerState<_SongBehaviour> {
  static const _double = Duration(milliseconds: 500);
  DateTime? _clicked;

  void _tap(_SongListScopeState? scope) {
    if (scope == null) {
      widget.onPlay();
      return;
    }
    final keys = HardwareKeyboard.instance;
    final toggle = keys.isControlPressed;
    final range = keys.isShiftPressed;
    scope.focus.requestFocus();
    if (toggle || range) {
      scope.selection.click(widget.row.key, scope.order, toggle: toggle, range: range);
      _clicked = null;
      return;
    }
    if (!widget.clickSelects) {
      scope.selection.clear();
      widget.onPlay();
      return;
    }
    final now = DateTime.now();
    final again = _clicked != null && now.difference(_clicked!) < _double;
    _clicked = again ? null : now;
    scope.selection.click(widget.row.key, scope.order);
    if (again) widget.onPlay();
  }

  List<MenuAction> _menu(BuildContext context, _SongListScopeState? scope) {
    final rows = scope?.with_(widget.row) ?? [widget.row];
    final list = scope?.widget.playlist;
    final actions = ref.read(actionsProvider);
    final positions = [for (final r in rows) ?r.position];
    final count = scope?.order.length ?? 0;
    final extras = <MenuAction>[
      if (list != null && positions.length == 1 && positions.single > 0)
        MenuAction('Move up', () => actions.moveInPlaylist(list.id, positions.single, positions.single - 1)),
      if (list != null && positions.length == 1 && positions.single < count - 1)
        MenuAction('Move down', () => actions.moveInPlaylist(list.id, positions.single, positions.single + 1)),
      if (list != null && positions.isNotEmpty)
        MenuAction('Remove from playlist', () => actions.removeFromPlaylist(list.id, positions, list.name)),
    ];
    return songActions(
      context,
      ref,
      [for (final r in rows) r.song],
      place: SongPlace(
        albumId: widget.place.albumId,
        artist: widget.place.artist,
        chosenByApp: widget.place.chosenByApp,
        mixId: widget.place.mixId,
        extras: [...widget.place.extras, ...extras],
      ),
    );
  }

  DragLoad _load(_SongListScopeState? scope) {
    final rows = scope?.with_(widget.row) ?? [widget.row];
    final song = widget.row.song;
    return DragLoad(
      songs: () => [for (final r in rows) r.song],
      label: rows.length == 1 ? song.title : songsWords(rows.length),
      art: (of: ArtworkOf.song, id: song.id),
      fromPlaylist: scope?.widget.playlist?.id,
      positions: [for (final r in rows) r.position ?? r.key],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_Scope>()?.state;
    Widget row(bool selected) {
      List<MenuAction> menu(BuildContext context) => _menu(context, scope);
      return DragSource(
        load: () => _load(scope),
        child: ContextMenuRegion(
          actions: menu,
          onEnter: widget.onPlay,
          child: widget.builder(context, selected, () => _tap(scope), menu),
        ),
      );
    }

    if (scope == null) return row(false);
    Widget child = ListenableBuilder(
      listenable: scope.selection,
      builder: (context, _) => row(scope.selection.has(widget.row.key)),
    );
    final list = scope.widget.playlist;
    final position = widget.row.position;
    if (list != null && position != null) {
      final actions = ref.read(actionsProvider);
      child = InsertZone(
        index: position,
        tip: (load, line) => load.fromPlaylist == list.id ? 'Move here' : 'Add to ${list.name} here',
        onDrop: (load, line) {
          if (load.fromPlaylist == list.id) {
            // Inside the same playlist it reorders.
            actions.moveRows(list.id, load.positions, line);
          } else {
            actions.drop(
              Navigator.of(context, rootNavigator: true).context,
              DropPlace.playlist(list.id, list.name),
              load.read,
              position: line,
              moveFrom: Dragging.moving && load.fromPlaylist != null
                  ? (playlistId: load.fromPlaylist!, positions: load.positions)
                  : null,
            );
          }
        },
        child: child,
      );
    }
    return child;
  }
}

/// A song in a list: its cover (or track number on an album), title, artist, time.
class SongRow extends StatelessWidget {
  const SongRow({
    required this.song,
    required this.onTap,
    this.playing = false,
    this.number,
    this.subtitle,
    this.row,
    this.place = const SongPlace(),
    super.key,
  });

  final Song song;
  final VoidCallback onTap;
  final bool playing;
  final int? number;
  final String? subtitle;

  /// The row's key and place, in a list with a selection.
  final ListedSong? row;
  final SongPlace place;

  @override
  Widget build(BuildContext context) {
    return _SongBehaviour(
      row: row ?? ListedSong(song.id, song),
      onPlay: onTap,
      place: place,
      builder: (context, selected, tap, menu) {
        final type = EncoreType.of(context);
        final scheme = Theme.of(context).colorScheme;
        return EncoreRow(
          title: song.title,
          subtitle: subtitle ?? song.artist,
          selected: playing || selected,
          onTap: tap,
          leading: number != null
              ? SizedBox(
                  width: 32,
                  child: playing
                      ? Icon(Icons.graphic_eq_rounded, color: scheme.primary, size: 20)
                      : Text('$number', textAlign: TextAlign.center, style: type.body.copyWith(color: scheme.onSurfaceVariant)),
                )
              : Artwork(of: ArtworkOf.song, id: song.id, size: 48, radius: 8),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DownloadBadge(songId: song.id),
              Text(formatTime(song.durationMs), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
              MoreButton(tooltip: 'More for ${song.title}', actions: menu),
            ],
          ),
        );
      },
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    required this.song,
    required this.number,
    required this.playing,
    required this.selected,
    required this.onTap,
    required this.menu,
  });

  final Song song;
  final int number;
  final bool playing;
  final bool selected;
  final VoidCallback onTap;
  final MenuBuilder menu;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tonal = playing || selected;
    final on = tonal ? scheme.onSecondaryContainer : scheme.onSurface;
    final soft = tonal ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1),
      child: Semantics(
        selected: selected,
        child: Material(
          color: selected
              ? scheme.secondaryContainer
              : playing
                  ? scheme.secondaryContainer.withValues(alpha: 0.6)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 0, 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    child: playing
                        ? Icon(Icons.graphic_eq_rounded, size: 18, color: scheme.primary)
                        : Text('$number', style: type.body.copyWith(color: soft)),
                  ),
                  Expanded(flex: 4, child: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.songRowTitle.copyWith(color: on))),
                  Expanded(flex: 3, child: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.body.copyWith(color: soft))),
                  DownloadBadge(songId: song.id),
                  SizedBox(width: 56, child: Text(formatTime(song.durationMs), textAlign: TextAlign.end, style: type.body.copyWith(color: soft))),
                  MoreButton(tooltip: 'More for ${song.title}', actions: menu),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A song list for a page: a table on wide windows (number, title, artist, time) and
/// rows on narrow ones (board 30, item 3).
class SongList extends ConsumerWidget {
  const SongList({
    required this.rows,
    required this.onPlay,
    this.numbered = true,
    this.discs = false,
    this.playlist,
    this.place = const SongPlace(),
    this.missing = const {},
    super.key,
  });

  final List<ListedSong> rows;

  /// Plays the list from the row at this index of `rows`.
  final void Function(int index) onPlay;
  final bool numbered;
  final bool discs;
  final PlaylistSummary? playlist;
  final SongPlace place;

  /// Rows to draw between the songs, before the song at that playlist place:
  /// entries whose song left the library.
  final Map<int, Widget> missing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final wide = SizeClass.of(context) != SizeClass.compact;
    final manyDiscs = discs && rows.map((r) => r.song.discNumber ?? 1).toSet().length > 1;
    return SongListScope(
      rows: () => rows,
      playlist: playlist,
      child: PlayerSelect<int?>(
        player: player,
        select: (state) => state.current?.song.id,
        builder: (context, playingId) {
          final children = <Widget>[];
          if (wide) {
            children.add(Padding(
              padding: const EdgeInsets.fromLTRB(32, 8, 16, 4),
              child: DefaultTextStyle(
                style: type.tableHeader.copyWith(color: scheme.onSurfaceVariant),
                child: const Row(
                  children: [
                    SizedBox(width: 40, child: Text('#')),
                    Expanded(flex: 4, child: Text('Title')),
                    Expanded(flex: 3, child: Text('Artist')),
                    SizedBox(width: 56, child: Text('Time', textAlign: TextAlign.end)),
                    SizedBox(width: 48),
                  ],
                ),
              ),
            ));
          }
          int? disc;
          final gaps = missing.keys.toList()..sort();
          var gap = 0;
          for (var i = 0; i < rows.length; i++) {
            final row = rows[i];
            final s = row.song;
            while (gap < gaps.length && gaps[gap] < (row.position ?? i)) {
              children.add(missing[gaps[gap++]]!);
            }
            if (manyDiscs && s.discNumber != disc) {
              disc = s.discNumber;
              children.add(Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Semantics(header: true, child: Text('Disc ${disc ?? 1}', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant))),
              ));
            }
            final playing = playingId == s.id;
            final number = numbered ? (s.trackNumber ?? i + 1) : i + 1;
            children.add(KeyedSubtree(
              key: ValueKey('song-${row.key}'),
              child: wide
                  ? _SongBehaviour(
                      row: row,
                      onPlay: () => onPlay(i),
                      clickSelects: true,
                      place: place,
                      builder: (context, selected, tap, menu) => _TableRow(
                        song: s,
                        number: number,
                        playing: playing,
                        selected: selected,
                        onTap: tap,
                        menu: menu,
                      ),
                    )
                  : SongRow(
                      song: s,
                      row: row,
                      place: place,
                      number: numbered ? number : null,
                      playing: playing,
                      onTap: () => onPlay(i),
                    ),
            ));
          }
          while (gap < gaps.length) {
            children.add(missing[gaps[gap++]]!);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
        },
      ),
    );
  }
}
