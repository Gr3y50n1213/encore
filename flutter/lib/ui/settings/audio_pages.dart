import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_controller.dart';
import '../../core/handoff.dart';
import '../../player/audio_effects.dart';
import '../../player/player_controller.dart';
import '../../theme/encore_theme.dart';
import '../material.dart';
import 'common.dart';

/*
 * Settings > Playback and lyrics > Equalizer, and the crossfade rows (ADR windows-0010): the
 * Android app's screens and words (ADR android-0011, its AudioPages.kt), in this app's
 * settings rows, switches and type.
 */

/// The explanation under the crossfade rows.
const crossfadeExplained =
    'Never between songs that follow each other on the same album, so live albums, classical works and DJ mixes '
    'stay gapless. Off with Repeat One, before the sleep timer stops, and while the music plays on another device.';

/// The Crossfade switch, then its length (1 to 12 s) and what happened to the last song's
/// crossfade while it is on, and the sentence that says when it never happens.
class CrossfadeRows extends StatelessWidget {
  const CrossfadeRows({required this.player, super.key});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player.crossfade, player.crossfadeNote]),
      builder: (context, _) {
        final choice = player.crossfade.value;
        final note = player.crossfadeNote.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSwitch(
              'Crossfade',
              key: const Key('crossfade-switch'),
              line: choice.on
                  ? 'Songs overlap as one ends and the next begins'
                  : 'Off: songs follow each other with no gap',
              value: choice.on,
              onChanged: (on) => player.setCrossfade(choice.copyWith(on: on)),
            ),
            if (choice.on)
              _CrossfadeLength(
                key: const Key('crossfade-length'),
                seconds: choice.seconds,
                onChosen: (s) => player.setCrossfade(choice.copyWith(seconds: s)),
              ),
            // A crossfade can't be heard from a settings page: the app says what happened.
            if (choice.on && note != null) ...[
              const SettingsGroup('Last crossfade'),
              SettingsNote(note, key: const Key('crossfade-note')),
            ],
            const SettingsNote(crossfadeExplained),
          ],
        );
      },
    );
  }
}

/// The length is set when the slider is let go, not at each step on the way: near a song's
/// end every new length opens the next song again.
class _CrossfadeLength extends StatefulWidget {
  const _CrossfadeLength({required this.seconds, required this.onChosen, super.key});

  final int seconds;
  final ValueChanged<int> onChosen;

  @override
  State<_CrossfadeLength> createState() => _CrossfadeLengthState();
}

class _CrossfadeLengthState extends State<_CrossfadeLength> {
  double? _held;

  @override
  Widget build(BuildContext context) {
    return LevelSlider(
      title: 'Length',
      value: _held ?? widget.seconds.toDouble(),
      min: CrossfadeChoice.minSeconds.toDouble(),
      max: CrossfadeChoice.maxSeconds.toDouble(),
      shown: (v) => '${v.round()} s',
      spoken: (v) => v.round() == 1 ? '1 second' : '${v.round()} seconds',
      onChanged: (v) => setState(() => _held = v),
      onChangeEnd: (v) {
        setState(() => _held = null);
        widget.onChosen(v.round());
      },
    );
  }
}

/// One slider in a tonal card: its name and value above (they wrap with large text), the
/// slider below, a stop at every step. Tab reaches it; the arrow keys move it; a screen
/// reader hears its name and value ("Length, 6 seconds").
class LevelSlider extends StatelessWidget {
  const LevelSlider({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.shown,
    required this.spoken,
    required this.onChanged,
    this.spokenTitle,
    this.onChangeEnd,
    super.key,
  });

  final String title;

  /// What a screen reader says for the title, when it differs ("1 kilohertz" for "1 kHz").
  final String? spokenTitle;
  final double value;
  final double min;
  final double max;
  final String Function(double value) shown;
  final String Function(double value) spoken;

  /// Called with whole steps only.
  final ValueChanged<double> onChanged;

