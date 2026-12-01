import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'material.dart';

// Drag and drop (board 43): any list is a source, any playlist a target. A drop is
// one call in the core with the whole list and the position, and every drop has a
// menu twin (menus.dart).

/// What is dragged.
class DragLoad {
  DragLoad({
    required this.songs,
    required this.label,
    this.art,
    this.fromPlaylist,
    this.positions = const [],
    this.queueUid,
    this.current = false,
    this.subtitle,
  });

  /// The songs in the order shown, read when a target asks (an album's songs).
  final List<Song> Function() songs;
  late final List<Song> read = songs();

  /// "Title" or "3 songs": the drag image's words.
  final String label;
  final ({ArtworkOf of, int id})? art;

  /// The playlist the rows come from, and their places there.
  final int? fromPlaylist;
  final List<int> positions;

  /// An Up Next entry being moved.
  final int? queueUid;

  /// The song playing, taken from the player bar.
  final bool current;

  /// The dragged row's second line.
  final String? subtitle;
}

/// The drag under way, for targets and the Escape key.
class Dragging {
  /// What is dragged, or null.
  final load = ValueNotifier<DragLoad?>(null);

  /// The pointer's place in the window.
  final at = ValueNotifier<Offset>(Offset.zero);

  /// What the drop would do, shown under the pointer.
  final tip = ValueNotifier<({String text, bool valid})?>(null);
  Object? _tipFrom;
  int? _pointer;

  /// A list under the pointer has opened a gap, so a dragged row shows as a row.
  final over = ValueNotifier<bool>(false);

  /// How far lists have scrolled by themselves during drags, in pixels.
  final scrolled = ValueNotifier<double>(0);

  /// Where a dragged list row was taken hold of, and its size.
  ({Offset at, Size size})? grab;

  bool get active => load.value != null;

  void say(Object from, String text, {bool valid = true}) {
    _tipFrom = from;
    tip.value = (text: text, valid: valid);
  }

  void hush(Object from) {
    if (_tipFrom != from) return;
    _tipFrom = null;
    tip.value = null;
  }

  void _end() {
    load.value = null;
    tip.value = null;
    _tipFrom = null;
    _pointer = null;
    over.value = false;
  }

  /// Escape: nothing is dropped.
  void cancel() {
    final pointer = _pointer;
    if (pointer != null) GestureBinding.instance.cancelPointer(pointer);
  }

  /// Shift moves instead of copying (Windows and Linux).
  static bool get moving => HardwareKeyboard.instance.isShiftPressed;

  /// Alt adds to the end of Up Next.
  static bool get toEnd => HardwareKeyboard.instance.isAltPressed;
}

final draggingProvider = Provider<Dragging>((ref) => Dragging());

/// A mouse drag starts after 5 px; a press without movement stays a click.
class _MouseDrag extends MultiDragPointerState {
  _MouseDrag(super.position, super.kind, super.gestureSettings);

  static const slop = 5.0;

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > slop) resolve(GestureDisposition.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) => starter(initialPosition);
}

class _MouseDragRecognizer extends MultiDragGestureRecognizer {
  _MouseDragRecognizer()
      : super(
          debugOwner: null,
          supportedDevices: const {PointerDeviceKind.mouse, PointerDeviceKind.stylus},
          allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
        );

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _MouseDrag(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'mouse drag';
}

class _MouseDraggable extends Draggable<DragLoad> {
  const _MouseDraggable({
    required super.data,
    required super.child,
    required super.feedback,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    super.onDragCompleted,
    super.onDraggableCanceled,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy, rootOverlay: true, maxSimultaneousDrags: 1);

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      _MouseDragRecognizer()..onStart = onStart;
}

/// A finger lifts a row by holding it, so a swipe still scrolls.
class _TouchDraggable extends Draggable<DragLoad> {
  const _TouchDraggable({
    required super.data,
    required super.child,
    required super.feedback,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    super.onDragCompleted,
    super.onDraggableCanceled,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy, rootOverlay: true, maxSimultaneousDrags: 1);

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      DelayedMultiDragGestureRecognizer(
        delay: const Duration(milliseconds: 300),
        supportedDevices: const {PointerDeviceKind.touch},
      )..onStart = onStart;
}

/// Something that can be dragged: with the mouse after 5 px, by touch after a hold.
class DragSource extends ConsumerWidget {
  const DragSource({required this.load, required this.child, this.row = false, super.key});

