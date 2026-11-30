import 'package:encore_core/encore_tokens.dart';

import '../ui/material.dart';
import 'size_class.dart';

/// A `#RRGGBB` token as an opaque colour.
Color tokenColor(String hex) {
  assert(hex.length == 7 && hex.startsWith('#'), 'Not a #RRGGBB token: $hex');
  return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
}

/// A palette colour from the core ("3D0000" or "#3D0000").
Color paletteColor(String hex) => tokenColor(hex.startsWith('#') ? hex : '#$hex');

/// The Iris accent's scheme (`color.accents.iris.light` and `.dark`), the desktop
/// default (`color.defaultAccent.desktop`) until a profile picks an accent or an
/// album colour applies. The two generated classes have the same 33 fields, so they
/// are read by name.
ColorScheme encoreScheme(Brightness brightness) {
  final dynamic r = brightness == Brightness.dark
      ? EncoreTokens.color.accents.iris.dark
      : EncoreTokens.color.accents.iris.light;
  Color c(dynamic hex) => tokenColor(hex as String);
  return ColorScheme(
    brightness: brightness,
    primary: c(r.primary),
    onPrimary: c(r.onPrimary),
    primaryContainer: c(r.primaryContainer),
    onPrimaryContainer: c(r.onPrimaryContainer),
    secondary: c(r.secondary),
    onSecondary: c(r.onSecondary),
    secondaryContainer: c(r.secondaryContainer),
    onSecondaryContainer: c(r.onSecondaryContainer),
    tertiary: c(r.tertiary),
    onTertiary: c(r.onTertiary),
    tertiaryContainer: c(r.tertiaryContainer),
    onTertiaryContainer: c(r.onTertiaryContainer),
    error: c(r.error),
    onError: c(r.onError),
    errorContainer: c(r.errorContainer),
    onErrorContainer: c(r.onErrorContainer),
    surface: c(r.surface),
    onSurface: c(r.onSurface),
    onSurfaceVariant: c(r.onSurfaceVariant),
    surfaceContainerLowest: c(r.surfaceContainerLowest),
    surfaceContainerLow: c(r.surfaceContainerLow),
    surfaceContainer: c(r.surfaceContainer),
    surfaceContainerHigh: c(r.surfaceContainerHigh),
    surfaceContainerHighest: c(r.surfaceContainerHighest),
    surfaceDim: c(r.surfaceDim),
    surfaceBright: c(r.surfaceBright),
    outline: c(r.outline),
    outlineVariant: c(r.outlineVariant),
    inverseSurface: c(r.inverseSurface),
    onInverseSurface: c(r.inverseOnSurface),
    inversePrimary: c(r.inversePrimary),
    scrim: c(r.scrim),
    shadow: c(r.scrim),
    surfaceTint: c(r.primary),
  );
}

FontWeight _weight(int w) => FontWeight.values[((w ~/ 100) - 1).clamp(0, 8)];

/// One role of `typography.scale` as Inter. The font is variable, so the weight is
/// set on the `wght` axis as well as by name.
TextStyle _role(dynamic role, {int? weight}) {
  final size = role.size as double;
  final line = role.lineHeight as double;
  final w = weight ?? role.weight as int;
  return TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    height: line / size,
    fontWeight: _weight(w),
    fontVariations: [FontVariation('wght', w.toDouble())],
  );
}

/// The Encore type roles (design/tokens.json `typography.scale`), picked by window
/// width: compact under 600, wide from 600. Roles the wide scale does not name use
/// the compact value.
@immutable
class EncoreType {
  const EncoreType._({
    required this.displayTitle,
    required this.onboardingTitle,
    required this.pageTitle,
    required this.collectionTitle,
    required this.sectionHeader,
    required this.tileTitle,
    required this.tileSubtitle,
    required this.songRowTitle,
    required this.listRowTitle,
    required this.tableHeader,
    required this.groupLabel,
    required this.navLabel,
    required this.navLabelSelected,
    required this.railLabel,
    required this.buttonLabel,
    required this.buttonLabelSelected,
    required this.playerBarTitle,
    required this.playerBarSubtitle,
    required this.body,
    required this.caption,
  });

  final TextStyle displayTitle;
  final TextStyle onboardingTitle;
  final TextStyle pageTitle;
  final TextStyle collectionTitle;
  final TextStyle sectionHeader;
  final TextStyle tileTitle;
  final TextStyle tileSubtitle;
  final TextStyle songRowTitle;
  final TextStyle listRowTitle;
  final TextStyle tableHeader;
  final TextStyle groupLabel;
  final TextStyle navLabel;
  final TextStyle navLabelSelected;
  final TextStyle railLabel;
  final TextStyle buttonLabel;
  final TextStyle buttonLabelSelected;
  final TextStyle playerBarTitle;
  final TextStyle playerBarSubtitle;
  final TextStyle body;
  final TextStyle caption;

