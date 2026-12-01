import 'package:encore_core/encore_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'box_select.dart';
import 'components.dart';
import 'downloads_page.dart' show DownloadBadge;
import 'drag.dart';
import 'material.dart';
import 'menus.dart';
import 'new_rows.dart';
import 'press.dart';
import 'toast.dart';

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

  /// The rows a selection box crosses.
  void set(Iterable<int> chosen) {
    final next = chosen.take(most).toSet();
    if (next.length == keys.length && next.containsAll(keys)) return;
    keys
      ..clear()
      ..addAll(next);
    _anchor = next.firstOrNull;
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
  const SongListScope({required this.rows, required this.child, this.playlist, this.reorder = true, super.key});

  /// The rows in the order shown.
  final List<ListedSong> Function() rows;

  /// The playlist shown, when its rows can be moved and removed.
  final PlaylistSummary? playlist;

  /// The rows show in the playlist's own order, so they can be moved in it.
  final bool reorder;

  /// May be a sliver: nothing here puts a box around it.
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
      includeSemantics: false,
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
  int _refused = 0;

  /// Plays the song; when the core refuses, the row shakes and a line says why.
  void _play() {
    final player = ref.read(playerProvider);
    final before = player.refusals;
    widget.onPlay();
    if (!mounted || player.refusals == before) return;
    setState(() => _refused++);
    final why = player.state.value.problem;
    if (why != null) ref.read(toastProvider).show(why);
  }

  void _tap(_SongListScopeState? scope) {
    if (scope == null) {
      _play();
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
      _play();
      return;
    }
    final now = DateTime.now();
    final again = _clicked != null && now.difference(_clicked!) < _double;
    _clicked = again ? null : now;
    scope.selection.click(widget.row.key, scope.order);
    if (again) _play();
  }

  List<MenuAction> _menu(BuildContext context, _SongListScopeState? scope) {
    final rows = scope?.with_(widget.row) ?? [widget.row];
    final list = scope?.widget.playlist;
    final actions = ref.read(actionsProvider);
    final positions = [for (final r in rows) ?r.position];
    final count = scope?.order.length ?? 0;
    final reorder = scope?.widget.reorder ?? false;
    final extras = <MenuAction>[
      if (reorder && list != null && positions.length == 1 && positions.single > 0)
        MenuAction('Move up', () => actions.moveInPlaylist(list.id, positions.single, positions.single - 1)),
      if (reorder && list != null && positions.length == 1 && positions.single < count - 1)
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
      subtitle: song.artist,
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
        row: true,
        load: () => _load(scope),
        child: ContextMenuRegion(
          actions: menu,
          onEnter: _play,
          child: Shake(refusals: _refused, child: widget.builder(context, selected, () => _tap(scope), menu)),
        ),
      );
    }

    if (scope == null) return row(false);
    Widget child = BoxRow(
      rowKey: widget.row.key,
      selection: scope.selection,
      focus: scope.focus,
      gutter: widget.clickSelects ? _gutter : 8,
      child: ListenableBuilder(
        listenable: scope.selection,
        builder: (context, _) => row(scope.selection.has(widget.row.key)),
      ),
    );
    final list = scope.widget.playlist;
    final position = widget.row.position;
    if (list != null) child = FlashRow(place: NewRows.playlist(list.id), songId: widget.row.song.id, child: child);
    if (list != null && position != null && scope.widget.reorder && GapList.maybeOf(context) != null) {
      child = _playlistSlot(ref, list, position, child);
    }
    return child;
  }
}

