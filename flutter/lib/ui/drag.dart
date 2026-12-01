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
  const DragSource({required this.load, required this.child, super.key});

  final DragLoad Function() load;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dragging = ref.watch(draggingProvider);
    final data = load();
    final feedback = _DragImage(dragging: dragging, load: data);
    void start() => dragging.load.value = data;
    void update(DragUpdateDetails d) => dragging.at.value = d.globalPosition;
    void end(DraggableDetails _) => dragging._end();
    return Listener(
      onPointerDown: (e) {
        if (!dragging.active) {
          dragging._pointer = e.pointer;
          dragging.at.value = e.position;
        }
      },
      child: _MouseDraggable(
        data: data,
        feedback: feedback,
        onDragStarted: start,
        onDragUpdate: update,
        onDragEnd: end,
        child: _TouchDraggable(
          data: data,
          feedback: feedback,
          onDragStarted: start,
          onDragUpdate: update,
          onDragEnd: end,
          child: child,
        ),
      ),
    );
  }
}

/// The drag image: the cover, a count, a plus (an arrow when moving) when the target
/// takes it, and the tip that names the result.
class _DragImage extends StatelessWidget {
  const _DragImage({required this.dragging, required this.load});

  final Dragging dragging;
  final DragLoad load;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: dragging.tip,
      builder: (context, tip, _) {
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
                if (tip != null) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(8)),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 300),
                      child: Text(tip.text, style: type.caption.copyWith(color: scheme.onInverseSurface)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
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

/// A row that takes a drop before or after itself, with an insertion line: reordering
/// a playlist or Up Next, or adding between rows.
class InsertZone extends ConsumerStatefulWidget {
  const InsertZone({
    required this.index,
    required this.tip,
    required this.onDrop,
    required this.child,
    this.accepts,
    this.wrap,
    super.key,
  });

  /// Something to put around the row itself.
  final Widget Function(Widget row)? wrap;

  /// This row's place; a drop gives it or the one after.
  final int index;
  final String Function(DragLoad load, int line) tip;
  final void Function(DragLoad load, int line) onDrop;
  final bool Function(DragLoad load)? accepts;
  final Widget child;

  @override
  ConsumerState<InsertZone> createState() => _InsertZoneState();
}

class _InsertZoneState extends ConsumerState<InsertZone> {
  /// 0: the line above; 1: below; null: nothing over the row.
  int? _after;

  void _move(DragTargetDetails<DragLoad> d) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final after = box.globalToLocal(d.offset).dy > box.size.height / 2 ? 1 : 0;
    ref.read(draggingProvider).say(this, widget.tip(d.data, widget.index + after));
    if (after != _after) setState(() => _after = after);
  }

  void _clear() {
    ref.read(draggingProvider).hush(this);
    if (mounted) setState(() => _after = null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<DragLoad>(
      onWillAcceptWithDetails: (d) => widget.accepts?.call(d.data) != false,
      onMove: _move,
      onLeave: (_) => _clear(),
      onAcceptWithDetails: (d) {
        _move(d);
        final line = widget.index + (_after ?? 0);
        _clear();
        widget.onDrop(d.data, line);
      },
      builder: (context, over, rejected) => Stack(
        fit: StackFit.passthrough,
        children: [
          widget.wrap?.call(widget.child) ?? widget.child,
          if (over.isNotEmpty && _after != null)
            Positioned(
              left: 12,
              right: 12,
              top: _after == 0 ? 0 : null,
              bottom: _after == 1 ? 0 : null,
              child: IgnorePointer(
                child: Container(
                  key: const Key('insertion-line'),
                  height: 3,
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
        ],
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
    if (to != p.pixels) _controller.jumpTo(to);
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
