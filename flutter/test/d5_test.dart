// Stage D5 over the stand-in core: settings, profiles, the companion server, mixes,
// downloads, "Play on" and the recap.

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/core/downloads.dart';
import 'package:encore/core/handoff.dart';
import 'package:encore/core/hemisphere.dart';
import 'package:encore/ui/downloads_page.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/recap_charts.dart';
import 'package:encore/ui/recap_pages.dart';
import 'package:encore/ui/settings/settings_pages.dart' show parseRustLicences;
import 'package:encore_core/encore_core.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

Future<void> _go(WidgetTester tester, Harness app, String path) async {
  app.container.read(routerProvider).go(path);
  await Harness.settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await Harness.settle(tester);
  await tester.tap(finder);
  await Harness.settle(tester);
}

const _other = ProfileSummary(
  profileId: 'p2',
  displayName: 'Second',
  credentials: [CredentialKey(sourceId: 1, key: 'p2/1')],
  initials: 'S',
  locked: true,
  active: false,
  needsSignIn: false,
);

const _speaker = OutputDevice(
  deviceId: 'd2',
  name: 'Kitchen computer',
  platform: 'linux',
  thisDevice: false,
  state: DeviceState.playing,
  positionMs: 1000,
  volume: 0.5,
  privateListening: false,
  lastSeenUtcMs: 0,
);

CoreEvent _event(EventKind kind, {OutputDevice? device, HandoffInfo? handoff, RemoteCommand? command}) => CoreEvent(
      kind: kind,
      syncDone: 0,
      syncTotal: 0,
      device: device,
      handoff: handoff,
      remoteCommand: command,
    );

