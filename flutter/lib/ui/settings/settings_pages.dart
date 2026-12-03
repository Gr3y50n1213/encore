import 'dart:async';
import 'dart:io';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart' show LicenseEntry, LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_controller.dart';
import '../../desktop/window_control.dart';
import '../../player/audio_effects.dart';
import '../app_mark.dart';
import '../components.dart';
import '../lyrics_view.dart';
import '../material.dart';
import '../player_pane.dart';
import '../sleep_timer.dart';
import 'audio_pages.dart';
import 'common.dart';

/// The app's own look: the system's, light or dark.
class ThemeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.values.asNameMap()[ref.read(preferencesProvider).theme] ?? ThemeMode.system;

  void set(ThemeMode mode) {
    ref.read(preferencesProvider).theme = mode.name;
    state = mode;
  }
}

final themeModeProvider = NotifierProvider<ThemeController, ThemeMode>(ThemeController.new);

/// Whether the app moves: as the computer says ("system"), always, or never.
class MotionController extends Notifier<String> {
  @override
  String build() => ref.read(preferencesProvider).motion;

  void set(String motion) {
    ref.read(preferencesProvider).motion = motion;
    state = motion;
  }
}

final motionProvider = NotifierProvider<MotionController, String>(MotionController.new);

/// Settings' pages: the name, what is there, the icon and the way to it.
const settingsPages = [
  ('Profiles', 'Switch, PINs and Guest', Icons.people_alt_outlined, '/settings/profiles'),
  ('Servers', 'Media servers, the companion server and devices', Icons.dns_outlined, '/settings/servers'),
  ('Playback and lyrics', 'Volume normalization, equalizer, crossfade, quality, online lyrics',
      Icons.play_circle_outline_rounded,
      '/settings/playback'),
  ('Downloads', 'Saved music and offline', Icons.download_for_offline_outlined, '/downloads'),
  ('Mixes and suggestions', 'Made for you, Not interested, removed songs', Icons.auto_awesome_outlined,
      '/settings/suggestions'),
  ('Your recap', 'Your year and your months in music', Icons.celebration_outlined, '/recap'),
  ('Privacy and data', 'Learning, explicit songs, export and delete', Icons.shield_outlined, '/settings/privacy'),
  ('Appearance', 'Light, dark or the system’s', Icons.palette_outlined, '/settings/appearance'),
  ('About', 'Version and licences', Icons.info_outline_rounded, '/settings/about'),
];

/// The settings on those pages, by name, for the search.
const _settings = {
  '/settings/profiles': ['Add a profile', 'Guest mode', 'Change picture', 'Set a PIN', 'Rename'],
  '/settings/servers': [
    'Add server', 'Sync library', 'Sign in a TV', 'Choose libraries', 'Encore companion server', 'Devices',
  ],
  '/settings/playback': [
    'Volume normalization', 'Equalizer', 'Crossfade', 'Streaming quality', 'Sleep timer', 'Find lyrics online',
    'Show lyrics by default',
    'Word-by-word highlighting', 'Translation', 'Romanization', 'Text size',
  ],
  '/downloads': ['Download quality', 'Storage limit', 'Download Liked Songs', 'Smart downloads', 'Remove all downloads'],
  '/settings/suggestions': [
    'Made for you', 'New mixes from', 'Adventurousness', 'Sound analysis', 'Not interested', 'Removed from library',
    'Reset suggestions',
  ],
  '/recap': ['Delete past recaps'],
  '/settings/privacy': [
    'Learn from my listening', 'Private listening', 'Sync listening to my server', 'Household learning',
    'Hide explicit songs', 'Export my data', 'Back up this profile', 'Restore from a backup',
    'Clear listening history', 'What this app connects to', 'Delete profile everywhere',
  ],
  '/settings/appearance': ['Theme', 'Motion'],
  '/settings/about': ['Licences'],
};

/// Settings: the list of its pages, and a search of every setting by name (board 17).
class SettingsHome extends ConsumerStatefulWidget {
  const SettingsHome({super.key});

  @override
  ConsumerState<SettingsHome> createState() => _SettingsHomeState();
}

