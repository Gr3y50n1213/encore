// The recap, full window (the Android app's ui/recap/RecapStory.kt, ADR
// android-0020), with the story's rules as a computer has them: a click on the left
// 35 % goes back and elsewhere forward, Left and Right step, Space pauses, Escape
// closes, holding the mouse pauses and hides the top row, and the story resumes
// where it was left for 30 days. Nothing moves or sounds on behind another window.
import 'dart:async';
import 'dart:io';

import 'package:encore_core/encore_core.dart';
import 'package:encore_core/encore_tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:go_router/go_router.dart';

import '../../core/app_controller.dart';
import '../../core/hemisphere.dart';
import '../../player/recap_snippet.dart';
import '../../recap/document.dart';
import '../../recap/library.dart';
import '../../recap/pages.dart';
import '../../recap/saver.dart';
import '../../theme/encore_theme.dart';
import '../frame_clock.dart';
import '../material.dart';
import '../seen.dart';
import '../settings/common.dart' show tryRead;
import '../title_bar.dart' show titleSkinProvider;
import '../toast.dart';
import 'parts.dart';
import 'screens.dart';

class RecapStory extends ConsumerStatefulWidget {
  const RecapStory({required this.year, this.month, super.key});

  final int year;
  final int? month;

  @override
  ConsumerState<RecapStory> createState() => RecapStoryState();
}

class RecapStoryState extends ConsumerState<RecapStory> with Seen {
  RecapView? _view;
  String? _problem;
  int _index = 0;

  /// The screen a story resumed at, where "Start over" is offered.
  int _resumedAt = 0;

  /// The current screen's time, 0 to 1, and its wave.
  final _frame = ValueNotifier<StoryFrame>((progress: 0, phase: 0));
  double _progress = 0;
  double _phase = 0;
  int _ticks = 0;
  bool _ticking = false;

  bool _held = false;
  bool _hidden = false;
  bool _paused = false;

  /// The song the listener chose on this screen.
  String? _picked;

  /// Once real music was started from here, screens stop playing songs over it.
  bool _musicStarted = false;
  late bool _soundOn = ref.read(preferencesProvider).recapSound;
  SnippetAsk? _wanted;
  bool _saving = false;
  bool _saved = false;
  bool _savingPicture = false;

  bool _still = false;
  bool _accessible = false;
  bool _syncAsked = false;

  /// This press is still short enough to be a click.
  bool _quick = false;

  /// The screen has been up long enough for a click to count.
  bool _armed = false;
  Timer? _quickTimer;
  Timer? _hideTimer;
  Timer? _guardTimer;

  final _focus = FocusNode(debugLabel: 'recap', skipTraversal: true);
  late final RecapSnippet _snippet;
  late final Toaster _toast;
  late final ValueNotifier<({Object owner, ThemeData theme})?> _titleSkin;
  double _toastUnder = 0;

  /// For tests: the screen showing and its time so far.
  int get index => _index;
  double get progress => _progress;
  bool get ticking => _ticking;

  /// How high Share's buttons and dots reach.
  static const _overShare = 120.0;

  Encore get _core => ref.read(coreProvider);

  RecapPage? get _page => _view == null || _view!.pages.isEmpty ? null : _view!.pages[_index];

  @override
  void initState() {
    super.initState();
    _snippet = RecapSnippet(ref.read(coreProvider), ref.read(playerProvider), ref.read(audioBackendProvider));
    _snippet.state.addListener(_heard);
    _toast = ref.read(toastProvider);
    _toastUnder = _toast.under;
    _titleSkin = ref.read(titleSkinProvider);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _accessible = MediaQuery.accessibleNavigationOf(context);
    _sync();
  }

  @override
  void seenChanged() => _sync();

  @override
  void dispose() {
    FrameClock.remove(_tick);
    _quickTimer?.cancel();
    _hideTimer?.cancel();
    _guardTimer?.cancel();
    _snippet.state.removeListener(_heard);
    // After the tree has settled: carrying on the music tells the player bar.
    scheduleMicrotask(_snippet.close);
    _toast.under = _toastUnder;
    // After the tree has settled, as the title bar rebuilds with it.
    scheduleMicrotask(() => _wear(null));
    _focus.dispose();
    _frame.dispose();
    super.dispose();
  }

