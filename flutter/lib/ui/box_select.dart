import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'drag.dart';
import 'material.dart';
import 'song_list.dart' show SongSelection;

/// A page of slivers that holds a song list: it scrolls while a drag is near an edge,
/// and a drag from an empty gutter (beside the rows, or below the last one) draws a
/// box that selects the rows it crosses (board 43, item 2).
class SongScroll extends StatelessWidget {
  const SongScroll({required this.slivers, this.storageKey, this.padding = 16, super.key});

  final List<Widget> slivers;
  final Key? storageKey;

  /// Space under the last sliver.
  final double padding;

  @override
  Widget build(BuildContext context) => DragScroll(
        builder: (controller) => BoxSelect(
          controller: controller,
          child: CustomScrollView(
            key: storageKey,
            controller: controller,
            slivers: [...slivers, SliverToBoxAdapter(child: SizedBox(height: padding))],
          ),
        ),
      );
}

class BoxSelect extends StatefulWidget {
  const BoxSelect({required this.controller, required this.child, super.key});

  final ScrollController controller;
  final Widget child;

  /// The box starts once the pointer has moved this far.
  static const slop = 5.0;

  @override
  State<BoxSelect> createState() => BoxSelectState();
}

class BoxSelectState extends State<BoxSelect> {
  /// The right edge belongs to the scroll bar.
  static const _bar = 16.0;

  final Set<_BoxRowState> _rows = {};

  /// Where each row seen during this box is, from the top of the whole list, so a row
  /// that has scrolled out of view stays selected.
  final Map<int, (double, double)> _seen = {};
  SongSelection? _selection;
  Offset? _down;
  Offset _at = Offset.zero;
  double _anchor = 0;
  Set<int> _before = const {};
  bool _boxing = false;
  Timer? _scrolling;

  double get _offset => widget.controller.hasClients ? widget.controller.offset : 0;

  /// A row's place in this widget, or null when it isn't laid out.
  Rect? _placeOf(_BoxRowState row) {
    final box = row.context.findRenderObject();
    final here = context.findRenderObject();
    if (box is! RenderBox || here is! RenderBox || !box.attached || !box.hasSize) return null;
    return here.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
  }

  void _pointerDown(PointerDownEvent event) {
    _end();
    if (event.kind != PointerDeviceKind.mouse || event.buttons != kPrimaryButton) return;
    final size = (context.findRenderObject()! as RenderBox).size;
    final at = event.localPosition;
    if (at.dx > size.width - _bar) return;
    var top = double.infinity;
    _BoxRowState? any;
    for (final row in _rows) {
      final place = _placeOf(row);
      if (place == null) continue;
      // On a row itself: that is a click or a drag of songs.
      if (Rect.fromLTRB(place.left + row.widget.gutter, place.top, place.right - row.widget.gutter, place.bottom)
          .contains(at)) {
        return;
      }
      if (place.top < top) {
        top = place.top;
        any = row;
      }
    }
    // Above the first row are the page's own buttons.
    if (any == null || at.dy < top) return;
    _selection = any.widget.selection;
    any.widget.focus.requestFocus();
    final keys = HardwareKeyboard.instance;
    _before = keys.isControlPressed || keys.isShiftPressed ? {..._selection!.keys} : const {};
    _down = at;
    _at = at;
    _anchor = at.dy + _offset;
    _seen.clear();
  }

  void _pointerMove(PointerMoveEvent event) {
    final down = _down;
    if (down == null) return;
    _at = event.localPosition;
    if (!_boxing && (_at - down).distance <= BoxSelect.slop) return;
    _boxing = true;
    _scrolling ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _edge());
    _select();
  }

  void _pointerUp(PointerEvent event) {
    // A click in the gutter lets the selection go.
    if (_down != null && !_boxing && _before.isEmpty && event is PointerUpEvent) _selection?.clear();
    _end();
  }

  void _end() {
    _scrolling?.cancel();
    _scrolling = null;
    _down = null;
    if (_boxing) setState(() => _boxing = false);
  }

  /// Scrolls while the pointer is near the top or the bottom.
  void _edge() {
    if (!widget.controller.hasClients) return;
    final height = context.size?.height ?? 0;
    var speed = 0.0;
    if (_at.dy < DragScroll.edge) speed = -min(DragScroll.edge, DragScroll.edge - _at.dy) / 2;
    final low = height - _at.dy;
    if (low < DragScroll.edge) speed = min(DragScroll.edge, DragScroll.edge - low) / 2;
    if (speed == 0) return;
    final p = widget.controller.position;
    final to = max(p.minScrollExtent, min(p.maxScrollExtent, p.pixels + speed));
    if (to == p.pixels) return;
    widget.controller.jumpTo(to);
    // The rows that came into view are laid out by the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _boxing) _select();
    });
  }

  void _select() {
    final offset = _offset;
    for (final row in _rows) {
      final place = _placeOf(row);
      if (place != null) _seen[row.widget.rowKey] = (place.top + offset, place.bottom + offset);
    }
    final end = _at.dy + offset;
    final low = min(_anchor, end);
    final high = max(_anchor, end);
    final crossed = [
      for (final MapEntry(:key, :value) in _seen.entries)
        if (value.$2 > low && value.$1 < high) (value.$1, key),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    _selection?.set([..._before, for (final (_, key) in crossed) key]);
    setState(() {});
  }

  @override
  void dispose() {
    _scrolling?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final down = _down;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _pointerDown,
      onPointerMove: _pointerMove,
      onPointerUp: _pointerUp,
      onPointerCancel: _pointerUp,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (_boxing && down != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  key: const Key('selection-box'),
                  painter: _BoxPainter(Rect.fromPoints(Offset(down.dx, _anchor - _offset), _at), scheme.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BoxPainter extends CustomPainter {
  _BoxPainter(this.box, this.colour);

  final Rect box;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final inside = box.intersect(Offset.zero & size);
    final shape = RRect.fromRectAndRadius(inside, const Radius.circular(4));
    canvas
      ..drawRRect(shape, Paint()..color = colour.withValues(alpha: 0.12))
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = colour,
      );
  }

  @override
  bool shouldRepaint(_BoxPainter old) => old.box != box || old.colour != colour;
}

/// A row a selection box can cross.
class BoxRow extends StatefulWidget {
  const BoxRow({
    required this.rowKey,
    required this.selection,
    required this.focus,
    required this.gutter,
    required this.child,
    super.key,
  });

  /// The empty space at each side of the row.
  final double gutter;
  final int rowKey;
  final SongSelection selection;

  /// The list's keys work once the box has selected from it.
  final FocusNode focus;
  final Widget child;

  @override
  State<BoxRow> createState() => _BoxRowState();
}

class _BoxRowState extends State<BoxRow> {
  BoxSelectState? _area;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _area?._rows.remove(this);
    _area = context.findAncestorStateOfType<BoxSelectState>()?.._rows.add(this);
  }

  @override
  void dispose() {
    _area?._rows.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