  static final EncoreType compact = () {
    final c = EncoreTokens.typography.scale.compact;
    return EncoreType._(
      displayTitle: _role(c.displayTitle),
      onboardingTitle: _role(c.onboardingTitle),
      pageTitle: _role(c.pageTitle),
      collectionTitle: _role(c.collectionTitle),
      sectionHeader: _role(c.sectionHeader),
      tileTitle: _role(c.tileTitle),
      tileSubtitle: _role(c.tileSubtitle),
      songRowTitle: _role(c.songRowTitle),
      listRowTitle: _role(c.listRowTitle),
      tableHeader: _role(c.groupLabel),
      groupLabel: _role(c.groupLabel),
      navLabel: _role(c.navLabel),
      navLabelSelected: _role(c.navLabel, weight: c.navLabel.selectedWeight),
      railLabel: _role(c.navLabel),
      buttonLabel: _role(c.buttonLabel),
      buttonLabelSelected: _role(c.buttonLabel, weight: c.buttonLabel.selectedWeight),
      playerBarTitle: _role(c.tileTitle),
      playerBarSubtitle: _role(c.tileSubtitle),
      body: _role(c.body),
      caption: _role(c.caption),
    );
  }();

  static final EncoreType wide = () {
    final c = EncoreTokens.typography.scale.compact;
    final w = EncoreTokens.typography.scale.wide;
    return EncoreType._(
      displayTitle: _role(c.displayTitle),
      onboardingTitle: _role(c.onboardingTitle),
      pageTitle: _role(w.pageTitle),
      collectionTitle: _role(w.collectionTitle),
      sectionHeader: _role(w.sectionHeader),
      tileTitle: _role(w.tileTitle),
      tileSubtitle: _role(w.tileSubtitle),
      songRowTitle: _role(w.songRowTitle),
      listRowTitle: _role(c.listRowTitle),
      tableHeader: _role(w.tableHeader),
      groupLabel: _role(w.groupLabel),
      navLabel: _role(w.compactRailLabel),
      navLabelSelected: _role(w.compactRailLabel, weight: c.navLabel.selectedWeight),
      railLabel: _role(w.railLabel),
      buttonLabel: _role(w.chipLabel, weight: c.buttonLabel.weight),
      buttonLabelSelected: _role(w.chipLabel, weight: c.buttonLabel.selectedWeight),
      playerBarTitle: _role(w.playerBarTitle),
      playerBarSubtitle: _role(w.playerBarSubtitle),
      body: _role(w.body),
      caption: _role(w.caption),
    );
  }();

  static EncoreType of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EncoreTypeScope>()?.type ??
      (SizeClass.of(context).wideType ? wide : compact);
}

/// Hands the type scale for the window's width down the tree.
class EncoreTypeScope extends InheritedWidget {
  const EncoreTypeScope({required this.type, required super.child, super.key});

  final EncoreType type;

  @override
  bool updateShouldNotify(EncoreTypeScope oldWidget) => !identical(type, oldWidget.type);
}

/// Shapes and spacing from the tokens (grid 8, 28 px panes, 48 px targets).
abstract final class EncoreSpace {
  static double get grid => EncoreTokens.grid.base.toDouble();
  static double get pane => EncoreTokens.radius.desktopPane.toDouble();
  static double get card => EncoreTokens.radius.androidCard.toDouble();
  static double get facing => EncoreTokens.radius.buttonGroupFacingCorner.toDouble();
  static double get target => EncoreTokens.touchTarget.android.toDouble();
  static double get rail => EncoreTokens.breakpoints.railWidth.toDouble();
  static double get expandedRail => EncoreTokens.breakpoints.expandedRailWidth.toDouble();
}

/// The Encore theme: Material 3 roles from the tokens, Inter, no glass. Components
/// Flutter lacks (connected groups, the play shape rule, wavy progress) are drawn by
/// the widgets in lib/ui.
ThemeData encoreTheme(Brightness brightness) {
  final scheme = encoreScheme(brightness);
  final type = EncoreType.wide;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: scheme.surface,
    visualDensity: VisualDensity.standard,
    // Board 35 and section 22: 8 % hover layer, 12 % pressed layer.
    hoverColor: scheme.onSurface.withValues(alpha: 0.08),
    highlightColor: scheme.onSurface.withValues(alpha: 0.12),
    splashFactory: InkRipple.splashFactory,
    focusColor: scheme.primary.withValues(alpha: 0.12),
    textTheme: TextTheme(
      bodyMedium: type.body,
      bodySmall: type.caption,
      titleMedium: type.sectionHeader,
      labelLarge: type.buttonLabelSelected,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 600),
      textStyle: type.caption.copyWith(color: scheme.onInverseSurface),
    ),
    // Board 30, item 3: thin scroll bars that widen when the pointer is near.
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.dragged) ? 12 : 6,
      ),
      radius: const Radius.circular(6),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(EncoreSpace.card)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