  /// A message at the window's foot: there is no player bar here. [above] lifts it
  /// clear of buttons that stay at the foot (Share's).
  void _say(String message, {Duration duration = Toaster.stays, double above = 0}) {
    _toast
      ..under = above
      ..show(message, duration: duration);
  }

  void _heard() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ loading

  Future<void> _load() async {
    final core = _core;
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    // The core wants the design packs an app draws; the screens ignore the answer.
    final packs = EncoreTokens.recap.variation.packsAtLaunch;
    final month = widget.month;
    try {
      final json = month == null
          ? await core.recap(year: widget.year, packs: packs, southern: southernHere, utcOffsetMinutes: offset)
          : await core.recapMonth(
              year: widget.year, month: month, packs: packs, southern: southernHere, utcOffsetMinutes: offset);
      final view = RecapView(Recap.parse(json, year: widget.year, month: month));
      // Where this profile stopped, on any device. A month keeps no place.
      final place = month == null ? tryRead(() => core.recapProgress(year: widget.year)) : null;
      if (!mounted) return;
      var at = 0;
      if (place != null) {
        at = RecapRules.resumeIndex(
          place.card,
          place.updatedUtcMs,
          DateTime.now().millisecondsSinceEpoch,
          finished: place.finished && place.card >= RecapPages.finishedFrom(view.pages),
          count: view.pages.length,
        );
      }
      // The plays seen, for Home's "more plays since you last looked" (board 41).
      if (month == null) {
        final profile = ref.read(appProvider).profileId;
        if (profile != null) ref.read(preferencesProvider).setRecapPlays(profile, widget.year, view.recap.plays);
        ref.read(recapLookedProvider.notifier).bump();
      }
      setState(() {
        _view = view;
        _index = at;
        _resumedAt = at;
      });
      if (view.pages.isEmpty) return;
      _arrived();
      await _loadArt(view);
    } on ApiError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on FormatException {
      if (mounted) setState(() => _problem = "This recap couldn't be read.");
    }
  }

  /// The screens show at once; the library's answers and the pictures arrive after.
  Future<void> _loadArt(RecapView first) async {
    final core = _core;
    final store = ref.read(artworkStoreProvider);
    RecapLibrary library;
    try {
      library = await loadRecapLibrary(core, first);
    } on Object {
      library = const RecapLibrary(ready: true);
    }
    if (!mounted) return;
    final view = _view!.copyWith(library: library);
    setState(() => _view = view);
    _sync();
    await loadRecapPictures(store, core, view, (pictures) {
      if (mounted) setState(() => _view = _view!.copyWith(pictures: pictures));
    });
  }

  // ------------------------------------------------------------ the story

  /// A screen has just come up.
  void _arrived() {
    _progress = 0;
    _frame.value = (progress: 0, phase: _phase);
    _armed = false;
    _guardTimer?.cancel();
    _guardTimer = Timer(RecapRules.firstTapIgnored, () => _armed = true);
    final view = _view!;
    if (widget.month == null) {
      // Every screen is kept, so another device resumes here; Share finishes it.
      final finished = _index >= RecapPages.finishedFrom(view.pages);
      tryRead(() => _core.setRecapProgress(year: widget.year, card: _index, finished: finished));
      // Home's card drops its New dot.
      if (finished) {
        scheduleMicrotask(() {
          if (mounted) ref.read(recapLookedProvider.notifier).bump();
        });
      }
    }
    _sync();
  }

  void _go(int to) {
    final view = _view;
    if (view == null || view.pages.isEmpty) return;
    setState(() {
      _index = to.clamp(0, view.pages.length - 1).toInt();
      _paused = false;
      _picked = null;
    });
    _focus.requestFocus();
    _arrived();
  }

  void _next() {
    final view = _view;
    if (view != null && _index < view.pages.length - 1) _go(_index + 1);
  }

  /// Back a screen; on the first, it starts again.
  void _previous() => _go(_index - 1);

