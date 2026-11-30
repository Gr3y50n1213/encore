// The first screen and the theme, with a stand-in for the native core.
// integration_test/ runs the real one.
import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/core/bridge.dart';
import 'package:encore/theme/encore_theme.dart';
import 'package:encore/theme/size_class.dart';
import 'package:encore/ui/material.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCore implements Encore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBridge implements CoreBridge {
  _FakeBridge({this.broken = false});

  final bool broken;

  @override
  Future<void> load() async {
    if (broken) throw StateError('no library');
  }

  @override
  Encore open() => _FakeCore();

  @override
  String appName() => 'Name from the core';

  @override
  String greeting() => 'Hello from the core.';

  @override
  String version() => '9.9.9';
}

Widget _app(CoreBridge bridge) => ProviderScope(
      overrides: [coreBridgeProvider.overrideWithValue(bridge)],
      child: const EncoreApp(),
    );

void main() {
  testWidgets("the first screen shows the core's words", (tester) async {
    await tester.pumpWidget(_app(_FakeBridge()));
    await tester.pumpAndSettle();
    expect(find.text('Name from the core'), findsOneWidget);
    expect(find.text('Hello from the core.'), findsOneWidget);
    expect(find.text('Core 9.9.9'), findsOneWidget);
  });

  testWidgets('a core that cannot start is said plainly', (tester) async {
    await tester.pumpWidget(_app(_FakeBridge(broken: true)));
    await tester.pumpAndSettle();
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
