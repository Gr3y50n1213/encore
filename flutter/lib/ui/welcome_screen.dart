import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import 'material.dart';
import 'seen.dart';
import 'settings/settings_pages.dart' show addLicences;

/// Board 22. Dark in both themes by design; the field and the mark are decorative
/// and hidden from screen readers, so the buttons are the only stops. The board gives
/// its turning cookie shape to Android; here the app's own mark sits above the name.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> with TickerProviderStateMixin, Seen {
  // Board 22's own numbers.
  static const _guard = Duration(milliseconds: 300);
  static const _fadeUp = Duration(milliseconds: 500);
  static const _stagger = Duration(milliseconds: 120);
  static const _markSize = 136.0;
  static const _buttonHeight = 56.0;
  static const _column = 420.0;

  /// The field moves slowly, so 30 steps a second are plenty.
  static const _frame = Duration(milliseconds: 33);

  /// From this window width the name and the line are centred under the mark.
  static const _wide = 600.0;

  final _drift = ValueNotifier<double>(0);
  Timer? _moving;
  bool _still = false;
  late final AnimationController _name = AnimationController(vsync: this, duration: _fadeUp);
  late final AnimationController _line = AnimationController(vsync: this, duration: _fadeUp);
  bool _armed = false;
  Timer? _armTimer;
  Timer? _staggerTimer;

  @override
  void initState() {
    super.initState();
    // Item 3, GUARD: Get started ignores clicks for 300 ms after the screen appears.
    _armTimer = Timer(_guard, () => setState(() => _armed = true));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _still = still;
    _run();
    if (still) {
      _name.value = 1;
      _line.value = 1;
    } else {
      // Item 1: the name and the line fade up over 500 ms, staggered by 120 ms.
      if (_name.value == 0) unawaited(_name.forward());
      _staggerTimer ??= Timer(_stagger, () {
        if (mounted && _line.value == 0) unawaited(_line.forward());
      });
    }
  }

  @override
  void seenChanged() => _run();

  /// Only while the screen can be seen and animations are on.
  void _run() {
    if (_still || !seen) {
      _moving?.cancel();
      _moving = null;
      return;
    }
    _moving ??= Timer.periodic(_frame, (_) {
      final drift = Duration(seconds: EncoreTokens.motion.timing.gradientBlobLoopSeconds.min);
      _drift.value = (_drift.value + _frame.inMicroseconds / drift.inMicroseconds) % 1;
    });
  }

  @override
  void dispose() {
    _moving?.cancel();
    _armTimer?.cancel();
    _staggerTimer?.cancel();
    _drift.dispose();
    _name.dispose();
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appProvider);
    final type = EncoreType.of(context);
    final iris = EncoreTokens.color.accents.iris;
    final hasProfile = (() {
      try {
        return app.core?.profiles().isNotEmpty ?? false;
      } on Object {
        return false;
      }
    })();
    final white = Colors.white;
    final wide = MediaQuery.sizeOf(context).width >= _wide;
    final textAlign = wide ? TextAlign.center : TextAlign.start;
    return Scaffold(
      backgroundColor: tokenColor(iris.dark.surfaceContainerLowest),
      body: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(child: RepaintBoundary(child: CustomPaint(painter: _DriftingField(_drift)))),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _column),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 3, vertical: EncoreSpace.grid * 2),
                child: Column(
                  crossAxisAlignment: wide ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                  children: [
                    const Spacer(flex: 6),
                    Center(
                      child: ExcludeSemantics(
                        child: SizedBox.square(
                          key: const Key('welcome-mark'),
                          dimension: _markSize,
                          child: CustomPaint(painter: _RepeatSign(white.withValues(alpha: 0.92))),
                        ),
                      ),
                    ),
                    SizedBox(height: EncoreSpace.grid * 5),
                    _FadeUp(
                      animation: _name,
                      child: Text(app.appName, textAlign: textAlign, style: type.displayTitle.copyWith(color: white)),
                    ),
                    SizedBox(height: EncoreSpace.grid),
                    _FadeUp(
                      animation: _line,
                      // Item 2: one sentence, the privacy stance, no feature list.
                      child: Text(
                        'Your music, from your own server, with nothing watching.',
                        textAlign: textAlign,
                        style: EncoreType.compact.sectionHeader.copyWith(
                          color: white.withValues(alpha: 0.78),
                          fontWeight: FontWeight.w400,
                          fontVariations: const [FontVariation('wght', 400)],
                        ),
                      ),
                    ),
                    const Spacer(flex: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: encoreWelcomeButton(white, tokenColor(iris.light.onPrimaryContainer)),
                        onPressed: () {
                          if (_armed) context.push('/connect');
                        },
                        child: Text('Get started', style: EncoreType.compact.sectionHeader),
                      ),
                    ),
                    SizedBox(height: EncoreSpace.grid),
                    // Signing in to your media server is how an existing profile comes back.
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: encoreWelcomeButton(white.withValues(alpha: 0.16), white),
                        onPressed: hasProfile
                            ? () {
                                unawaited(_openExisting());
                              }
                            : null,
                        child: Text('I already have a profile', style: EncoreType.compact.sectionHeader),
                      ),
                    ),
                    SizedBox(height: EncoreSpace.grid),
                    // Item 5: the policy links, readable on the dark field and always working.
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => _privacy(context),
                          child: Text('Privacy policy', style: type.buttonLabelSelected.copyWith(color: white.withValues(alpha: 0.9))),
                        ),
                        TextButton(
                          onPressed: () {
                            addLicences();
                            showLicensePage(context: context, applicationName: app.appName);
                          },
                          child: Text('Open-source licences', style: type.buttonLabelSelected.copyWith(color: white.withValues(alpha: 0.9))),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openExisting() async {
    final opened = await ref.read(appProvider.notifier).openExisting();
    if (!mounted) return;
    if (opened) {
      context.go('/home');
    } else {
      unawaited(context.push('/profiles'));
    }
  }

  ButtonStyle encoreWelcomeButton(Color background, Color foreground) => ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? Colors.white.withValues(alpha: 0.08) : background,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? Colors.white.withValues(alpha: 0.38) : foreground,
        ),
        minimumSize: const WidgetStatePropertyAll(Size.fromHeight(_buttonHeight)),
        shape: WidgetStateProperty.resolveWith(
          (s) => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(s.contains(WidgetState.pressed) ? _buttonHeight * 0.19 : _buttonHeight / 2),
          ),
        ),
      );

  void _privacy(BuildContext context) {
    unawaited(showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Privacy'),
        content: const SizedBox(
          width: 420,
          child: Text(
            'Your listening is used on this computer first. Nothing is sent anywhere except the servers you add '
            '(and plex.tv, if you sign in with Plex). Your sign-in is kept in this computer\'s own secret '
            "store. There is no account with the app's maker, no ads and no analytics.",
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      ),
    ));
  }
}

