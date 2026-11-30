// The screens over a stand-in core: connecting to each kind of server, the four
// window widths, and the keyboard.
import 'dart:async';

import 'package:encore/core/app_controller.dart';
import 'package:encore/ui/connect_screen.dart';
import 'package:encore/ui/material.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

Future<void> _openConnect(WidgetTester tester, Harness app) async {
  await app.pump(tester);
  // Get started ignores clicks for its first 300 ms.
  await tester.tap(find.text('Get started'));
  await Harness.settle(tester);
  expect(find.byType(ConnectScreen), findsOneWidget);
}

Future<void> _type(WidgetTester tester, String address) async {
  await tester.enterText(find.byKey(const Key('address')), address);
  await Harness.settle(tester);
}

Future<void> _show(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await Harness.settle(tester);
  await tester.tap(finder);
  await Harness.settle(tester);
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, {bool control = false}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await Harness.settle(tester);
}

void main() {
  testWidgets('an untrusted certificate is shown and trusted only when asked', (tester) async {
    final app = Harness();
    app.core.untrusted = 'ab' * 32;
    await _openConnect(tester, app);
    await _type(tester, 'music.example.test');
    expect(find.text('Trust this certificate?'), findsOneWidget);
    expect(find.text('ab' * 32), findsOneWidget);
    expect(app.core.log.where((l) => l.startsWith('trust')), isEmpty);
    await tester.tap(find.text('Trust'));
    await Harness.settle(tester);
    expect(app.core.log, contains('trust music.example.test ${'ab' * 32}'));
    expect(find.textContaining('Found Jellyfin 10.11.0'), findsOneWidget);
  });

  testWidgets('signing in keeps the token in the secret store and opens Home', (tester) async {
    final app = Harness();
    await _openConnect(tester, app);
    await _type(tester, 'music.example.test');
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'listener');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'made-up-password');
    await Harness.settle(tester);
    await _show(tester, find.text('Sign in'));
    expect(app.secrets.kept, {'p1/1': 'made-up-token'});
    expect(app.core.log, containsAllInOrder(['signIn listener', 'capabilities aac']));
    expect(find.text('Made for you'), findsOneWidget);
  });

  testWidgets('a computer with no keyring is told so', (tester) async {
    final app = Harness(brokenKeyring: true);
    await _openConnect(tester, app);
    await _type(tester, 'music.example.test');
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'listener');
    await Harness.settle(tester);
    await _show(tester, find.text('Sign in'));
    expect(find.textContaining("couldn't be saved"), findsOneWidget);
  });

  testWidgets('Quick Connect shows its code and signs in once approved', (tester) async {
    final app = Harness();
    await _openConnect(tester, app);
    await _type(tester, 'music.example.test');
    await _show(tester, find.byKey(const Key('quick-connect')));
    expect(find.text('ABC123'), findsOneWidget);
    app.core.quickConnect.complete(app.core.signedIn);
    await Harness.settle(tester);
    expect(app.secrets.kept, contains('p1/1'));
    expect(find.text('Made for you'), findsOneWidget);
  });

  testWidgets('Emby has no Quick Connect', (tester) async {
    final app = Harness();
    app.core.check = const ServerCheck(
      kind: ServerKind.emby,
      baseUrl: 'https://emby.example.test',
      name: 'Example',
      version: '4.9',
      serverId: 'e',
      plainHttpOnLocalNetwork: false,
    );
    await _openConnect(tester, app);
    await _type(tester, 'emby.example.test');
    expect(find.textContaining('Found Emby'), findsOneWidget);
    expect(find.byKey(const Key('quick-connect')), findsNothing);
  });

  testWidgets('Plex: a code, the browser, then the chosen server', (tester) async {
    final app = Harness();
    await _openConnect(tester, app);
    await _show(tester, find.text('Plex'));
    await _show(tester, find.byKey(const Key('plex-sign-in')));
    expect(find.text('WXYZ'), findsOneWidget);
    await _show(tester, find.text('Open in browser'));
    expect(app.opened, ['https://app.plex.tv/auth#example']);
    app.core.plex.complete(const [
      PlexServerChoice(serverId: 'a', name: 'Living room', version: '1.41', owned: true),
      PlexServerChoice(serverId: 'b', name: "A friend's", version: '1.40', owned: false),
    ]);
    await Harness.settle(tester);
    await _show(tester, find.text('Living room'));
    expect(app.core.log, contains('plexSignIn a'));
    expect(find.text('Made for you'), findsOneWidget);
  });

  testWidgets('adding a server joins the open profile', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await tester.tap(find.byTooltip('Profile and servers').first);
    await Harness.settle(tester);
    await tester.tap(find.text('Add server'));
    await Harness.settle(tester);
    expect(find.text('Add a server'), findsOneWidget);
    await _type(tester, 'music.example.test');
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'listener');
    await Harness.settle(tester);
    await _show(tester, find.text('Sign in'));
    expect(app.core.log, contains('addServer listener'));
  });

  testWidgets('a saved sign-in opens Home at the next start', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    expect(app.core.log, contains('open p1 tokens=1'));
    expect(find.text('Made for you'), findsOneWidget);
    expect(app.container.read(appProvider).profileId, 'p1');
  });

  for (final (width, shell) in const [
    (500.0, 'shell-compact'),
    (700.0, 'shell-medium'),
    (1000.0, 'shell-expanded'),
    (1400.0, 'shell-large'),
  ]) {
    testWidgets('$shell: Home, Library, an album, playing, Now playing and the queue', (tester) async {
      final app = Harness(signedIn: true);
      await app.pump(tester, size: Size(width, 800));
      expect(find.byKey(Key(shell)), findsOneWidget);
      expect(find.byKey(const Key('up-next-pane')), width >= 1200 ? findsOneWidget : findsNothing);

      await _press(tester, LogicalKeyboardKey.digit3, control: true);
      await tester.tap(find.text('Album 1').first);
      await Harness.settle(tester);
      await _show(tester, find.text('Play').first);
      expect(app.audio.loads, hasLength(1));
      expect(find.byKey(const Key('mini-player')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _press(tester, LogicalKeyboardKey.keyL, control: true);
      expect(find.byKey(const Key('now-playing')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('now-playing')), findsNothing);

      await _press(tester, LogicalKeyboardKey.keyU, control: true);
      expect(find.byKey(const Key('queue')), findsWidgets);
      expect(find.text('Up next'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the keyboard plays, skips and searches, and leaves typing alone', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    final player = app.container.read(playerProvider);
    player.playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    await _press(tester, LogicalKeyboardKey.space);
    expect(player.state.value.playing, isFalse);
    await _press(tester, LogicalKeyboardKey.space);
    expect(player.state.value.playing, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowRight, control: true);
    expect(app.core.log, contains('skipNext keyboard'));

    await _press(tester, LogicalKeyboardKey.keyF, control: true);
    expect(find.byKey(const Key('search-field')), findsOneWidget);
    // In the field, Space and Ctrl+Right belong to the text.
    app.core.log.clear();
    await _press(tester, LogicalKeyboardKey.space);
    await _press(tester, LogicalKeyboardKey.arrowRight, control: true);
    expect(player.state.value.playing, isTrue);
    expect(app.core.log, isNot(contains('skipNext keyboard')));

    await _press(tester, LogicalKeyboardKey.f1);
    expect(find.text('Keyboard shortcuts'), findsOneWidget);
  });
}
