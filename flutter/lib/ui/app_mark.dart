import 'package:flutter/widgets.dart';

/// The app's own icon, the repeat sign (ADR android-0004): the same picture the
/// installed app carries on Windows and Linux.
class AppMark extends StatelessWidget {
  const AppMark({required this.size, super.key});

  static const asset = 'linux/packaging/icons/hicolor/128x128/apps/encore.png';

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Image.asset(asset, width: size, height: size, filterQuality: FilterQuality.medium),
      );
}