  /// A list row: over a list that opens a gap, the row itself follows the pointer.
  final bool row;
  final DragLoad Function() load;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dragging = ref.watch(draggingProvider);
    final data = load();
    final feedback = _DragImage(dragging: dragging, load: data, row: row);
    void start() => dragging.load.value = data;
    void update(DragUpdateDetails d) => dragging.at.value = d.globalPosition;
    void end(DraggableDetails _) => dragging._end();
    return Listener(
      onPointerDown: (e) {
        if (!dragging.active) {
          dragging._pointer = e.pointer;
          dragging.at.value = e.position;
          final size = context.size;
          dragging.grab = row && size != null ? (at: e.localPosition, size: size) : null;
        }
      },
      child: _MouseDraggable(
        data: data,
        feedback: feedback,
        onDragStarted: start,
        onDragUpdate: update,
        onDragEnd: end,
        // The end is heard even when the row has scrolled away and is gone.
        onDragCompleted: dragging._end,
        onDraggableCanceled: (_, _) => dragging._end(),
        child: _TouchDraggable(
          data: data,
          feedback: feedback,
          onDragStarted: start,
          onDragUpdate: update,
          onDragEnd: end,
          onDragCompleted: dragging._end,
          onDraggableCanceled: (_, _) => dragging._end(),
          child: child,
        ),
      ),
    );
  }
}

/// The drag image: the cover, a count, a plus (an arrow when moving) when the target
/// takes it, and the tip that names the result.
class _DragImage extends StatelessWidget {
  const _DragImage({required this.dragging, required this.load, required this.row});

  final Dragging dragging;
  final DragLoad load;
  final bool row;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([dragging.tip, dragging.over]),
      builder: (context, _) {
        final said = dragging.tip.value;
        // A move inside a list needs no words: the gap shows it.
        final tip = said != null && said.valid && said.text.isEmpty ? null : said;
        final grab = dragging.grab;
        if (row && grab != null && dragging.over.value) return _lifted(context, grab, tip);
        final scheme = Theme.of(context).colorScheme;
        final type = EncoreType.of(context);
        final art = load.art;
        final count = load.positions.length > 1 ? load.positions.length : null;
        return Transform.translate(
          offset: const Offset(12, 8),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              key: const Key('drag-image'),
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (art != null) ...[
                        Artwork(of: art.of, id: art.id, size: 36, radius: 6),
                        const SizedBox(width: 8),
                      ],
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(load.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.listRowTitle.copyWith(color: scheme.onSurface)),
                      ),
                      if (count != null) ...[const SizedBox(width: 8), Badge(label: Text('$count'))],
                      if (tip != null) ...[
                        const SizedBox(width: 8),
                        Icon(
                          !tip.valid
                              ? Icons.block_rounded
                              : Dragging.moving && load.fromPlaylist != null
                                  ? Icons.arrow_forward_rounded
                                  : Icons.add_circle_rounded,
                          size: 20,
                          color: tip.valid ? scheme.primary : scheme.error,
                        ),
                      ],
                    ],
                  ),
                ),
                if (tip != null) ...[const SizedBox(height: 4), _words(context, tip.text)],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _words(BuildContext context, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(8)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Text(text, style: EncoreType.of(context).caption.copyWith(color: scheme.onInverseSurface)),
      ),
    );
  }

  /// The dragged row itself, held where it was taken hold of.
  Widget _lifted(BuildContext context, ({Offset at, Size size}) grab, ({String text, bool valid})? tip) {
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    final art = load.art;
    final count = load.positions.length > 1 ? load.positions.length : null;
    final subtitle = count == null && grab.size.height >= 52 ? load.subtitle : null;
    return Transform.translate(
      offset: -grab.at,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          key: const Key('drag-image'),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              key: const Key('drag-row'),
              width: grab.size.width,
              height: grab.size.height,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              child: Material(
                color: scheme.surfaceContainerHighest,
                elevation: 6,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      if (art != null) ...[
                        Artwork(of: art.of, id: art.id, size: 36, radius: 8),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(load.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.songRowTitle.copyWith(color: scheme.onSurface)),
                            if (subtitle != null)
                              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.body.copyWith(color: scheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      if (count != null) Badge(label: Text('$count')),
                      const SizedBox(width: 8),
                      Icon(Icons.drag_handle_rounded, size: 20, color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
            if (tip != null && tip.text.isNotEmpty)
              Padding(padding: EdgeInsets.only(left: grab.at.dx + 12, top: 4), child: _words(context, tip.text)),
          ],
        ),
      ),
    );
  }
}

