import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import 'material.dart';

/// The first screen: it starts the core and goes on to Home when a profile opens, or
/// to Welcome. A core that can't start says why here.
class LaunchScreen extends ConsumerStatefulWidget {
  const LaunchScreen({super.key});

  @override
  ConsumerState<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends ConsumerState<LaunchScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    await ref.read(appProvider.notifier).start();
    if (!mounted) return;
    final app = ref.read(appProvider);
    if (app.phase != StartPhase.ready) return;
    if (app.profileId != null) {
      context.go('/home');
      return;
    }
    // A profile that didn't open by itself (a PIN, say): pick one.
    var any = false;
    try {
      any = app.core?.profiles().isNotEmpty ?? false;
    } on ApiError {
      any = false;
    }
    context.go(any ? '/profiles' : '/welcome');
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(EncoreSpace.grid * 3),
          child: switch (app.phase) {
            StartPhase.starting || StartPhase.ready => SizedBox.square(
                dimension: EncoreSpace.grid * 3,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.primary),
              ),
            StartPhase.failed => ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  app.problem,
                  textAlign: TextAlign.center,
                  style: type.body.copyWith(color: scheme.error),
                ),
              ),
          },
        ),
      ),
    );
  }
}
