import 'package:material_ui/material_ui.dart';

/// Colours of the "amber" design (design/Snore App Screens.html): warm amber
/// on near-black, readable at night without sleep-disrupting blue light.
abstract final class AmberColors {
  static const accent = Color(0xFFFFB020);
  static const accentLight = Color(0xFFFFC866);

  /// Inactive chart bars.
  static const accentDim = Color(0xFF6E4A10);
  static const accentDeep = Color(0xFF5E3F0C);

  /// Warm glow at the bottom of every screen.
  static const glow = Color(0xFF3D2706);

  static const background = Color(0xFF0B0B0B);
  static const button = Color(0xFF111111);

  /// Opaque surfaces: pills, dialogs and sheets.
  static const card = Color(0xFF171717);
  static const border = Color(0xFF262626);

  /// Cards on screens: a see-through amber tint (8%) with a 20% amber edge.
  static const cardTint = Color(0x14FFB020);
  static const cardEdge = Color(0x33FFB020);

  /// The Start night button: 16% amber over the background, made opaque so
  /// its halo doesn't show through.
  static const startFill = Color(0xFF32250E);

  /// Middle step of the night chart, between [accentDeep] and [accent].
  static const accentMid = Color(0xFF9A6A14);

  /// Pale warm white of the background stars.
  static const star = Color(0xFFFFE2A8);

  static const text = Color(0xFFF5F5F0);
  static const textSoft = Color(0xFFE8E6DE);
  static const textMuted = Color(0xFFA8A8A0);
  static const navInactive = Color(0xFFD2CBBB);
}

/// Font families bundled in assets/fonts.
abstract final class AmberFonts {
  /// Body text.
  static const body = 'Inter';

  /// Headings, numbers and buttons.
  static const display = 'SpaceGrotesk';

  /// The bedside clock on the recording screen.
  static const clock = 'Orbitron';
}

/// Space Grotesk text style for headings and big numbers.
TextStyle displayStyle(
  double size, {
  FontWeight weight = FontWeight.w700,
  Color color = AmberColors.text,
  double? height,
  double? letterSpacing,
}) =>
    TextStyle(
      fontFamily: AmberFonts.display,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

/// Amber-tinted card used for stats, charts and clips.
BoxDecoration amberCard({double radius = 16}) => BoxDecoration(
      color: AmberColors.cardTint,
      border: Border.all(color: AmberColors.cardEdge),
      borderRadius: BorderRadius.circular(radius),
    );

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: AmberColors.accent,
    onPrimary: AmberColors.button,
    primaryContainer: AmberColors.accentDim,
    onPrimaryContainer: AmberColors.accentLight,
    secondary: AmberColors.accent,
    onSecondary: AmberColors.button,
    surface: AmberColors.background,
    onSurface: AmberColors.text,
    onSurfaceVariant: AmberColors.textMuted,
    surfaceContainerLowest: AmberColors.background,
    surfaceContainerLow: AmberColors.card,
    surfaceContainer: AmberColors.card,
    surfaceContainerHigh: AmberColors.card,
    surfaceContainerHighest: AmberColors.border,
    outline: AmberColors.border,
    outlineVariant: AmberColors.border,
    error: Color(0xFFFF7A5C),
  );

  final base = ThemeData(
    brightness: Brightness.dark,
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: AmberFonts.body,
    scaffoldBackgroundColor: AmberColors.background,
  );

  TextStyle? display(TextStyle? s, FontWeight w) =>
      s?.copyWith(fontFamily: AmberFonts.display, fontWeight: w);
  final t = base.textTheme;

  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: display(t.displayLarge, FontWeight.w700),
      displayMedium: display(t.displayMedium, FontWeight.w700),
      displaySmall: display(t.displaySmall, FontWeight.w700),
      headlineLarge: display(t.headlineLarge, FontWeight.w700),
      headlineMedium: display(t.headlineMedium, FontWeight.w700),
      headlineSmall: display(t.headlineSmall, FontWeight.w700),
      titleLarge: display(t.titleLarge, FontWeight.w700),
      titleMedium: display(t.titleMedium, FontWeight.w500),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: AmberColors.text,
      titleTextStyle: TextStyle(
        fontFamily: AmberFonts.display,
        fontWeight: FontWeight.w700,
        fontSize: 20,
        color: AmberColors.accent,
      ),
    ),
    cardTheme: CardThemeData(
      color: AmberColors.cardTint,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AmberColors.cardEdge),
      ),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AmberColors.card,
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AmberColors.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AmberColors.border,
      contentTextStyle: TextStyle(color: AmberColors.text),
      actionTextColor: AmberColors.accent,
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: AmberColors.accent),
    dividerTheme: const DividerThemeData(color: AmberColors.border),
  );
}