  /// Starts and stops the screen's clock and sound, after whatever is going on now.
  void _sync() {
    if (_syncAsked) return;
    _syncAsked = true;
    scheduleMicrotask(() {
      _syncAsked = false;
      if (mounted) _apply();
    });
  }

  SnippetAsk? _own(RecapView view) => snippetFor(
        view.pages[_index],
        artistSong: view.library.artistSong,
        albumSong: view.library.albumSong,
      );

  SnippetAsk _askFor(String key) {
    final songs = _view?.page<SongsPageData>();
    return SnippetAsk(key, songs?.top.first.key == key ? songs?.snippetStartMs : null);
  }

  SnippetAsk? _ask(RecapView view) {
    final picked = _picked;
    return picked == null ? _own(view) : _askFor(picked);
  }

  void _apply() {
    final view = _view;
    final page = _page;
    if (view == null || page == null) return;
    // Moves on by itself after a timed screen's seconds: not with a screen reader,
    // while held, paused, behind another window, or once songs are being chosen.
    final choosing = page is SongsPageData && _picked != null;
    _run(front && !_held && !_paused && !_accessible && !choosing && page.seconds != null);
    _snippet.setPaused(!front || _held || _paused);
    // With a screen reader nothing plays by itself over it; a chosen song does.
    final ask = _ask(view);
    final wanted = _soundOn && (_picked != null || (!_accessible && !_musicStarted)) ? ask : null;
    if (wanted != _wanted) {
      _wanted = wanted;
      _snippet.show(wanted);
    }
  }

  void _run(bool run) {
    if (run == _ticking) return;
    _ticking = run;
    if (run) {
      FrameClock.add(_tick);
    } else {
      FrameClock.remove(_tick);
    }
  }

  void _tick() {
    final seconds = _page?.seconds;
    if (seconds == null) return _run(false);
    const step = FrameClock.frame;
    _progress += step.inMilliseconds / RecapRules.cardMillis(seconds);
    if (_progress >= 1) {
      _progress = 1;
      _run(false);
      _next();
      return;
    }
    if (!_still) _phase = (_phase + 18 * step.inMilliseconds / 1000) % 18;
    // With motion off the bar only fills, in half-second steps.
    if (!_still || ++_ticks % 10 == 0) _frame.value = (progress: _progress, phase: _phase);
  }

  // ------------------------------------------------------------ what buttons do

  void _toggleSound() {
    setState(() {
      _soundOn = !_soundOn;
      if (_soundOn) _musicStarted = false;
    });
    ref.read(preferencesProvider).recapSound = _soundOn;
    _sync();
  }

  void _hear(String key) {
    final view = _view;
    if (view == null) return;
    final current = _picked ?? _own(view)?.songKey;
    if (current == key && _soundOn && !_paused && _snippet.state.value == SnippetState.playing) {
      setState(() => _paused = true);
      _sync();
      return;
    }
    if (!_soundOn) ref.read(preferencesProvider).recapSound = true;
    setState(() {
      _soundOn = true;
      _paused = false;
      _picked = key;
    });
    // Asking again plays a finished snippet once more.
    _wanted = _askFor(key);
    _snippet
      ..setPaused(!front)
      ..show(_wanted);
    _sync();
  }

  void _startMusic(List<Song> songs, int at, StartedFrom from, String label, {String? contextId, bool shuffle = false}) {
    if (songs.isEmpty) return;
    setState(() {
      _musicStarted = true;
      _picked = null;
    });
    _wanted = null;
    _snippet.stop(resume: false);
    ref.read(playerProvider).playSongs(songs, at, from, contextId: contextId, shuffle: shuffle);
    _say('Playing $label');
    _sync();
  }

  void _playAlbum() {
    final view = _view;
    final album = view?.page<AlbumPageData>()?.album;
    if (view == null || album == null) return;
    _startMusic(view.library.albumSongs, 0, StartedFrom.album, album.name, contextId: view.library.albumId?.toString());
  }

  String _playlistName(RecapView view) {
    final closer = view.page<PlaylistPageData>()?.closer;
    return closer == null ? '' : RecapWords.playlistTitle(view.recap, closer);
  }

