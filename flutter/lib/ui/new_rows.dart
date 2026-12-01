import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'material.dart';

/// The songs a drop just added, and where, so their new rows flash once (board 43,
/// item 11).
class NewRows extends ChangeNotifier {
  /// How long after a drop a row that appears still counts as new.
  static const lasts = Duration(milliseconds: 1500);

  static const queue = 'queue';
  static String playlist(int id) => 'playlist $id';

  String? _place;
  Set<int> _songs = const {};
  Timer? _over;

  /// Goes up with each drop, so a row flashes once for it.
  int drop = 0;

  void mark(String place, Iterable<int> songs) {
    _place = place;
    _songs = songs.toSet();
    drop++;
    _over?.cancel();
    _over = Timer(lasts, () => _place = null);
    notifyListeners();
  }

  bool isNew(String place, int songId) => _place == place && _songs.contains(songId);

  @override
  void dispose() {
    _over?.cancel();
    super.dispose();
  }
}

final newRowsProvider = Provider<NewRows>((ref) {
  final rows = NewRows();
  ref.onDispose(rows.dispose);
  return rows;
});

/// A row that flashes the accent for 300 ms when a drop has just put its song here.
class FlashRow extends ConsumerStatefulWidget {
  const FlashRow({required this.place, required this.songId, required this.child, super.key});

  final String place;
  final int songId;
  final Widget child;

  static const flash = Duration(milliseconds: 300);

  @override
  ConsumerState<FlashRow> createState() => _FlashRowState();
}

class _FlashRowState extends ConsumerState<FlashRow> with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(vsync: this, duration: FlashRow.flash, value: 1);
  late final NewRows _rows = ref.read(newRowsProvider);
  int _done = 0;

  @override
  void initState() {
    super.initState();
    _rows.addListener(_check);
    _check();
  }

  @override
  void didUpdateWidget(FlashRow old) {
    super.didUpdateWidget(old);
    if (old.songId != widget.songId) {
      _done = 0;
      _check();
    }
  }

  /// A frame later, once the list shows what the drop made.
  void _check() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _done == _rows.drop || !_rows.isNew(widget.place, widget.songId)) return;
      _done = _rows.drop;
      unawaited(_flash.forward(from: 0));
    });
  }

  @override
  void dispose() {
    _rows.removeListener(_check);
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: _flash,
      child: widget.child,
      builder: (context, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.4 * (1 - Curves.easeIn.transform(_flash.value))),
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      ),
    );
  }
}
