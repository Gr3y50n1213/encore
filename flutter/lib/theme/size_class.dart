import 'package:encore_core/encore_tokens.dart';
import 'package:flutter/widgets.dart';

/// The four width classes (plan section 23, boards 26 and 30): Compact under 600,
/// Medium 600 to 839, Expanded 840 to 1199, Large from 1200. Layout follows the
/// window's width, never the operating system.
enum SizeClass {
  compact,
  medium,
  expanded,
  large;

  static SizeClass forWidth(double width) {
    final b = EncoreTokens.breakpoints;
    if (width >= b.large.min) return SizeClass.large;
    if (width >= b.expanded.min) return SizeClass.expanded;
    if (width >= b.medium.min) return SizeClass.medium;
    return SizeClass.compact;
  }

  static SizeClass of(BuildContext context) => forWidth(MediaQuery.sizeOf(context).width);

  /// Bottom bar under 600, the 80 px rail to 839, the 240 px rail from 840.
  bool get hasRail => this != SizeClass.compact;
  bool get hasExpandedRail => this == SizeClass.expanded || this == SizeClass.large;

  /// From 1200 the supporting pane (Up next) docks beside the page (board 30, item 2).
  bool get hasSupportingPane => this == SizeClass.large;

  /// The type scale: compact under 600, wide from 600 (typography.scale).
  bool get wideType => this != SizeClass.compact;
}