  void _playPlaylist(int at, {bool shuffle = false}) {
    final view = _view;
    if (view == null) return;
    final songs = [for (final (_, song) in view.library.playlist) song];
    _startMusic(songs, at, StartedFrom.other, _playlistName(view), shuffle: shuffle);
  }

  /// The Top Songs playlist into the library. A song the keys miss is looked for by
  /// its title and artist, where the recap names it; what can't be found is left out.
  void _savePlaylist() {
    final view = _view;
    final closer = view?.page<PlaylistPageData>()?.closer;
    if (view == null || closer == null || _saving || _saved) return;
    setState(() => _saving = true);
    try {
      final named = <String, SongEntry>{
        for (final s in view.page<SongsPageData>()?.top ?? const <SongEntry>[]) s.key: s,
        for (final s in view.recap.detailSongs) s.key: s,
      };
      final ids = <int>{};
      for (final key in closer.songKeys) {
        var id = view.library.songs[key]?.id;
        final entry = named[key];
        if (id == null && entry != null) {
          final title = entry.title.toLowerCase();
          final artist = entry.artist.toLowerCase();
          id = _core
              .search(query: entry.title)
              .songs
              .where((s) => s.title.toLowerCase() == title && s.artist.toLowerCase().startsWith(artist))
              .firstOrNull
              ?.id;
        }
        if (id != null) ids.add(id);
      }
      if (ids.isEmpty) {
        _say('None of these songs are in your library now');
      } else {
        final name = _playlistName(view);
        final edit = _core.addTo(
          target: const DropTarget(kind: DropTargetKind.newPlaylist),
          songIds: Int64List.fromList(ids.toList()),
          allowDuplicates: false,
        );
        final playlist = edit.playlistId;
        if (playlist != null) tryRead(() => _core.renamePlaylist(playlistId: playlist, name: name));
        ref.read(playlistsProvider.notifier).bump();
        final wanted = closer.songKeys.length;
        _saved = true;
        _say(ids.length >= wanted
            ? 'Saved $name to your library'
            : "Saved ${ids.length} of $wanted songs. The rest aren't in your library now.");
      }
    } on ApiError catch (e) {
      _say(e.message);
    }
    setState(() => _saving = false);
  }

  Future<void> _savePicture(SharePictureKind kind, Future<Uint8List?> Function() capture) async {
    final view = _view;
    if (view == null || _savingPicture) return;
    _savingPicture = true;
    final saver = ref.read(recapSaverProvider);
    final app = ref.read(appProvider).appName;
    try {
      final png = await capture();
      if (png == null) {
        _say("Couldn't make the picture", above: _overShare);
        return;
      }
      final saved = await saver.save('$app ${view.recap.label} ${kind.name}.png', png);
      if (saved == null) return;
      // A path takes longer to read.
      _say(
        saved.chosen ? 'Picture saved' : 'Saved to ${saved.path}',
        duration: saved.chosen ? Toaster.stays : const Duration(seconds: 12),
        above: _overShare,
      );
    } on IOException {
      _say("Couldn't save the picture", above: _overShare);
    } finally {
      _savingPicture = false;
    }
  }

  void _toPlaylist() {
    final at = _view?.pages.indexWhere((p) => p is PlaylistPageData) ?? -1;
    if (at >= 0) _go(at);
  }

  void _close() => context.canPop() ? context.pop() : context.go('/home');