class _SettingsHomeState extends ConsumerState<SettingsHome> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    bool matches(String name) => name.toLowerCase().contains(query);
    Widget row(String title, String line, IconData icon, String path, {Key? key}) =>
        SettingsRow(title, key: key, line: line, icon: icon, onTap: () => unawaited(context.push(path)));
    final found = <Widget>[
      for (final (title, line, icon, path) in settingsPages) ...[
        if (query.isEmpty || matches(title)) row(title, line, icon, path),
        if (query.isNotEmpty)
          for (final name in _settings[path] ?? const <String>[])
            if (matches(name)) row(name, title, icon, path, key: ValueKey('found-$name')),
      ],
    ];
    return SettingsPage(
      title: 'Settings',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            key: const Key('settings-search'),
            decoration: InputDecoration(
              hintText: 'Search settings',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        ...found,
        if (found.isEmpty) const SettingsNote('No setting has that name.'),
      ],
    );
  }
}

class PlaybackPage extends ConsumerStatefulWidget {
  const PlaybackPage({super.key});

  @override
  ConsumerState<PlaybackPage> createState() => _PlaybackPageState();
}

class _PlaybackPageState extends ConsumerState<PlaybackPage> {
  Encore get _core => ref.read(coreProvider);

  Future<void> _change(FutureOr<void> Function() call) async {
    await run(ref, call);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final quality = tryRead(() => _core.streamQuality(network: Network.wifi));
    final lyrics = tryRead(_core.onlineLyrics);
    return SettingsPage(
      title: 'Playback and lyrics',
      children: [
        const SettingsGroup('Playback'),
        PlayerSelect<bool>(
          player: player,
          select: (s) => s.normalise,
          builder: (context, normalise) => SettingsSwitch(
            'Volume normalization',
            line: 'Evens out loud and quiet songs, from the next song',
            value: normalise,
            onChanged: player.setNormalise,
          ),
        ),
        // ADR windows-0010: the equalizer's page, and crossfade's rows.
        ValueListenableBuilder<EqChoice>(
          valueListenable: player.equalizer,
          builder: (context, eq, _) => SettingsRow(
            'Equalizer',
            key: const Key('equalizer-row'),
            line: eqSummary(eq),
            icon: Icons.equalizer_rounded,
            onTap: () => unawaited(context.push('/settings/equalizer')),
          ),
        ),
        CrossfadeRows(player: player),
        if (quality != null)
          SettingsChoice<StreamQuality>(
            'Streaming quality',
            value: quality,
            choices: qualityWords,
            onChanged: (q) => unawaited(_change(() => _core.setStreamQuality(network: Network.wifi, quality: q))),
          ),
        ValueListenableBuilder<SleepTimer?>(
          valueListenable: player.sleepTimer,
          builder: (context, timer, _) => SettingsRow(
            'Sleep timer',
            line: timer == null ? 'Off' : sleepSummary(context, timer),
            icon: Icons.bedtime_outlined,
            onTap: () => unawaited(showSleepTimer(context)),
          ),
        ),
        const SettingsGroup('Lyrics'),
        if (lyrics != null) ...[
          SettingsSwitch(
            'Find lyrics online',
            line: lyrics.privacy,
            value: lyrics.enabled,
            onChanged: (on) => unawaited(_change(() => _core.setOnlineLyrics(enabled: on))),
          ),
          if (lyrics.state == OnlineLyricsState.needsCompanion)
            const SettingsNote('Needs a companion server: connect one under Servers.'),
        ],
        ..._lyricsRows(),
      ],
    );
  }

  /// Board 17, Lyrics: what the lyrics view shows, in the Android app's words.
  List<Widget> _lyricsRows() {
    final look = ref.watch(lyricsLookProvider);
    final looks = ref.read(lyricsLookProvider.notifier);
    final kept = ref.read(preferencesProvider);
    return [
      SettingsSwitch(
        'Show lyrics by default',
        line: 'Now Playing and the side pane open on the lyrics',
        value: kept.lyricsByDefault,
        onChanged: (on) {
          kept.lyricsByDefault = on;
          ref.read(paneTabProvider.notifier).show(on ? PaneTab.lyrics : PaneTab.upNext);
          setState(() {});
        },
      ),
      SettingsSwitch(
        'Word-by-word highlighting',
        line: 'Where the lyrics time each word',
        value: look.words,
        onChanged: (on) => looks.set(look.copyWith(words: on)),
      ),
      SettingsSwitch(
        'Translation',
        line: 'Under each line, where the lyrics have one',
        value: look.translation,
        onChanged: (on) => looks.set(look.copyWith(translation: on)),
      ),
      SettingsSwitch(
        'Romanization',
        line: 'Under each line, where the lyrics have it',
        value: look.romanization,
        onChanged: (on) => looks.set(look.copyWith(romanization: on)),
      ),
      SettingsChoice<String>(
        'Text size',
        value: look.size,
        choices: const {'small': 'Small', 'standard': 'Standard', 'large': 'Large'},
        onChanged: (size) => looks.set(look.copyWith(size: size)),
      ),
    ];
  }
}

