import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:encore_core/encore_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/folders.dart';
import '../theme/encore_theme.dart';
import 'collection_pages.dart' show albumPaletteProvider;
import 'components.dart';
import 'material.dart';
import 'toast.dart';

/// Board 10, item 7: holding a line picks lines for a picture, five at most.
class LyricPicks extends ConsumerStatefulWidget {
  const LyricPicks({required this.song, required this.lines, required this.builder, super.key});

  final Song song;

  /// The words of every line, in order.
  final List<String> lines;

  /// `picked` is null until a line is held. `hold` starts picking with that line,
  /// and `toggle` adds a line or takes it away.
  final Widget Function(BuildContext context, Set<int>? picked, void Function(int) hold, void Function(int) toggle) builder;

  static const most = 5;

  @override
  ConsumerState<LyricPicks> createState() => _LyricPicksState();
}

class _LyricPicksState extends ConsumerState<LyricPicks> {
  Set<int>? _picked;

  void _hold(int line) {
    if (_picked != null) {
      _toggle(line);
    } else if (widget.lines[line].trim().isNotEmpty) {
      setState(() => _picked = {line});
    }
  }

  void _toggle(int line) {
    final now = {...?_picked};
    if (!now.remove(line)) {
      if (widget.lines[line].trim().isEmpty) return;
      if (now.length >= LyricPicks.most) {
        ref.read(toastProvider).show('A picture holds five lines at most');
        return;
      }
      now.add(line);
    }
    setState(() => _picked = now);
  }

  void _make() {
    final order = [..._picked!]..sort();
    unawaited(showDialog<void>(
      context: context,
      builder: (context) => _PictureDialog(song: widget.song, lines: [for (final i in order) widget.lines[i]]),
    ));
    setState(() => _picked = null);
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked;
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    return Column(
      children: [
        Expanded(child: widget.builder(context, picked, _hold, _toggle)),
        if (picked != null)
          Material(
            key: const Key('lyric-picks'),
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${picked.length} of ${LyricPicks.most} lines',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.body.copyWith(color: scheme.onSurface),
                    ),
                  ),
                  TextButton(onPressed: () => setState(() => _picked = null), child: const Text('Cancel')),
                  const SizedBox(width: 4),
                  FilledButton(onPressed: picked.isEmpty ? null : _make, child: const Text('Make picture')),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The card as it will be saved, with the words, the song and its cover on the
/// album's colour.
class LyricCard extends StatelessWidget {
  const LyricCard({required this.song, required this.lines, this.field, super.key});

  final Song song;
  final List<String> lines;

  /// The album's colour.
  final Color? field;

  static const width = 420.0;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final back = field ?? scheme.primaryContainer;
    final ink = ThemeData.estimateBrightnessForColor(back) == Brightness.dark ? Colors.white : const Color(0xFF14121A);
    return Container(
      width: width,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(28)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                line,
                style: type.collectionTitle.copyWith(
                  color: ink,
                  fontSize: 26,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  fontVariations: const [FontVariation('wght', 700)],
                ),
              ),
            ),
          const SizedBox(height: 24),
          Row(
            children: [
              Artwork(of: ArtworkOf.song, id: song.id, size: 48, radius: 10),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(song.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: type.listRowTitle.copyWith(color: ink)),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.caption.copyWith(color: ink.withValues(alpha: 0.8)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PictureDialog extends ConsumerStatefulWidget {
  const _PictureDialog({required this.song, required this.lines});

  final Song song;
  final List<String> lines;

  @override
  ConsumerState<_PictureDialog> createState() => _PictureDialogState();
}

class _PictureDialogState extends ConsumerState<_PictureDialog> {
  final _card = GlobalKey();

  /// Saved as a PNG in the Pictures folder. Nothing is sent.
  Future<void> _save() async {
    final toast = ref.read(toastProvider);
    final folder = ref.read(foldersProvider).pictures();
    final navigator = Navigator.of(context);
    final boundary = _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    try {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      await folder.create(recursive: true);
      final name = 'lyric-${DateTime.now().millisecondsSinceEpoch}.png';
      final file = File('${folder.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      toast.show('Saved to ${file.path}', duration: const Duration(seconds: 12));
      navigator.pop();
    } on IOException {
      toast.show("The picture couldn't be saved");
    }
  }

  @override
  Widget build(BuildContext context) {
    final album = widget.song.albumId;
    final palette = album == null ? null : ref.watch(albumPaletteProvider(album)).value;
    final field = palette == null || palette.stops.isEmpty ? null : paletteColor(palette.stops.first);
    return AlertDialog(
      key: const Key('lyric-picture'),
      content: SingleChildScrollView(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: RepaintBoundary(key: _card, child: LyricCard(song: widget.song, lines: widget.lines, field: field)),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
        FilledButton(onPressed: () => unawaited(_save()), child: const Text('Save picture')),
      ],
    );
  }
}