  // ------------------------------------------------------------ keys and the mouse

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (key == LogicalKeyboardKey.escape) {
      _close();
    } else if (key == LogicalKeyboardKey.arrowRight) {
      rtl ? _previous() : _next();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      rtl ? _next() : _previous();
    } else if (key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        final on = FocusManager.instance.primaryFocus;
        final control = on?.context;
        // On a button reached with Tab, Space presses it.
        if (on != node && control != null) {
          Actions.maybeInvoke(control, const ActivateIntent());
        } else {
          setState(() => _paused = !_paused);
          _sync();
        }
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _down(PointerDownEvent event) {
    if (event.buttons & kPrimaryButton == 0) return;
    _quick = true;
    _quickTimer?.cancel();
    _quickTimer = Timer(RecapRules.tapMax, () => _quick = false);
    _hideTimer?.cancel();
    _hideTimer = Timer(RecapRules.holdHides, () {
      if (_held && _page?.seconds != null) setState(() => _hidden = true);
    });
    setState(() => _held = true);
    _sync();
  }

  void _up() {
    if (!_held) return;
    _quickTimer?.cancel();
    _hideTimer?.cancel();
    setState(() {
      _held = false;
      _hidden = false;
    });
    _sync();
  }

  /// A click no button took: on a timed screen it steps through the story.
  void _tapped(double x, double width) {
    if (_page?.seconds == null || !_quick || !_armed) return;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    switch (RecapRules.tapZone(x, width, rtl: rtl)) {
      case RecapTap.back:
        _previous();
      case RecapTap.forward:
        _next();
    }
  }

  // ------------------------------------------------------------ drawing

  /// Gives the title bar the screen's colours, or with null gives it back.
  void _wear(ThemeData? theme) {
    if (theme != null) {
      _titleSkin.value = (owner: this, theme: theme);
    } else if (_titleSkin.value?.owner == this) {
      _titleSkin.value = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final what = widget.month == null ? '${widget.year}' : monthName(widget.month!);
    final Widget body;
    if (_problem case final problem?) {
      body = _Plain("Your $what couldn't be made", problem, _close);
    } else if (view == null) {
      body = Center(child: CircularProgressIndicator(semanticsLabel: 'Making your $what'));
    } else if (view.pages.isEmpty) {
      body = _Plain(
        'Your $what builds as you listen',
        view.recap.noneReason == 'off'
            ? 'Recap is off. Turn it on under Your recap.'
            : 'Play a few more songs and your recap appears here.',
        _close,
      );
    } else {
      final status = RecapStatus(
        still: _still || _accessible,
        accessible: _accessible,
        soundOn: _soundOn,
        hearing: _ask(view)?.songKey,
        sound: _snippet.state.value,
        paused: _paused,
        chromeHidden: _hidden,
        startOver: _resumedAt > 0 && _index == _resumedAt,
        saving: _saving,
        saved: _saved,
      );
      final actions = RecapActions(
        next: _next,
        previous: _previous,
        restart: () => _go(0),
        close: _close,
        toggleSound: _toggleSound,
        hear: _hear,
        playAlbum: _playAlbum,
        playPlaylist: ({required shuffle}) => _playPlaylist(0, shuffle: shuffle),
        playFrom: _playPlaylist,
        savePlaylist: _savePlaylist,
        savePicture: _savePicture,
        toPlaylist: _toPlaylist,
      );
      body = LayoutBuilder(
        builder: (context, constraints) => Listener(
          onPointerDown: _down,
          onPointerUp: (_) => _up(),
          onPointerCancel: (_) => _up(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (d) => _tapped(d.localPosition.dx, constraints.maxWidth),
            child: RecapScreen(
              view: view,
              index: _index,
              status: status,
              actions: actions,
              frame: _frame,
              snippet: _snippet.progress,
            ),
          ),
        ),
      );
    }
    // The title bar matches the screen while the story is the page on top. Said after
    // the frame, as it can't rebuild during one.
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    final skin = !onTop || view == null || view.pages.isEmpty || _problem != null
        ? null
        : RecapSkin.themeOf(view.tones(recapRoleOf(view.pages[_index])));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _wear(skin);
    });
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(body: body),
    );
  }
}

/// No story to show: a plain page with the reason and Close.
class _Plain extends StatelessWidget {
  const _Plain(this.title, this.line, this.onClose);

  final String title;
  final String line;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(title, textAlign: TextAlign.center, style: type.sectionHeader.copyWith(color: scheme.onSurface)),
            ),
            const SizedBox(height: 8),
            Text(line, textAlign: TextAlign.center, style: type.body.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 24),
            FilledButton(onPressed: onClose, child: const Text('Close')),
          ],
        ),
      ),
    );
  }
}