class _FadeUp extends AnimatedWidget {
  const _FadeUp({required Animation<double> animation, required this.child}) : super(listenable: animation);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeOut.transform((listenable as Animation<double>).value);
    return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 24), child: child));
  }
}

/// The Encore mark, a repeat sign, drawn as on the app icon (ADR android-0004):
/// two dots beside a thin and a thick pill-shaped bar, in the icon's own units.
class _RepeatSign extends CustomPainter {
  _RepeatSign(this.colour);

  final Color colour;

  /// The sign's bounds on the icon's canvas.
  static const _bounds = Rect.fromLTRB(37.5, 35, 71.3, 73);

  /// How much of the square's height the sign takes.
  static const _fill = 0.8;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide * _fill / _bounds.height;
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      ..translate(-_bounds.center.dx, -_bounds.center.dy);
    final paint = Paint()..color = colour;
    canvas
      ..drawCircle(const Offset(42.2, 46.2), 4.7, paint)
      ..drawCircle(const Offset(42.2, 61.8), 4.7, paint)
      ..drawRRect(RRect.fromLTRBR(51.5, 35, 56.3, 73, const Radius.circular(2.4)), paint)
      ..drawRRect(RRect.fromLTRBR(60.9, 35, 71.3, 73, const Radius.circular(5.2)), paint);
  }

  @override
  bool shouldRepaint(_RepeatSign old) => old.colour != colour;
}

/// Item 1: the app's own palette drifting, one loop every 40 s.
class _DriftingField extends CustomPainter {
  _DriftingField(this.phase) : super(repaint: phase);

  final ValueNotifier<double> phase;

  @override
  void paint(Canvas canvas, Size size) {
    final iris = EncoreTokens.color.accents.iris;
    final blobs = [
      (tokenColor(EncoreTokens.color.wireframeAccent.ios), 0.22, 0.18, 0.75, 0.0),
      (tokenColor(iris.light.primary), 0.92, 0.42, 0.7, 2.1),
      (tokenColor(iris.dark.tertiary), 0.55, 0.98, 0.8, 4.2),
    ];
    final t = phase.value * 2 * pi;
    // Travel 8 % of the width (albumGradient.blobTravelPercentOfWidth is 6 to 10).
    final travel = size.width * 0.08;
    for (final (colour, x, y, radius, offset) in blobs) {
      final centre = Offset(
        size.width * x + cos(t + offset) * travel,
        size.height * y + sin(t * 1.3 + offset) * travel,
      );
      final r = size.width * radius;
      final paint = Paint()
        ..shader = RadialGradient(colors: [colour.withValues(alpha: 0.8), colour.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: centre, radius: r));
      canvas.drawCircle(centre, r, paint);
    }
  }

  @override
  bool shouldRepaint(_DriftingField old) => false;
}