void main() {
  test('the seasons turn round in the south', () {
    expect(southern('en_AU.UTF-8', 'UTC'), isTrue);
    expect(southern('en-NZ', 'UTC'), isTrue);
    expect(southern('en_GB.UTF-8', 'Europe/London'), isFalse);
    expect(southern('en-US', 'New Zealand Standard Time'), isTrue);
    expect(southern('en-US', 'AUS Eastern Standard Time'), isTrue);
    expect(southern('C', 'Australia/Sydney'), isTrue);
    expect(southern('de_DE', 'W. Europe Standard Time'), isFalse);
  });

  test("the crates' licence file reads as entries", () {
    final line = '=' * 72;
    final entries = parseRustLicences('crates: a 1.0, b 2.0\n\nThe text.\n$line\ncrates: c 3.0\n\nAnother.\n');
    expect(entries.map((e) => e.packages.toList()), [
      ['a 1.0', 'b 2.0'],
      ['c 3.0'],
    ]);
    expect(entries.first.paragraphs.single.text, 'The text.');
  });

  testWidgets('Settings finds a setting by its name', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await _go(tester, app, '/settings');
    await tester.enterText(find.byKey(const Key('settings-search')), 'explicit');
    await Harness.settle(tester);
    expect(find.text('Appearance'), findsNothing);
    await _tap(tester, find.byKey(const ValueKey('found-Hide explicit songs')));
    expect(find.text('Export my data'), findsOneWidget);
  });

  testWidgets('settings lists its pages and each opens', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    for (final (path, seen) in const [
      ('/settings', 'Privacy and data'),
      ('/settings/profiles', 'Add a profile'),
      ('/settings/servers', 'Find on my network'),
      ('/settings/playback', 'Volume normalization'),
      ('/settings/suggestions', 'Reset suggestions'),
      ('/settings/not-interested', 'Not interested'),
      ('/settings/removed', 'Removed from library'),
      ('/settings/privacy', 'What this app connects to'),
      ('/settings/appearance', 'Theme'),
      ('/settings/about', 'Licences'),
      ('/downloads', 'Download quality'),
      ('/recap', 'Delete past recaps'),
    ]) {
      await _go(tester, app, path);
      expect(find.text(seen), findsWidgets, reason: path);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a locked profile asks for its PIN and a wrong one stays put', (tester) async {
    final app = Harness(signedIn: true);
    app.core.others = [_other];
    await app.pump(tester);
    await _go(tester, app, '/settings/profiles');
    await _tap(tester, find.text('Second'));
    await tester.enterText(find.byKey(const Key('ask-text')), '9999');
    await _tap(tester, find.text('Unlock'));
    expect(find.text('Wrong PIN'), findsOneWidget);
    expect(app.container.read(appProvider).profileId, 'p1');
    await _tap(tester, find.text('Second'));
    await tester.enterText(find.byKey(const Key('ask-text')), '1234');
    await _tap(tester, find.text('Unlock'));
    expect(app.core.log, containsAllInOrder(['unlock p2', 'switch p2 keep=false']));
    expect(app.container.read(appProvider).profileId, 'p2');
  });

  testWidgets('Guest starts and ends from Profiles', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await _go(tester, app, '/settings/profiles');
    await _tap(tester, find.text('Guest mode'));
    expect(find.text('Guest, nothing is saved'), findsOneWidget);
    await _tap(tester, find.text('Guest mode'));
    expect(app.core.log, containsAllInOrder(['startGuest', 'endGuest']));
  });

  testWidgets('a companion server is found and connected only when picked', (tester) async {
    final app = Harness(signedIn: true);
    app.core.found = const [FoundCompanion(url: 'https://companion.example.test', name: 'Example companion', version: '1.0.0')];
    await app.pump(tester);
    await _go(tester, app, '/settings/servers');
    await _tap(tester, find.text('Find on my network'));
    expect(app.core.log.where((l) => l.startsWith('connectCompanion')), isEmpty);
    await _tap(tester, find.widgetWithText(TextButton, 'Connect'));
    expect(app.core.log, contains('connectCompanion https://companion.example.test'));
    expect(find.text('Sync now'), findsOneWidget);
  });

  testWidgets('privacy switches reach the core, and clearing history can drop recaps', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await _go(tester, app, '/settings/privacy');
    await _tap(tester, find.text('Private listening'));
    await _tap(tester, find.text('Hide explicit songs'));
    await _tap(tester, find.text('Clear listening history'));
    await _tap(tester, find.text('Delete past recaps'));
    await _tap(tester, find.text('Clear history'));
    expect(app.core.log, containsAll(['private true', 'explicit true ', 'clearHistory', 'deletePastRecaps']));
    expect(find.text('3 plays deleted'), findsOneWidget);
  });

  testWidgets('removed songs go back, and Made for you turns off', (tester) async {
    final app = Harness(signedIn: true);
    app.core.removed = const [RemovedSong(songKey: 'k1', title: 'Gone Song', artist: 'The Examples', removedUtcMs: 0)];
    await app.pump(tester);
    await _go(tester, app, '/settings/removed');
    await _tap(tester, find.text('Put back'));
    expect(app.core.log, contains('restore k1'));
    expect(find.text('Gone Song'), findsNothing);
    await _go(tester, app, '/settings/suggestions');
    await _tap(tester, find.text('Made for you'));
    expect(app.core.log, contains('mixSettings false 6'));
  });

  testWidgets('a hidden mix is listed and shown again', (tester) async {
    final app = Harness(signedIn: true);
    app.core.hidden = const [HiddenMix(mixId: 'mix-1-morning', title: 'Quiet Morning', subtitle: 'The Examples', songCount: 3)];
    await app.pump(tester);
    await _go(tester, app, '/settings/suggestions');
    await _tap(tester, find.text('Show again'));
    expect(app.core.log, contains('unhide mix-1-morning'));
    expect(find.text('Quiet Morning'), findsNothing);
  });

  testWidgets('a mix page plays, downloads and drops a song from the mix', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester, size: const Size(700, 900));
    await _go(tester, app, '/mix/m1');
    expect(find.text('Evening Mix'), findsWidgets);
    await _tap(tester, find.byTooltip('More for Song 2'));
    await _tap(tester, find.text('Not in this mix'));
    expect(app.core.log, contains('notInMix m1 2'));
    await _tap(tester, find.byTooltip('More for Evening Mix'));
    await _tap(tester, find.text('Download'));
    expect(app.core.log, contains('download mix m1'));
    await _tap(tester, find.byTooltip('More for Evening Mix'));
    await _tap(tester, find.text('Pin'));
    expect(app.core.log, contains('pin m1 true'));
  });

  testWidgets('a downloaded song shows its mark and the Downloads page lists it', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester, size: const Size(700, 900));
    await _go(tester, app, '/mix/m1');
    await _tap(tester, find.byTooltip('More for Song 1'));
    await _tap(tester, find.text('Download'));
    expect(app.core.log, contains('download song 1'));
    expect(app.container.read(downloadsProvider).saved(1), isTrue);
    expect(find.byType(DownloadBadge, skipOffstage: false), findsWidgets);
    expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);
    await _go(tester, app, '/downloads');
    expect(find.text('1 song saved'), findsOneWidget);
    await _tap(tester, find.text('Smart downloads'));
    expect(app.core.log, contains('downloadSettings smart=true'));
  });

  testWidgets('Play on hands off, and a controlled device takes the queue actions', (tester) async {
    final app = Harness(signedIn: true);
    app.core.outputs = const OutputDevices(state: OutputState.ready, devices: [_speaker]);
    await app.pump(tester);
    final handoff = app.container.read(handoffProvider.notifier);
    app.core.events_.add(_event(EventKind.continueAvailable, device: _speaker));
    await Harness.settle(tester);
    expect(find.byKey(const Key('continue-banner')), findsOneWidget);
    await _tap(tester, find.text('Continue'));
    expect(app.core.log, contains('pull d2'));
    handoff.control('d2');
    await Harness.settle(tester);
    expect(find.text('Playing on Kitchen computer'), findsOneWidget);
    await _go(tester, app, '/mix/m1');
    await _tap(tester, find.byTooltip('More for Song 1'));
    await _tap(tester, find.text('Play next'));
    expect(app.core.log, contains('remote d2 playNext 1'));
    await _tap(tester, find.byTooltip('Stop controlling'));
    expect(app.core.log, contains('stopRemote'));
  });

  testWidgets('music handed here starts where the core says', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    final entry = app.core.entry(app.core.songsList.first);
    app.core.state = QueueState(
      history: const [],
      current: entry,
      upNext: const [],
      autoplay: const [],
      shuffle: false,
      smartShuffle: false,
      repeat: RepeatMode.off,
      autoplayEnabled: false,
      canUndo: false,
    );
    app.core.events_.add(_event(
      EventKind.handoffIncoming,
      handoff: HandoffInfo(
        transferId: 't1',
        deviceId: 'd2',
        deviceName: 'Kitchen computer',
        entry: entry,
        positionMs: 40000,
        playing: true,
        volume: 1,
        unknownSongs: 0,
      ),
    ));
    await Harness.settle(tester);
    expect(app.core.log, contains('handoffReady t1'));
    expect(app.container.read(playerProvider).state.value.positionMs, 42000);
    app.core.events_.add(_event(
      EventKind.remoteCommand,
      command: RemoteCommand(kind: RemoteCommandKind.pause, songIds: Int64List(0)),
    ));
    await Harness.settle(tester);
    expect(app.container.read(playerProvider).state.value.playing, isFalse);
  });

  testWidgets('the recap story turns its cards with the arrow buttons', (tester) async {
    final app = Harness(signedIn: true);
    app.core.recapJson = '''
{"kind":"full","soFar":true,"countedThroughUtcMs":1796000000000,"palette":{"lead":"#eb77b3"},
 "beats":[
  {"id":"minutes","text":"Mostly late at night.","data":{"type":"minutes","minutes":4466},
   "math":{"counts":[{"label":"Minutes listened","value":4466,"unit":"minutes"}],"rule":"Listened time."}},
  {"id":"topSong","text":"You played it 82 times.","data":{"type":"topSong","top":[{"rank":1,"title":"Song 1","artist":"The Examples","plays":82}]},
   "math":{"counts":[],"rule":"Ranked by plays."}}
 ]}''';
    await app.pump(tester);
    app.container.read(routerProvider).go('/recap/story?year=2026');
    await Harness.settle(tester);
    expect(find.text('4466'), findsOneWidget);
    await _tap(tester, find.byTooltip('Next card'));
    expect(find.text('Song 1 by The Examples · 82 plays'), findsOneWidget);
    expect(app.core.log, contains('recapProgress 2026 1 true'));
    expect(find.byType(RecapStory), findsOneWidget);
  });

  testWidgets('a recap card draws its chart and plays its song, pausing what played', (tester) async {
    final app = Harness(signedIn: true);
    app.core.recapJson = '''
{"kind":"short","beats":[
  {"id":"minutes","text":"","data":{"type":"minutes","minutes":30,"months":[{"month":2,"plays":3,"minutes":30}]},
   "math":{"counts":[],"rule":""}},
  {"id":"topSong","text":"","data":{"type":"topSong","snippetStartMs":5000,"top":[{"key":"k1","title":"Song 1","artist":"The Examples","plays":8}]},
   "math":{"counts":[],"rule":""}}]}''';
    await app.pump(tester);
    app.container.read(routerProvider).go('/recap/story?year=2026');
    await Harness.settle(tester);
    expect(find.byType(RecapBars), findsOneWidget);
    final before = app.audio.loads.length;
    await _tap(tester, find.byTooltip('Next card'));
    expect(app.audio.loads.length, before + 1);
    expect(app.audio.loads.last.startMs, 5000);
    await _tap(tester, find.byTooltip('Sound off'));
    expect(app.audio.log, contains('dispose'));
  });

  test('the recap reads a top list and a share in permille', () {
    final recap = Recap.parse(
      '{"kind":"short","beats":[{"id":"yourSound","data":{"top":[{"name":"folk","plays":3}]},'
      '"math":{"counts":[{"label":"Share","value":256,"unit":"permille"}],"rule":""}}]}',
    );
    expect(recap.cards.single.lines, ['folk · 3 plays']);
    expect(recap.cards.single.counts, ['Share: 26%']);
  });
}
