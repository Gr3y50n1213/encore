import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../desktop/window_control.dart';
import '../theme/encore_theme.dart';
import 'app_mark.dart';
import 'material.dart';
import 'shortcuts.dart' show searchAskedProvider;

/// A page that covers the window in colours of its own (the recap's story) puts its
/// theme here, under its own name, and the title bar wears it while it is there.
final titleSkinProvider = Provider<ValueNotifier<({Object owner, ThemeData theme})?>>((ref) => ValueNotifier(null));

/// Puts the app's title bar over the pages where the system leaves that to it
/// (board 30, item 1). Full screen and the mini player have none.
class WindowFrame extends ConsumerStatefulWidget {
  const WindowFrame({required this.router, required this.child, super.key});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends ConsumerState<WindowFrame> {
  late final WindowControl _window = ref.read(windowControlProvider);
  late final Listenable _changes = Listenable.merge([_window.features, _window.fullScreen, _window.mini]);

  @override
  void initState() {
    super.initState();
    _changes.addListener(_changed);
  }

  /// A page can ask for full screen while it is being built: then a frame later.
  void _changed() {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _changes.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _window.features.value.frame && !_window.fullScreen.value && !_window.mini.value;
    // The runner watches the maximise button only while there is one.
    unawaited(_window.setTitleBar(shown));
    final media = MediaQuery.of(context);
    // The same tree either way, so nothing below starts over.
    return Column(
      children: [
        if (shown) TitleBar(router: widget.router) else const SizedBox.shrink(),
        Expanded(
          child: MediaQuery(
            data: shown ? media.copyWith(size: Size(media.size.width, media.size.height - TitleBar.height)) : media,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

/// 48 px: the icon and name, a search field's place in the middle, and the three
/// caption buttons, 46 px wide. Dragging it moves the window and a double click
/// maximises it. It sits above the pages' own overlay, so its buttons are named for
/// screen readers and have no tooltips.
class TitleBar extends ConsumerWidget {
  const TitleBar({required this.router, super.key});

  final GoRouter router;

  static const height = 48.0;
  static const button = 46.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = ref.watch(windowControlProvider);
    final skin = ref.watch(titleSkinProvider);
    final type = EncoreType.of(context);
    final open = ref.watch(appProvider.select((s) => s.profileId != null));
    final name = ref.watch(appProvider.select((s) => s.appName));
    final width = MediaQuery.sizeOf(context).width;
    void search() {
      router.go('/search');
      ref.read(searchAskedProvider.notifier).ask();
    }

    Widget bar(BuildContext context) {
      final scheme = Theme.of(context).colorScheme;
      return Material(
        key: const Key('title-bar'),
        color: scheme.surface,
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              // Behind everything: what isn't a button moves the window.
              Positioned.fill(
                child: GestureDetector(
                  key: const Key('title-drag'),
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => unawaited(window.startDrag()),
                  onDoubleTap: () => unawaited(window.toggleMaximize()),
                  onSecondaryTapUp: (_) => unawaited(window.systemMenu()),
                ),
              ),
              Positioned(
                left: 12,
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Row(
                    children: [
                      const AppMark(size: 24),
                      if (width >= 480) ...[
                        const SizedBox(width: 10),
                        Text(name, style: type.caption.copyWith(color: scheme.onSurface, fontSize: 13)),
                      ],
                    ],
                  ),
                ),
              ),
              if (open && width >= 600)
                Center(
                  child: SizedBox(
                    width: (width - 2 * 3 * button - 24).clamp(160.0, 360.0),
                    height: 32,
                    child: Semantics(
                      button: true,
                      label: 'Search songs, albums, artists. Ctrl+F',
                      excludeSemantics: true,
                      child: Material(
                        color: scheme.surfaceContainerHigh,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const Key('title-search'),
                          canRequestFocus: false,
                          onTap: search,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              children: [
                                Icon(Icons.search_rounded, size: 18, color: scheme.onSurfaceVariant),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Search songs, albums, artists',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.caption.copyWith(color: scheme.onSurfaceVariant, fontSize: 13),
                                  ),
                                ),
                                Text('Ctrl+F', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: ListenableBuilder(
                  listenable: Listenable.merge([window.maximized, window.maximizeHovered]),
                  builder: (context, _) => Row(
                    children: [
                      CaptionButton(
                        key: const Key('caption-minimize'),
                        label: 'Minimize',
                        glyph: CaptionGlyph.minimize,
                        onPressed: () => unawaited(window.minimize()),
                      ),
                      CaptionButton(
                        key: const Key('caption-maximize'),
                        label: window.maximized.value ? 'Restore' : 'Maximize',
                        glyph: window.maximized.value ? CaptionGlyph.restore : CaptionGlyph.maximize,
                        // Windows reports this one's pointer itself.
                        hovered: window.maximizeHovered.value,
                        onPressed: () => unawaited(window.toggleMaximize()),
                      ),
                      CaptionButton(
                        key: const Key('caption-close'),
                        label: 'Close',
                        glyph: CaptionGlyph.close,
                        onPressed: () => unawaited(window.close()),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: ValueListenableBuilder(
        valueListenable: skin,
        // The same tree with and without, so a button under the pointer stays itself.
        builder: (context, worn, _) => Theme(data: worn?.theme ?? Theme.of(context), child: Builder(builder: bar)),
      ),
    );
  }
}

enum CaptionGlyph { minimize, maximize, restore, close }

/// One of Windows' three: a neutral fill under the pointer, red for Close.
class CaptionButton extends StatefulWidget {
  const CaptionButton({required this.label, required this.glyph, required this.onPressed, this.hovered = false, super.key});

  final String label;
  final CaptionGlyph glyph;
  final VoidCallback onPressed;
  final bool hovered;

  static const closeRed = Color(0xFFC42B1C);

  @override
  State<CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<CaptionButton> {
  bool _over = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final over = _over || widget.hovered;
    final close = widget.glyph == CaptionGlyph.close;
    final fill = !over
        ? Colors.transparent
        : close
            ? CaptionButton.closeRed.withValues(alpha: _down ? 0.8 : 1)
            : scheme.onSurface.withValues(alpha: _down ? 0.12 : 0.08);
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = _down = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTap: () {
            setState(() => _down = _over = false);
            widget.onPressed();
          },
          child: ColoredBox(
            color: fill,
            child: SizedBox(
              width: TitleBar.button,
              height: TitleBar.height,
              child: CustomPaint(painter: _Glyph(widget.glyph, close && over ? Colors.white : scheme.onSurface)),
            ),
          ),
        ),
      ),
    );
  }
}

/// The 10 px line glyphs, drawn so they stay crisp.
class _Glyph extends CustomPainter {
  _Glyph(this.glyph, this.colour);

  final CaptionGlyph glyph;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = colour
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final left = (size.width / 2 - 5).floorToDouble() + 0.5;
    final top = (size.height / 2 - 5).floorToDouble() + 0.5;
    switch (glyph) {
      case CaptionGlyph.minimize:
        canvas.drawLine(Offset(left, top + 5), Offset(left + 10, top + 5), line);
      case CaptionGlyph.maximize:
        canvas.drawRect(Rect.fromLTWH(left, top, 10, 10), line);
      case CaptionGlyph.restore:
        canvas.drawRect(Rect.fromLTWH(left, top + 2, 8, 8), line);
        canvas.drawPath(
          Path()
            ..moveTo(left + 2, top + 2)
            ..lineTo(left + 2, top)
            ..lineTo(left + 10, top)
            ..lineTo(left + 10, top + 8)
            ..lineTo(left + 8, top + 8),
          line,
        );
      case CaptionGlyph.close:
        canvas
          ..drawLine(Offset(left, top), Offset(left + 10, top + 10), line)
          ..drawLine(Offset(left + 10, top), Offset(left, top + 10), line);
    }
  }

  @override
  bool shouldRepaint(_Glyph old) => old.glyph != glyph || old.colour != colour;
}
