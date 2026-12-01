// What the desktop app gained to match the Android app: Genres and Downloaded in the
// library, the artist page's top songs and similar artists, the Downloaded search
// scope, moods, sound analysis, the lyrics choices, the Guest banner, the time left,
// holding Previous or Next, and toasts that stay clear of the player bar.

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/ui/lyrics_view.dart' show lyricsLookProvider;
import 'package:encore/ui/material.dart';
import 'package:encore/ui/toast.dart';
import 'package:encore_core/encore_core.dart';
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

Future<void> _play(WidgetTester tester, Harness app) async {
  app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.songs);
  await Harness.settle(tester);
  app.audio.tell(AudioEventKind.started, app.audio.playing!);
  await Harness.settle(tester);
}

void main() {
  testWidgets('the library has Genres, and a genre opens as a page of its songs', (tester) async {
    final app = Harness(signedIn: true);
    app.core.genreList = const [GenreSummary(name: 'Rock & Roll / Pop', songCount: 3)];
    await app.pump(tester);
    await _go(tester, app, '/library');
    await _tap(tester, find.text('Genres'));
    await _tap(tester, find.text('Rock & Roll / Pop'));
    expect(find.text('Song 2'), findsOneWidget);
    expect(find.text('3 songs · 10 min'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Downloaded shelf says when there is nothing, and leads to the albums', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await _go(tester, app, '/library');
    await _tap(tester, find.text('Downloaded'));
    expect(find.text('Nothing downloaded yet'), findsOneWidget);
    await _tap(tester, find.text('Browse albums'));
    expect(find.text('Album 1'), findsOneWidget);
  });

  testWidgets('an artist page has top songs and similar artists', (tester) async {
    final app = Harness(signedIn: true);
    app.core.similar = const [ArtistSummary(id: 2, name: 'The Others', albumCount: 2)];
    await app.pump(tester);
    await _go(tester, app, '/artist/1');
    expect(find.text('Top songs'), findsOneWidget);
    expect(find.byKey(const ValueKey('top-3')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('The Others'),
      300,
      scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('Similar artists'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search can look at downloads only, and offers everything again', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await _go(tester, app, '/search');
    await tester.enterText(find.byKey(const Key('search-field')), 'Song 2');
    await Harness.settle(tester);
    await _tap(tester, find.text('Downloaded'));
    expect(find.textContaining('Nothing downloaded matches'), findsOneWidget);
    await _tap(tester, find.text('Search all'));
    expect(find.textContaining('Nothing downloaded matches'), findsNothing);
  });

  testWidgets('moods show in Search once the library has some', (tester) async {
    final app = Harness(signedIn: true);
    app.core.moodTiles = const [MoodTile(mixId: 'mood-calm', title: 'Calm and Warm', songCount: 31)];
    await app.pump(tester);
    await _go(tester, app, '/search');
    expect(find.text('Browse by mood'), findsOneWidget);
    expect(find.text('Calm and Warm'), findsOneWidget);
  });

  testWidgets('after a sync the suggestions learn and lyrics are kept', (tester) async {
    final app = Harness(signedIn: true);
    app.core.lyricsToKeep = 30;
    await app.pump(tester);
    expect(app.core.log, contains('train'));
    // 25, then 5, then none.
    expect(app.core.log.where((l) => l == 'lyricsAhead').length, 3);
    expect(app.core.log, isNot(contains('analyse')));
  });

  testWidgets('sound analysis is off until turned on, and can be deleted', (tester) async {
    final app = Harness(signedIn: true);
    app.core.analysed = 2;
    await app.pump(tester);
    await _go(tester, app, '/settings/suggestions');
    expect(find.text('2 of 3 songs analysed'), findsOneWidget);
    await _tap(tester, find.text('Sound analysis'));
    expect(app.core.log, containsAllInOrder(['sound true', 'analyse']));
    await _tap(tester, find.text('Delete sound analysis'));
    await _tap(tester, find.text('Delete'));
    expect(app.core.log, contains('deleteSound'));
  });

  testWidgets('the lyrics choices are kept', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await _go(tester, app, '/settings/playback');
    await _tap(tester, find.text('Translation'));
    expect(app.container.read(lyricsLookProvider).translation, isFalse);
    expect(app.container.read(preferencesProvider).lyricsTranslation, isFalse);
    expect(app.container.read(preferencesProvider).lyricsRomanization, isTrue);
  });

  testWidgets('Guest says nothing is saved, over the pages, with the way out', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    expect(find.byKey(const Key('guest-banner')), findsNothing);
    await app.container.read(appProvider.notifier).setGuest(true);
    await Harness.settle(tester);
    expect(find.text('Guest, nothing is saved'), findsOneWidget);
    await _tap(tester, find.text('End Guest'));
    expect(app.core.log, contains('endGuest'));
    expect(find.byKey(const Key('guest-banner')), findsNothing);
  });

  testWidgets('a toast floats above the player bar', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester, size: const Size(1280, 800));
    await _play(tester, app);
    app.container.read(toastProvider).show('Liked 2 songs');
    await Harness.settle(tester);
    final toast = tester.getRect(find.descendant(of: find.byKey(const Key('toast')), matching: find.byType(Material)).first);
    final next = tester.getRect(find.byTooltip('Next song'));
    expect(toast.bottom, lessThan(next.top));
  });

  testWidgets('the time after the line counts down when clicked', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester, size: const Size(1280, 800));
    await _play(tester, app);
    expect(find.text('3:20'), findsWidgets);
    await _tap(tester, find.byKey(const Key('time-length')));
    expect(find.text('-3:20'), findsOneWidget);
  });

  testWidgets('holding Next scans on, and letting go skips nothing', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester, size: const Size(1280, 800));
    await _play(tester, app);
    final held = await tester.startGesture(tester.getCenter(find.byTooltip('Next song')));
    // The hold, then four steps of a quarter second each.
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await held.up();
    await Harness.settle(tester);
    final state = app.container.read(playerProvider).state.value;
    expect(state.current?.song.id, 1);
    // Playing: the song moves one part of the four itself.
    expect(state.positionMs, greaterThanOrEqualTo(2000));
    expect(app.core.log.where((l) => l.startsWith('seeked')).length, 1);
  });
}
