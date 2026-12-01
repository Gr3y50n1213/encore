import 'dart:async';

import 'package:encore_core/encore_core.dart' hide TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'material.dart';
import 'toast.dart';

/// The clock time a timer ends, as the system writes it.
String clockTime(BuildContext context, int utcMs) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(utcMs)),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// "Music fades out at 23:30", "Music stops after this song".
String sleepSummary(BuildContext context, SleepTimer timer) => switch (timer.mode) {
      SleepTimerMode.minutes => 'Music fades out at ${clockTime(context, timer.endsAtUtcMs)}',
      SleepTimerMode.endOfSong => 'Music stops after this song',
      SleepTimerMode.endOfAlbum => 'Music stops after this album',
    };

/// Whole minutes until a timed end, rounded up; null when it ends with a song or an
/// album.
int? sleepMinutesLeft(SleepTimer timer, int nowUtcMs) => timer.mode == SleepTimerMode.minutes
    ? ((timer.endsAtUtcMs - nowUtcMs) / 60000).ceil().clamp(0, 999)
    : null;

/// The moon of a running timer with what is left on it: the minutes, or a dot when
/// it stops with a song or an album.
class SleepIcon extends StatefulWidget {
  const SleepIcon({required this.timer, required this.icon, super.key});

  final SleepTimer timer;
  final IconData icon;

  @override
  State<SleepIcon> createState() => _SleepIconState();
}

class _SleepIconState extends State<SleepIcon> {
  Timer? _tick;
  int? _shown;

  int? get _left => sleepMinutesLeft(widget.timer, DateTime.now().millisecondsSinceEpoch);

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_left != _shown) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final left = _shown = _left;
    return Badge(
      key: const Key('sleep-badge'),
      backgroundColor: scheme.primary,
      textColor: scheme.onPrimary,
      label: left == null ? null : Text('$left'),
      child: Icon(widget.icon),
    );
  }
}

/// Board 31: the sleep timer. Closing the dialog leaves a timer running.
Future<void> showSleepTimer(BuildContext context) =>
    showDialog<void>(context: context, builder: (context) => const _SleepTimerDialog());

class _Pick {
  const _Pick(this.label, this.mode, [this.minutes = 0]);

  final String label;
  final SleepTimerMode mode;
  final int minutes;

  SleepTimerSpec get spec => SleepTimerSpec(mode: mode, minutes: minutes);
}

const _picks = [
  _Pick('5 min', SleepTimerMode.minutes, 5),
  _Pick('10 min', SleepTimerMode.minutes, 10),
  _Pick('15 min', SleepTimerMode.minutes, 15),
  _Pick('30 min', SleepTimerMode.minutes, 30),
  _Pick('45 min', SleepTimerMode.minutes, 45),
  _Pick('60 min', SleepTimerMode.minutes, 60),
  _Pick('End of this song', SleepTimerMode.endOfSong),
  _Pick('End of this album', SleepTimerMode.endOfAlbum),
];

class _SleepTimerDialog extends ConsumerStatefulWidget {
  const _SleepTimerDialog();

  @override
  ConsumerState<_SleepTimerDialog> createState() => _SleepTimerDialogState();
}

class _SleepTimerDialogState extends ConsumerState<_SleepTimerDialog> {
  static const _add = 15;

  _Pick _pick = _picks[3];
  String? _problem;

  /// The time left moves each second.
  late final Timer _second = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _second;
  }

  @override
  void dispose() {
    _second.cancel();
    super.dispose();
  }

  void _done(PlayerController player, Object? made) {
    setState(() => _problem = made == null ? player.state.value.problem : null);
  }

  void _cancel(PlayerController player) {
    final toast = ref.read(toastProvider);
    final cancelled = player.cancelSleepTimer();
    Navigator.of(context).pop();
    if (cancelled == null) return;
    toast.show(
      'Timer cancelled',
      duration: const Duration(seconds: 5),
      actions: [
        ToastAction('Undo', () {
          if (player.restoreSleepTimer(cancelled) != null) toast.show('Sleep timer is back');
        }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<SleepTimer?>(
      valueListenable: player.sleepTimer,
      builder: (context, timer, _) {
        final now = DateTime.now().millisecondsSinceEpoch;
        Widget chips(bool Function(_Pick) selected, void Function(_Pick) chosen) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _picks)
                  ChoiceChip(label: Text(p.label), selected: selected(p), onSelected: (_) => chosen(p)),
              ],
            );
        return AlertDialog(
          key: const Key('sleep-timer'),
          title: const Text('Sleep timer'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (timer == null) ...[
                    Text(
                      _pick.mode == SleepTimerMode.minutes
                          ? 'Music fades out over the last 10 seconds.'
                          : 'Music stops after ${_pick.mode == SleepTimerMode.endOfSong ? 'this song' : 'this album'}.',
                      style: type.body.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    chips((p) => p == _pick, (p) => setState(() {
                          _pick = p;
                          _problem = null;
                        })),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: encoreButtonStyle(background: scheme.primary, foreground: scheme.onPrimary),
                      onPressed: () => _done(player, player.setSleepTimer(_pick.spec)),
                      child: Text(_pick.mode == SleepTimerMode.minutes ? 'Start for ${_pick.minutes} minutes' : 'Start'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _pick.mode == SleepTimerMode.minutes
                          ? 'Music pauses at ${clockTime(context, now + _pick.minutes * 60000)}'
                          : _pick.mode == SleepTimerMode.endOfSong
                              ? 'Music pauses when this song ends'
                              : 'Music pauses when this album ends',
                      textAlign: TextAlign.center,
                      style: type.caption.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ] else ...[
                    Text(sleepSummary(context, timer), style: type.body.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 8),
                    Semantics(
                      label: 'Sleep timer, ${formatTime(timer.endsAtUtcMs - now)} left',
                      excludeSemantics: true,
                      child: Text(
                        formatTime(timer.endsAtUtcMs - now),
                        key: const Key('sleep-left'),
                        textAlign: TextAlign.center,
                        style: type.displayTitle.copyWith(color: scheme.onSurface),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          style: encoreButtonStyle(background: scheme.primary, foreground: scheme.onPrimary),
                          onPressed: () => _done(player, player.extendSleepTimer(_add)),
                          child: const Text('Add $_add min'),
                        ),
                        FilledButton(
                          style: encoreButtonStyle(background: scheme.secondaryContainer, foreground: scheme.onSecondaryContainer),
                          onPressed: () => _cancel(player),
                          child: const Text('Cancel timer'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Change time', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 8),
                    chips((_) => false, (p) => _done(player, player.setSleepTimer(p.spec))),
                  ],
                  if (_problem case final problem?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(problem, style: type.caption.copyWith(color: scheme.error)),
                    ),
                ],
              ),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
        );
      },
    );
  }
}