  /// Called once, when the slider is let go.
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final grid = EncoreSpace.grid;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: grid * 2, vertical: grid / 4),
      child: Material(
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(EncoreSpace.card)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(grid * 2, grid * 1.5, grid * 2, grid / 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The slider says both to a screen reader.
              ExcludeSemantics(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: grid,
                  children: [
                    Text(title, style: type.listRowTitle.copyWith(color: scheme.onSurface)),
                    Text(shown(value), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              MergeSemantics(
                child: Semantics(
                  label: spokenTitle ?? title,
                  child: Slider(
                    value: value.clamp(min, max),
                    min: min,
                    max: max,
                    divisions: (max - min).round(),
                    semanticFormatterCallback: spoken,
                    onChanged: (v) {
                      final step = v.roundToDouble();
                      if (step != value) onChanged(step);
                    },
                    onChangeEnd: onChangeEnd == null ? null : (v) => onChangeEnd!(v.roundToDouble()),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings > Playback and lyrics > Equalizer.
class EqualizerPage extends ConsumerWidget {
  const EqualizerPage({super.key});

  /// Two columns of bands from this width.
  static const twoColumns = 560.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final elsewhere = ref.watch(handoffProvider.select((h) => h.controlled?.name));
    return ValueListenableBuilder<EqChoice>(
      valueListenable: player.equalizer,
      builder: (context, choice, _) {
        void choose(EqChoice c) => player.setEqualizer(c);
        // Moving a band turns the equalizer on, and makes the curve Custom.
        void band(int i, double db) {
          final gains = [...choice.gainsDb]..[i] = db;
          choose(choice.copyWith(on: true, preset: EqPreset.custom, custom: gains));
        }

        Widget slider(int i) => LevelSlider(
              key: Key('eq-band-$i'),
              title: EqBands.name(i),
              spokenTitle: EqBands.spoken(i),
              value: choice.gainsDb[i],
              min: EqBands.minDb,
              max: EqBands.maxDb,
              shown: dbText,
              spoken: dbSpoken,
              onChanged: (db) => band(i, db),
            );

        final grid = EncoreSpace.grid;
        return SettingsPage(
          title: 'Equalizer',
          children: [
            const SettingsNote('For sound played on this computer'),
            // Music playing elsewhere isn't changed by this page: say so where it matters.
            if (elsewhere != null) _Elsewhere(name: elsewhere),
            SettingsSwitch(
              'Equalizer',
              key: const Key('eq-switch'),
              line: eqSummary(choice),
              value: choice.on,
              onChanged: (on) => choose(choice.copyWith(on: on)),
            ),
            _CurveCard(gainsDb: choice.gainsDb, preampDb: choice.preampDb, on: choice.on),
            const SettingsGroup('Presets'),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: grid * 2),
              child: Wrap(
                spacing: grid,
                runSpacing: grid,
                children: [
                  for (final p in EqPreset.values)
                    FilterChip(
                      key: Key('eq-preset-${p.id}'),
                      label: Text(p.label),
                      selected: choice.on && choice.preset == p,
                      onSelected: (_) => choose(choice.copyWith(on: true, preset: p)),
                    ),
                ],
              ),
            ),
            const SettingsGroup('Bands'),
            LayoutBuilder(
              builder: (context, size) {
                final columns = size.maxWidth >= twoColumns ? 2 : 1;
                final per = (EqBands.count + columns - 1) ~/ columns;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var col = 0; col < columns; col++)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = col * per; i < EqBands.count && i < (col + 1) * per; i++) slider(i),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
            const SettingsGroup('Preamp'),
            LevelSlider(
              key: const Key('eq-preamp'),
              title: 'Preamp',
              value: choice.preampDb,
              min: EqBands.minDb,
              max: EqBands.maxDb,
              shown: dbText,
              spoken: dbSpoken,
              onChanged: (db) => choose(choice.copyWith(on: true, preampDb: db)),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: grid * 2, vertical: grid),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  key: const Key('eq-reset'),
                  onPressed: () => choose(choice.copyWith(preset: EqPreset.flat, custom: EqBands.flat, preampDb: 0)),
                  child: const Text('Reset to flat'),
                ),
              ),
            ),
            const SettingsNote(
              'Changes are heard at once. When bands go up, the whole curve comes down by as much, so the music '
              'never clips. Saved on this computer.',
            ),
          ],
        );
      },
    );
  }
}

/// "Music is playing on …": this page changes only what plays here.
class _Elsewhere extends StatelessWidget {
  const _Elsewhere({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grid = EncoreSpace.grid;
    return Padding(
      key: const Key('eq-elsewhere'),
      padding: EdgeInsets.symmetric(horizontal: grid * 2, vertical: grid),
      child: Material(
        color: scheme.tertiaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(EncoreSpace.card)),
        child: Padding(
          padding: EdgeInsets.all(grid * 2),
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded, color: scheme.onTertiaryContainer),
              SizedBox(width: grid * 2),
              Expanded(
                child: Text(
                  "Music is playing on $name. The equalizer changes only what plays on this computer, so you won't "
                  'hear it there.',
                  style: EncoreType.of(context).body.copyWith(color: scheme.onTertiaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The curve the bands make, from 20 Hz to 20 kHz with 0 dB across the middle. Only a
/// picture: the sliders say every value.
class _CurveCard extends StatelessWidget {
  const _CurveCard({required this.gainsDb, required this.preampDb, required this.on});

  final List<double> gainsDb;
  final double preampDb;
  final bool on;

  static const height = 120.0;
  static const points = 96;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final curve = EqCurve(gainsDb, preampDb);
    final grid = EncoreSpace.grid;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: grid * 2, vertical: grid),
      child: Material(
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(EncoreSpace.card)),
        child: Padding(
          padding: EdgeInsets.all(grid * 2),
          child: ExcludeSemantics(
            child: SizedBox(
              height: height - grid * 4,
              child: CustomPaint(
                key: const Key('eq-curve'),
                painter: _CurvePainter(
                  [for (final hz in curve.grid(points)) curve.responseDb(hz)],
                  line: on ? scheme.primary : scheme.outline,
                  zero: scheme.outlineVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.db, {required this.line, required this.zero});

  final List<double> db;
  final Color line;
  final Color zero;

  /// The card's height is ±12 dB.
  static const rangeDb = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = zero);
    final path = Path();
    for (var i = 0; i < db.length; i++) {
      final x = size.width * i / (db.length - 1);
      final y = mid - (db[i] / rangeDb).clamp(-1.0, 1.0) * mid;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.line != line || old.zero != zero || !listEquals(old.db, db);
}
