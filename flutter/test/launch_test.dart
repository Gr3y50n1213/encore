// The first screen and the theme, with a stand-in for the native core.
// integration_test/ runs the real one.
import 'package:encore/core/bridge.dart';
import 'package:encore/theme/encore_theme.dart';
import 'package:encore/theme/size_class.dart';
import 'package:encore/ui/connect_screen.dart';
import 'package:encore/ui/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  testWidgets("with no profile the app goes on to Welcome, under the core's name", (tester) async {
    final app = Harness();
    await app.pump(tester);
    expect(find.text('Name from the core'), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
  });

  testWidgets('with no profile, "I already have a profile" can be pressed and goes to sign in', (tester) async {
    final app = Harness();
    await app.pump(tester);
    final button = find.widgetWithText(FilledButton, 'I already have a profile');
    expect(tester.widget<FilledButton>(button).enabled, isTrue);
    await tester.tap(button);
    await Harness.settle(tester);
    expect(find.byType(ConnectScreen), findsOneWidget);
  });

  testWidgets('a core that cannot start is said plainly', (tester) async {
    final app = Harness(brokenCore: true);
    await app.pump(tester);
    expect(find.textContaining('could not start'), findsOneWidget);
  });

  test('the four width classes', () {
    expect(SizeClass.forWidth(599), SizeClass.compact);
    expect(SizeClass.forWidth(600), SizeClass.medium);
    expect(SizeClass.forWidth(840), SizeClass.expanded);
    expect(SizeClass.forWidth(1200), SizeClass.large);
  });

  test('both themes and both type scales are built from the tokens', () {
    for (final brightness in Brightness.values) {
      final theme = encoreTheme(brightness);
      expect(theme.colorScheme.brightness, brightness);
      expect(theme.colorScheme.primary, isNot(theme.colorScheme.surface));
    }
    expect(EncoreType.compact.body.fontFamily, 'Inter');
    expect(EncoreType.wide.pageTitle.fontSize, greaterThan(0));
    expect(EncoreSpace.grid, 8);
  });

  test('the data folder follows each system', () {
    final dir = dataDirectory(environment: const {'APPDATA': 'a', 'XDG_DATA_HOME': 'x'});
    expect(dir.path.toLowerCase(), endsWith('encore'));
  });
}
