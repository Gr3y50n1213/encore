import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import 'material.dart';

/// The first screen (D1): it starts the core, and its text comes from the core. D3 goes
/// on from here to Welcome, or to Home when a profile opens.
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
      if (mounted) ref.read(appProvider.notifier).start();
    });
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
            StartPhase.starting => SizedBox.square(
                dimension: EncoreSpace.grid * 3,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.primary),
              ),
            StartPhase.ready => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(app.appName, style: type.displayTitle.copyWith(color: scheme.onSurface)),
                  SizedBox(height: EncoreSpace.grid),
                  Text(
                    app.greeting,
                    key: const Key('core-greeting'),
                    textAlign: TextAlign.center,
                    style: type.sectionHeader.copyWith(color: scheme.onSurface),
                  ),
                  SizedBox(height: EncoreSpace.grid / 2),
                  Text(
                    'Core ${app.coreVersion}',
                    style: type.caption.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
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