const qualityWords = {
  StreamQuality.original: 'Original',
  StreamQuality.high: 'High',
  StreamQuality.normal: 'Normal',
  StreamQuality.dataSaver: 'Data saver',
};

class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsPage(
      title: 'Appearance',
      children: [
        SettingsChoice<ThemeMode>(
          'Theme',
          value: ref.watch(themeModeProvider),
          choices: const {
            ThemeMode.system: 'Same as the system',
            ThemeMode.light: 'Light',
            ThemeMode.dark: 'Dark',
          },
          onChanged: ref.read(themeModeProvider.notifier).set,
        ),
        ValueListenableBuilder<bool>(
          valueListenable: ref.watch(windowControlProvider).animationsOff,
          builder: (context, off, _) => SettingsChoice<String>(
            'Motion',
            line: off && ref.watch(motionProvider) == 'system'
                ? 'This computer has animations turned off, so the progress line stays flat and long names are cut off'
                : 'The wavy progress line, scrolling names and other movement',
            value: ref.watch(motionProvider),
            choices: const {'system': 'Same as the system', 'on': 'On', 'off': 'Off'},
            onChanged: ref.read(motionProvider.notifier).set,
          ),
        ),
        if (ref.watch(windowControlProvider).features.value.tray)
          StatefulBuilder(
            builder: (context, redraw) => SettingsSwitch(
              'Notification area icon',
              line: 'A menu beside the clock with Play, Next, Previous and Quit',
              value: ref.read(preferencesProvider).trayIcon,
              onChanged: (on) {
                ref.read(preferencesProvider).trayIcon = on;
                unawaited(ref.read(windowControlProvider).setTray(on));
                redraw(() {});
              },
            ),
          ),
      ],
    );
  }
}

bool _licencesAdded = false;

/// The Rust crates' licence texts, written into the app's data folder by the build
/// (tools/desktop/rust_licences.py).
File rustLicences([String? executable]) =>
    File('${File(executable ?? Platform.resolvedExecutable).parent.path}/data/RUST_LICENSES.txt');

/// That file's entries: a "crates:" line, an empty line and a text, divided by lines
/// of equals signs.
List<LicenseEntry> parseRustLicences(String all) {
  final entries = <LicenseEntry>[];
  for (final part in all.split(RegExp(r'^={72}$', multiLine: true))) {
    final text = part.trim();
    if (!text.startsWith('crates: ')) continue;
    final end = text.indexOf('\n');
    if (end < 0) continue;
    final names = text.substring('crates: '.length, end).split(', ');
    entries.add(LicenseEntryWithLineBreaks(names, text.substring(end).trim()));
  }
  return entries;
}

/// The bundled font, the app's own lists and the core's crates join Flutter's licence
/// page.
void addLicences() {
  if (_licencesAdded) return;
  _licencesAdded = true;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Inter'], await rootBundle.loadString('assets/licenses/Inter-OFL.txt'));
    yield LicenseEntryWithLineBreaks(const ['Encore'], await rootBundle.loadString('THIRD_PARTY_LICENSES.md'));
    final crates = rustLicences();
    if (await crates.exists()) {
      for (final entry in parseRustLicences(await crates.readAsString())) {
        yield entry;
      }
    }
  });
}

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appProvider);
    return SettingsPage(
      title: 'About',
      children: [
        SettingsRow(app.appName, line: 'Core version ${app.coreVersion}', leading: const AppMark(size: 24)),
        SettingsRow(
          'Licences',
          line: 'The open-source software in this app',
          icon: Icons.description_outlined,
          onTap: () {
            addLicences();
            showLicensePage(context: context, applicationName: app.appName, useRootNavigator: true);
          },
        ),
        const SettingsNote(
          'No accounts, no ads, no tracking. The app talks to your own servers; "What this app connects to" under Privacy and data lists every address.',
        ),
      ],
    );
  }
}