/// A playlist's row, or the room under its last (`tail`): rows move along it, and
/// songs from elsewhere go between them.
Widget _playlistSlot(WidgetRef ref, PlaylistSummary list, int position, Widget child, {bool tail = false}) {
  return Builder(builder: (context) {
    final actions = ref.read(actionsProvider);
    String tip(DragLoad load, int line, int? after) => load.fromPlaylist == list.id ? '' : 'Add to ${list.name} here';
    void drop(DragLoad load, int line) {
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
    }

    return tail
        ? GapTail(index: position, tip: tip, onDrop: drop)
        : GapSlot(index: position, tip: tip, onDrop: drop, child: child);
  });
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

/// The table's columns. The core gives no play counts per song, so board 30's Plays
/// column is not among them.
enum SongColumn { number, title, artist, album, time }

/// How a list is sorted.
typedef SongSorting = ({SongColumn column, bool ascending});

/// `rows` in the order asked for; equal ones keep the order they had.
List<ListedSong> sortedSongs(List<ListedSong> rows, SongSorting? sorting) {
  if (sorting == null) return rows;
  final column = sorting.column;
  int compare(Song a, Song b) => switch (column) {
        SongColumn.number => 0,
        SongColumn.title => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        SongColumn.artist => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
        SongColumn.album => (a.albumTitle ?? '').toLowerCase().compareTo((b.albumTitle ?? '').toLowerCase()),
        SongColumn.time => a.durationMs.compareTo(b.durationMs),
      };
  final order = [for (var i = 0; i < rows.length; i++) i];
  order.sort((a, b) {
    var by = compare(rows[a].song, rows[b].song);
    if (!sorting.ascending) by = -by;
    return by != 0 ? by : a.compareTo(b);
  });
  return [for (final i in order) rows[i]];
}

/// The widths of the title, artist and album columns, kept on this computer.
class ColumnShares extends Notifier<List<double>> {
  static const _least = 80.0;

  @override
  List<double> build() => ref.watch(preferencesProvider).columnShares;

  /// The border after column `left` (0 title, 1 artist) dragged `by` pixels, where
  /// the shown columns have `width` pixels together.
  void drag(int left, double by, double width, {required bool album}) {
    final shown = album ? 3 : 2;
    final total = state.take(shown).fold(0.0, (a, b) => a + b);
    if (width <= 0 || total <= 0 || left + 1 >= shown) return;
    final least = _least / width * total;
    final pair = state[left] + state[left + 1];
    if (pair < 2 * least) return;
    final first = (state[left] + by / width * total).clamp(least, pair - least).toDouble();
    final next = [...state];
    next[left] = first;
    next[left + 1] = pair - first;
    state = next;
  }

  void keep() => ref.read(preferencesProvider).columnShares = state;
}

final columnSharesProvider = NotifierProvider<ColumnShares, List<double>>(ColumnShares.new);

int _flex(double share) => (share * 1000).round().clamp(1, 100000);

/// The table's fixed widths: the gutter a selection box starts in, the number, the
/// download mark, the time and the menu.
const _gutter = 24.0;
const _inset = 16.0;
const _numberWidth = 40.0;
const _markWidth = 28.0;
const _timeWidth = 56.0;
const _menuWidth = 48.0;

/// The album column shows where the page has room for it.
bool _showsAlbum(BuildContext context) => SizeClass.of(context).hasExpandedRail;

/// A click sorts by the column and shows an arrow; the borders between title, artist
/// and album drag to size them (board 30, item 3).
class _TableHeader extends ConsumerWidget {
  const _TableHeader({required this.sorting, required this.sortable, required this.onSort});

  final SongSorting? sorting;
  final Set<SongColumn> sortable;
  final void Function(SongColumn column) onSort;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final shares = ref.watch(columnSharesProvider);
    final album = _showsAlbum(context);
    Widget cell(SongColumn column, String label, {TextAlign align = TextAlign.start}) {
      final by = sorting?.column == column ? sorting : null;
      final can = sortable.contains(column);
      final text = Text(
        by == null ? label : '$label ${by.ascending ? '▲' : '▼'}',
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: type.tableHeader.copyWith(color: by == null ? scheme.onSurfaceVariant : scheme.primary),
      );
      return Semantics(
        button: can,
        label: can ? 'Sort by $label' : null,
        child: InkWell(
          key: Key('sort-${column.name}'),
          borderRadius: BorderRadius.circular(6),
          onTap: can ? () => onSort(column) : null,
          child: SizedBox(
            height: 32,
            child: Align(
              alignment: align == TextAlign.end ? Alignment.centerRight : Alignment.centerLeft,
              child: text,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(_gutter + _inset, 8, _gutter, 4),
      child: LayoutBuilder(builder: (context, box) {
        final flexible = box.maxWidth - _numberWidth - _markWidth - _timeWidth - _menuWidth;
        Widget sized(int left, Widget child) => Stack(
              clipBehavior: Clip.none,
              children: [
                SizedBox(width: double.infinity, child: child),
                // Inside the cell: what lies outside it can't be clicked.
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      key: Key('resize-$left'),
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) =>
                          ref.read(columnSharesProvider.notifier).drag(left, d.delta.dx, flexible, album: album),
                      onHorizontalDragEnd: (_) => ref.read(columnSharesProvider.notifier).keep(),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(width: 1, height: 16, color: scheme.outlineVariant),
                      ),
                    ),
                  ),
                ),
              ],
            );
        return Row(
          children: [
            SizedBox(width: _numberWidth, child: cell(SongColumn.number, '#')),
            Expanded(flex: _flex(shares[0]), child: sized(0, cell(SongColumn.title, 'Title'))),
            Expanded(
              flex: _flex(shares[1]),
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: album ? sized(1, cell(SongColumn.artist, 'Artist')) : cell(SongColumn.artist, 'Artist'),
              ),
            ),
            if (album)
              Expanded(
                flex: _flex(shares[2]),
                child: Padding(padding: const EdgeInsets.only(left: 8), child: cell(SongColumn.album, 'Album')),
              ),
            const SizedBox(width: _markWidth),
            SizedBox(width: _timeWidth, child: cell(SongColumn.time, 'Time', align: TextAlign.end)),
            const SizedBox(width: _menuWidth),
          ],
        );
      }),
    );
  }
}