/// The drop's words: "Add 3 songs to Late Night".
String dropWords(DropPlace place, DragLoad load, {bool moving = false}) {
  final n = load.queueUid != null ? 1 : load.read.length;
  final songs = songsWords(n);
  return switch (place.kind) {
    DropTargetKind.upNext => 'Add $songs to Up Next',
    DropTargetKind.playNext => 'Play next',
    DropTargetKind.likedSongs => 'Like $songs',
    DropTargetKind.newPlaylist => 'New playlist from $songs',
    _ => '${moving ? 'Move' : 'Add'} $songs to ${place.name}',
  };
}

/// A place that takes a drop: it outlines and names the result; one that refuses dims
/// the drag image and says why after 600 ms.
class DropZone extends ConsumerStatefulWidget {
  const DropZone({required this.place, required this.child, this.radius = 16, this.accepts, super.key});

  final DropPlace place;
  final Widget child;
  final double radius;

  /// Loads this zone has nothing to do with (a playlist onto itself).
  final bool Function(DragLoad load)? accepts;

  @override
  ConsumerState<DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends ConsumerState<DropZone> {
  Timer? _why;
  bool? _valid;

  @override
  void dispose() {
    _why?.cancel();
    super.dispose();
  }

  void _enter(DragLoad load) {
    final dragging = ref.read(draggingProvider);
    final preview = ref.read(actionsProvider).preview(widget.place, load.read);
    final refusal = preview?.refusal;
    if (preview != null && refusal == null) {
      _valid = true;
      dragging.say(this, dropWords(widget.place, load, moving: Dragging.moving && load.fromPlaylist != null));
    } else {
      _valid = false;
      dragging.say(this, '', valid: false);
      dragging.tip.value = null;
      _why = Timer(const Duration(milliseconds: 600), () {
        dragging.say(this, preview?.refusalReason ?? "Songs can't be added here", valid: false);
      });
    }
  }

  void _leave() {
    _why?.cancel();
    ref.read(draggingProvider).hush(this);
    if (mounted) setState(() => _valid = null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final place = widget.place;
    return DragTarget<DragLoad>(
      onWillAcceptWithDetails: (d) {
        if (widget.accepts?.call(d.data) == false) return false;
        _enter(d.data);
        setState(() {});
        return true;
      },
      onLeave: (_) => _leave(),
      onAcceptWithDetails: (d) {
        final valid = _valid ?? false;
        _leave();
        if (!valid) return;
        final from = d.data.fromPlaylist;
        unawaited(ref.read(actionsProvider).drop(
              Navigator.of(context, rootNavigator: true).context,
              place,
              d.data.read,
              moveFrom: Dragging.moving && from != null && place.kind == DropTargetKind.playlist && from != place.id
                  ? (playlistId: from, positions: d.data.positions)
                  : null,
            ));
      },
      builder: (context, over, rejected) => Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (over.isNotEmpty && _valid == true)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.primary, width: 2),
                    borderRadius: BorderRadius.circular(widget.radius),
                    color: scheme.primary.withValues(alpha: 0.08),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The gap a list opens under a drag: the rows slide out of the way and show where
/// the drop will land. A place counts the rows without the ones lifted out.
class Gap extends ChangeNotifier {
  Gap(this._dragging);

  /// Up to this many of the list's own rows leave it while dragged; more stay, dimmed.
  static const _mostLifted = 6;

  /// The widest gap for songs from elsewhere, in rows.
  static const _widest = 3;

  final Dragging _dragging;

  /// How many rows the list has, which of them a load takes along, and whether it
  /// is to go to the end wherever it is held.
  int count = 0;
  Set<int> Function(DragLoad load) lifts = _none;
  bool Function()? toEnd;

  static Set<int> _none(DragLoad load) => const {};

  DragLoad? _load;
  Set<int> _lifted = const {};
  bool _leaves = false;
  int _slots = 1;
  double _height = 56;

  /// The pointer, in rows from the top of the list as it was laid out.
  double _at = 0;
  int? _place;
  int _visit = 0;

  /// The rows jump to their places instead of sliding: the drop has changed the list.
  bool snapping = false;

  /// The row just dropped: its place, and how far from it the pointer let it go.
  ({int index, double from})? settle;

  bool get open => _place != null;
  int get _gone => _leaves ? _lifted.length : 0;
  int _before(int index) => _leaves ? _lifted.where((i) => i < index).length : 0;

  /// How far row `index` stands from where the list laid it out.
  double shift(int index) {
    final place = _place;
    if (place == null || (_leaves && _lifted.contains(index))) return 0;
    final left = index - _before(index);
    return (left - index + (left >= place ? _slots : 0)) * _height;
  }

  /// A dragged row's own place shows empty under an open gap, else dimmed.
  double opacity(int index) => !_lifted.contains(index) ? 1 : (open && _leaves ? 0 : 0.35);

  /// The room the list needs under its last row.
  double get extra => open ? max(0, _slots - _gone) * _height : 0;

  /// The row that stands at `place`, or `count`.
  int _index(int place) {
    if (!_leaves) return place;
    var left = 0;
    for (var i = 0; i < count; i++) {
      if (_lifted.contains(i)) continue;
      if (left++ == place) return i;
    }
    return count;
  }

  void _begin(DragLoad load, double height) {
    _load = load;
    _lifted = {for (final i in lifts(load)) if (i >= 0 && i < count) i};
    _leaves = _lifted.isNotEmpty && _lifted.length <= _mostLifted;
    final songs = load.queueUid != null
        ? 1
        : load.positions.isNotEmpty
            ? load.positions.length
            : load.read.length;
    _slots = _leaves ? _lifted.length : songs.clamp(1, _widest);
    _height = height;
    _place = null;
  }

  /// The pointer is over the list, `at` rows down it.
  void hover(DragLoad load, double at, double height) {
    if (!identical(load, _load)) _begin(load, height);
    _visit++;
    _at = at;
    snapping = false;
    _dragging.over.value = true;
    _put();
  }

  /// The gap moves only when the pointer leaves it, so rows never flicker to and fro.
  void _put() {
    final end = max(0, count - _gone);
    var place = _place ?? (_leaves ? _lifted.reduce(min) : _at.floor());
    if (toEnd?.call() ?? false) {
      place = end;
    } else if (_at < place) {
      place = _at.floor();
    } else if (_at >= place + _slots) {
      place = _at.floor() - _slots + 1;
    }
    place = place.clamp(0, end);
    if (place == _place) return;
    _place = place;
    notifyListeners();
  }

  /// The pointer has left a row; unless it reaches another at once, the gap closes.
  void leave() {
    final visit = ++_visit;
    scheduleMicrotask(() {
      if (visit != _visit || _place == null) return;
      _place = null;
      snapping = false;
      _dragging.over.value = false;
      notifyListeners();
    });
  }

  /// The list scrolled by itself under a pointer that stayed where it was.
  void scrolled(double pixels) {
    if (!open) return;
    _at += pixels / _height;
    _put();
  }

  /// The drop: the row it goes before. The rows take their new places at once, and
  /// the dropped one glides in from the pointer.
  int? take() {
    final place = _place;
    if (place == null) return null;
    final line = _index(place);
    final grab = _dragging.grab;
    // Where the dropped row will be, when that is simple to say.
    final to = _leaves ? place : (_lifted.isEmpty ? line : null);
    if (grab != null && to != null) {
      final from = (_at - place) * _height - grab.at.dy;
      settle = (index: to, from: from.clamp(-_height, _height).toDouble());
      WidgetsBinding.instance.addPostFrameCallback((_) => settle = null);
    }
    reset(snap: true);
    return line;
  }

  /// Rows `before` and after the gap, for the drop's words.
  ({int line, int? after})? get lands {
    final place = _place;
    return place == null ? null : (line: _index(place), after: place == 0 ? null : _index(place - 1));
  }

  void reset({bool snap = false}) {
    if (_load == null) return;
    _visit++;
    _load = null;
    _lifted = const {};
    _leaves = false;
    _place = null;
    snapping = snap;
    notifyListeners();
  }
}

class _GapScope extends InheritedWidget {
  const _GapScope({required this.gap, required super.child});

  final Gap gap;

  @override
  bool updateShouldNotify(_GapScope old) => gap != old.gap;
}

/// A list whose rows ([GapSlot], with a [GapTail] after the last) open a gap under a
/// drag. May be a sliver.
class GapList extends ConsumerStatefulWidget {
  const GapList({required this.count, required this.lifts, required this.child, this.toEnd, super.key});

  final int count;
  final Set<int> Function(DragLoad load) lifts;
  final bool Function()? toEnd;
  final Widget child;

  static Gap? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_GapScope>()?.gap;

  @override
  ConsumerState<GapList> createState() => _GapListState();
}

class _GapListState extends ConsumerState<GapList> {
  late final Dragging _dragging = ref.read(draggingProvider);
  late final Gap _gap = Gap(_dragging);
  double _scrolled = 0;

  @override
  void initState() {
    super.initState();
    _scrolled = _dragging.scrolled.value;
    _dragging.load.addListener(_changed);
    _dragging.scrolled.addListener(_onScroll);
  }

  void _changed() {
    // Dropped elsewhere, or cancelled: the rows slide back.
    if (!_dragging.active) _gap.reset();
  }

  void _onScroll() {
    final now = _dragging.scrolled.value;
    _gap.scrolled(now - _scrolled);
    _scrolled = now;
  }

  @override
  void dispose() {
    _dragging.load.removeListener(_changed);
    _dragging.scrolled.removeListener(_onScroll);
    _gap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _gap
      ..count = widget.count
      ..lifts = widget.lifts
      ..toEnd = widget.toEnd;
    return _GapScope(gap: _gap, child: widget.child);
  }
}

/// A row of a [GapList]: it takes a drop and slides to make room for one.
class GapSlot extends ConsumerStatefulWidget {
  const GapSlot({
    required this.index,
    required this.tip,
    required this.onDrop,
    required this.child,
    this.tail = false,
    super.key,
  });

  /// This row's place in the list.
  final int index;

  /// The words for a drop before row `line`, after row `after`.
  final String Function(DragLoad load, int line, int? after) tip;
  final void Function(DragLoad load, int line) onDrop;

  /// The room under the last row, which grows with the gap and never slides.
  final bool tail;
  final Widget child;

  static const slide = Duration(milliseconds: 180);

  @override
  ConsumerState<GapSlot> createState() => _GapSlotState();
}

class _GapSlotState extends ConsumerState<GapSlot> with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final AnimationController _move;
  late final Dragging _dragging = ref.read(draggingProvider);
  Gap? _gap;
  double _from = 0;
  double _to = 0;
  bool _still = false;

  /// A row a drag has been over stays alive until it ends, so the drop is heard even
  /// after the list has scrolled it away.
  bool _held = false;

  @override
  bool get wantKeepAlive => _held;

  double get _offset => _from + (_to - _from) * Curves.easeOutCubic.transform(_move.value);

  @override
  void initState() {
    super.initState();
    _move = AnimationController(vsync: this, duration: GapSlot.slide, value: 1);
    _dragging.load.addListener(_ended);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    final gap = GapList.maybeOf(context)!;
    if (gap == _gap) return;
    final first = _gap == null;
    _gap?.removeListener(_changed);
    _gap = gap..addListener(_changed);
    if (first && !widget.tail) {
      // A row built during a drag starts where it belongs.
      _from = _to = gap.shift(widget.index);
      _settle();
    }
  }

  @override
  void didUpdateWidget(GapSlot old) {
    super.didUpdateWidget(old);
    if (widget.tail) return;
    _place();
    _settle();
  }

  void _changed() {
    if (!mounted || widget.tail) return;
    setState(() {
      _place();
      _settle();
    });
  }

  void _place() {
    final gap = _gap!;
    final to = gap.shift(widget.index);
    if (gap.snapping || _still) {
      if (to == _to && !_move.isAnimating) return;
      _from = _to = to;
      _move.value = 1;
    } else if (to != _to) {
      _from = _offset;
      _to = to;
      _move.forward(from: 0);
    }
  }

  void _settle() {
    final settle = _gap!.settle;
    if (_still || settle == null || settle.index != widget.index) return;
    _from = settle.from;
    _to = 0;
    _move.forward(from: 0);
  }

  void _ended() {
    if (_dragging.active || !_held) return;
    _held = false;
    updateKeepAlive();
  }

  void _hover(DragTargetDetails<DragLoad> d) {
    final box = context.findRenderObject() as RenderBox?;
    final gap = _gap!;
    if (box == null || !box.hasSize) return;
    if (!_held) {
      _held = true;
      updateKeepAlive();
    }
    final down = box.globalToLocal(d.offset).dy;
    final height = widget.tail || box.size.height <= 0 ? gap._height : box.size.height;
    final into = widget.tail ? max(0.0, down / height) : (down / height).clamp(0.0, 0.999);
    gap.hover(d.data, widget.index + into, height);
    final lands = gap.lands;
    if (lands != null) _dragging.say(this, widget.tip(d.data, lands.line, lands.after));
  }

  @override
  void dispose() {
    _dragging.load.removeListener(_ended);
    _gap?.removeListener(_changed);
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return DragTarget<DragLoad>(
      onWillAcceptWithDetails: (_) => true,
      onMove: _hover,
      onLeave: (_) {
        _dragging.hush(this);
        _gap?.leave();
      },
      onAcceptWithDetails: (d) {
        _dragging.hush(this);
        final line = _gap?.take();
        if (line != null) widget.onDrop(d.data, line);
      },
      builder: (context, over, rejected) => widget.tail
          ? widget.child
          : AnimatedBuilder(
              animation: _move,
              child: Opacity(opacity: _gap!.opacity(widget.index), child: widget.child),
              builder: (context, child) => Transform.translate(offset: Offset(0, _offset), child: child),
            ),
    );
  }
}

/// The room under a [GapList]'s last row: a gap there needs somewhere to open.
class GapTail extends StatelessWidget {
  const GapTail({required this.index, required this.tip, required this.onDrop, super.key});

  /// The list's length.
  final int index;
  final String Function(DragLoad load, int line, int? after) tip;
  final void Function(DragLoad load, int line) onDrop;

  @override
  Widget build(BuildContext context) {
    final gap = GapList.maybeOf(context)!;
    return GapSlot(
      index: index,
      tail: true,
      tip: tip,
      onDrop: onDrop,
      child: ListenableBuilder(
        listenable: gap,
        builder: (context, _) => AnimatedContainer(
          key: const Key('gap-tail'),
          duration: gap.snapping || MediaQuery.disableAnimationsOf(context) ? Duration.zero : GapSlot.slide,
          curve: Curves.easeOutCubic,
          height: gap.extra,
          width: double.infinity,
        ),
      ),
    );
  }
}

/// Scrolls its list while a drag is within 40 px of the top or bottom, faster the
/// closer it gets.
class DragScroll extends ConsumerStatefulWidget {
  const DragScroll({required this.builder, super.key});

  final Widget Function(ScrollController controller) builder;

  static const edge = 40.0;

  @override
  ConsumerState<DragScroll> createState() => _DragScrollState();
}

class _DragScrollState extends ConsumerState<DragScroll> {
  final _controller = ScrollController();
  late final Dragging _dragging = ref.read(draggingProvider);
  Timer? _ticks;

  @override
  void initState() {
    super.initState();
    _dragging.load.addListener(_changed);
  }

  void _changed() {
    if (_dragging.active) {
      _ticks ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _tick());
    } else {
      _ticks?.cancel();
      _ticks = null;
    }
  }

  void _tick() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !_controller.hasClients) return;
    final at = box.globalToLocal(_dragging.at.value);
    if (at.dx < 0 || at.dx > box.size.width) return;
    var speed = 0.0;
    if (at.dy >= 0 && at.dy < DragScroll.edge) speed = -(DragScroll.edge - at.dy) / 2;
    final low = box.size.height - at.dy;
    if (low >= 0 && low < DragScroll.edge) speed = (DragScroll.edge - low) / 2;
    if (speed == 0) return;
    final p = _controller.position;
    final to = max(p.minScrollExtent, min(p.maxScrollExtent, p.pixels + speed));
    final by = to - p.pixels;
    if (by == 0) return;
    _controller.jumpTo(to);
    _dragging.scrolled.value += by;
  }

  @override
  void dispose() {
    _dragging.load.removeListener(_changed);
    _ticks?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

/// A playlist's songs, read for a drag.
DragLoad playlistLoad(WidgetRef ref, PlaylistSummary p) {
  final core = ref.read(coreProvider);
  return DragLoad(
    songs: () {
      try {
        return [for (final e in core.playlist(playlistId: p.id).entries) ?e.song];
      } on ApiError {
        return const [];
      }
    },
    label: p.name,
    art: (of: ArtworkOf.playlist, id: p.id),
  );
}