class _TableRow extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final shares = ref.watch(columnSharesProvider);
    final tonal = playing || selected;
    final on = tonal ? scheme.onSecondaryContainer : scheme.onSurface;
    final soft = tonal ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    Widget words(String text, TextStyle style) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _gutter, vertical: 1),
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
              padding: const EdgeInsets.fromLTRB(_inset, 2, 0, 2),
              child: Row(
                children: [
                  SizedBox(
                    width: _numberWidth,
                    child: playing
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: Icon(Icons.graphic_eq_rounded, size: 18, color: scheme.primary),
                          )
                        : Text('$number', maxLines: 1, softWrap: false, style: type.body.copyWith(color: soft)),
                  ),
                  Expanded(flex: _flex(shares[0]), child: words(song.title, type.songRowTitle.copyWith(color: on))),
                  Expanded(
                    flex: _flex(shares[1]),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: words(song.artist, type.body.copyWith(color: soft)),
                    ),
                  ),
                  if (_showsAlbum(context))
                    Expanded(
                      flex: _flex(shares[2]),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: words(song.albumTitle ?? '', type.body.copyWith(color: soft)),
                      ),
                    ),
                  SizedBox(width: _markWidth, child: DownloadBadge(songId: song.id)),
                  SizedBox(
                    width: _timeWidth,
                    child: Text(formatTime(song.durationMs), textAlign: TextAlign.end, style: type.body.copyWith(color: soft)),
                  ),
                  SizedBox(width: _menuWidth, child: MoreButton(tooltip: 'More for ${song.title}', actions: menu)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A line between the songs that isn't one: a disc's heading, or an entry that left
/// the library.
class _Between {
  const _Between(this.child, {this.position});

  final Widget child;

  /// Its place in the playlist, when it holds one.
  final int? position;
}

/// A page's songs, as a sliver (in a [SongScroll]): a table on wide windows and rows
/// on narrow ones (board 30, item 3). Rows are built as they come into view. A click
/// on a column's name sorts, a second click turns the order round, a third gives the
/// list its own order back.
class SongList extends ConsumerStatefulWidget {
  const SongList({
    required this.rows,
    required this.onPlay,
    this.numbered = true,
    this.discs = false,
    this.playlist,
    this.place = const SongPlace(),
    this.missing = const {},
    this.sorting,
    this.onSort,
    this.sortable,
    this.onNearEnd,
    super.key,
  });

  final List<ListedSong> rows;

  /// Plays `songs` (the list as it shows) from `index`.
  final void Function(List<Song> songs, int index) onPlay;
  final bool numbered;
  final bool discs;
  final PlaylistSummary? playlist;
  final SongPlace place;

  /// Rows to draw between the songs, before the song at that playlist place:
  /// entries whose song left the library.
  final Map<int, Widget> missing;

  /// For a list its owner sorts (a long one, read a page at a time): how it is
  /// sorted, what a click on a column's name does, and which columns can be.
  final SongSorting? sorting;
  final void Function(SongColumn column)? onSort;
  final Set<SongColumn>? sortable;

  /// The last rows are coming into view: read more.
  final VoidCallback? onNearEnd;

  @override
  ConsumerState<SongList> createState() => _SongListState();
}

class _SongListState extends ConsumerState<SongList> {
  SongSorting? _sorting;

  void _sort(SongColumn column) {
    final owner = widget.onSort;
    if (owner != null) {
      owner(column);
      return;
    }
    final now = _sorting;
    setState(() {
      if (column == SongColumn.number) {
        _sorting = null;
      } else if (now == null || now.column != column) {
        _sorting = (column: column, ascending: true);
      } else if (now.ascending) {
        _sorting = (column: column, ascending: false);
      } else {
        _sorting = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final wide = SizeClass.of(context) != SizeClass.compact;
    // A narrow window has no header to sort by, so the list shows its own order.
    final sorting = widget.onSort != null || !wide ? null : _sorting;
    final rows = sortedSongs(widget.rows, sorting);
    final songs = [for (final r in rows) r.song];
    final ownOrder = sorting == null;
    final manyDiscs = ownOrder && widget.discs && rows.map((r) => r.song.discNumber ?? 1).toSet().length > 1;

    // The rows and what stands between them, in order.
    final items = <Object>[];
    final gaps = widget.missing.keys.toList()..sort();
    var gap = 0;
    int? disc;
    for (var i = 0; i < rows.length; i++) {
      final s = rows[i].song;
      while (ownOrder && gap < gaps.length && gaps[gap] < (rows[i].position ?? i)) {
        items.add(_Between(widget.missing[gaps[gap]]!, position: gaps[gap++]));
      }
      if (manyDiscs && s.discNumber != disc) {
        disc = s.discNumber;
        items.add(_Between(Padding(
          padding: const EdgeInsets.fromLTRB(_gutter, 16, 16, 4),
          child: Semantics(header: true, child: Text('Disc ${disc ?? 1}', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant))),
        )));
      }
      items.add(i);
    }
    while (gap < gaps.length) {
      items.add(_Between(widget.missing[gaps[gap]]!, position: gaps[gap++]));
    }

    // A playlist in its own order opens a gap under a drag.
    final list = ownOrder ? widget.playlist : null;
    final length = rows.length + widget.missing.length;
    Widget gapped(Widget sliver) => list == null
        ? sliver
        : GapList(
            count: length,
            lifts: (load) => load.fromPlaylist == list.id ? load.positions.toSet() : const {},
            child: sliver,
          );

    return SongListScope(
      rows: () => rows,
      playlist: widget.playlist,
      reorder: ownOrder,
      child: PlayerSelect<int?>(
        player: player,
        select: (state) => state.current?.song.id,
        builder: (context, playingId) => gapped(SliverMainAxisGroup(
          slivers: [
            if (wide)
              SliverToBoxAdapter(
                child: _TableHeader(
                  sorting: widget.onSort != null ? widget.sorting : sorting,
                  sortable: widget.sortable ?? SongColumn.values.toSet(),
                  onSort: _sort,
                ),
              ),
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, at) {
                final item = items[at];
                if (item is _Between) {
                  final position = item.position;
                  return list == null || position == null ? item.child : _playlistSlot(ref, list, position, item.child);
                }
                final i = item as int;
                if (widget.onNearEnd != null && i >= rows.length - 20) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) widget.onNearEnd?.call();
                  });
                }
                final row = rows[i];
                final s = row.song;
                final playing = playingId == s.id;
                final number = widget.numbered && ownOrder ? (s.trackNumber ?? i + 1) : i + 1;
                return KeyedSubtree(
                  key: ValueKey('song-${row.key}'),
                  child: wide
                      ? _SongBehaviour(
                          row: row,
                          onPlay: () => widget.onPlay(songs, i),
                          clickSelects: true,
                          place: widget.place,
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
                          place: widget.place,
                          number: widget.numbered ? number : null,
                          playing: playing,
                          onTap: () => widget.onPlay(songs, i),
                        ),
                );
              },
            ),
            if (list != null)
              SliverToBoxAdapter(child: _playlistSlot(ref, list, length, const SizedBox.shrink(), tail: true)),
          ],
        )),
      ),
    );
  }
}
