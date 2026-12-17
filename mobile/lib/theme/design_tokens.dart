import 'package:flutter/material.dart';

/// Approved Karipa palette. AppTheme maps these colors to Material roles.
abstract final class KaripaPalette {
  static const merino = Color(0xFFF5EEDD);
  static const warmIvory = Color(0xFFE7E5D7);
  static const rockBlue = Color(0xFF84B3CE);
  static const veniceBlue = Color(0xFF16587B);
  static const softOlive = Color(0xFFADBA5E);
  static const sageGreen = Color(0xFF869A69);
  static const paleBlue = Color(0xFFDCEAF1);
  static const ink = Color(0xFF203238);

  static const darkBackground = Color(0xFF14242D);
  static const darkFeature = Color(0xFF223743);
  static const darkSecondaryText = Color(0xFFBACED5);
  static const lightOutline = Color(0xFF60777B);
  static const darkOutline = Color(0xFF829BA5);
  static const lightDivider = Color(0xFFA2AFA8);
  static const darkDivider = Color(0xFF526B75);
  static const lightDisabled = Color(0xFFD6DAD0);
  static const darkDisabled = Color(0xFF344954);
}

/// Surface and foreground roles scoped to the light Home and Profile screens.
abstract final class KaripaLightSurfaces {
  static const homeHero = KaripaPalette.veniceBlue;
  static const homeHeroHeadline = KaripaPalette.merino;
  static const homeHeroSupporting = KaripaPalette.paleBlue;
  static const homeHeroAction = KaripaPalette.paleBlue;
  static const homeHeroActionForeground = KaripaPalette.veniceBlue;
  static final homeHeaderDivider =
      KaripaPalette.veniceBlue.withValues(alpha: 0.22);
  static final supportingBorder =
      KaripaPalette.lightOutline.withValues(alpha: 0.30);
}

/// Scoped accents on top of existing surfaces. These are presentation roles.
@immutable
class KaripaGreenAccent {
  const KaripaGreenAccent._(this.surface, this.foreground);

  factory KaripaGreenAccent.activityIcon(Color background, Brightness mode) =>
      KaripaGreenAccent._over(
          background, mode, KaripaPalette.softOlive, 1, 0.30);

  factory KaripaGreenAccent.secondaryChoice(
          Color background, Brightness mode) =>
      KaripaGreenAccent._over(
          background, mode, KaripaPalette.softOlive, 1, 0.28);

  factory KaripaGreenAccent.supportingIcon(Color background, Brightness mode) =>
      KaripaGreenAccent._over(
          background, mode, KaripaPalette.sageGreen, 0.36, 0.32);

  factory KaripaGreenAccent.recommendation(Color background, Brightness mode) =>
      KaripaGreenAccent._over(
          background, mode, KaripaPalette.softOlive, 1, 0.28);

  factory KaripaGreenAccent.activityHero(Color background, Brightness mode) =>
      KaripaGreenAccent._over(
          background, mode, KaripaPalette.softOlive, 0.46, 0.24);

  static Color decorativeEdge(Color background, Brightness mode) =>
      Color.alphaBlend(
        KaripaPalette.sageGreen
            .withValues(alpha: mode == Brightness.dark ? 0.59 : 0.67),
        background,
      );

  factory KaripaGreenAccent._over(Color background, Brightness brightness,
      Color tint, double lightOpacity, double darkOpacity) {
    final dark = brightness == Brightness.dark;
    return KaripaGreenAccent._(
      Color.alphaBlend(
          tint.withValues(alpha: dark ? darkOpacity : lightOpacity),
          background),
      dark ? KaripaPalette.paleBlue : KaripaPalette.ink,
    );
  }

  static Color savedRoutesIcon(Brightness brightness) =>
      brightness == Brightness.dark
          ? KaripaPalette.softOlive
          : Color.lerp(KaripaPalette.softOlive, KaripaPalette.paleBlue, 0.25)!;

  final Color surface;
  final Color foreground;
}

/// Functional feedback colors shared by the light and dark themes.
abstract final class KaripaStatusColors {
  static const lightError = Color(0xFF9A332A);
  static const darkError = Color(0xFFFFB4A9);
  static const lightErrorContainer = Color(0xFFF5DDD8);
  static const darkErrorContainer = Color(0xFF492A2B);
  static const lightSuccess = Color(0xFF426238);
  static const darkSuccess = Color(0xFFBAD09A);
  static const lightWarning = Color(0xFF755316);
  static const darkWarning = Color(0xFFEAC581);
}

/// Warm surface and sage roles scoped to the weekly leaderboard.
abstract final class KaripaLeaderboard {
  static Color gold(Brightness mode) => mode == Brightness.dark
      ? const Color(0xFFD5B36C)
      : const Color(0xFF795C25);

  static ThemeData themeFor(ThemeData theme) {
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF292B25) : KaripaPalette.warmIvory;
    final ink = dark ? const Color(0xFFF0EEE3) : const Color(0xFF282B24);
    final sage = dark ? const Color(0xFFB9CCA8) : const Color(0xFF4C6040);
    final muted = dark ? const Color(0xFFC4C8BA) : const Color(0xFF53594C);
    final outline = dark ? const Color(0xFF929B87) : const Color(0xFF686F60);
    final selection = Color.lerp(surface, sage, dark ? 0.12 : 0.08)!;
    final panel = Color.lerp(surface, ink, dark ? 0.06 : 0.03)!;
    final text = theme.textTheme.apply(bodyColor: ink, displayColor: ink);
    return theme.copyWith(
      colorScheme: theme.colorScheme.copyWith(
        surface: surface,
        surfaceContainer: panel,
        surfaceContainerLow: panel,
        surfaceContainerHigh: panel,
        primary: sage,
        onPrimary: surface,
        primaryContainer: selection,
        onPrimaryContainer: sage,
        secondaryContainer: selection,
        onSecondaryContainer: sage,
        onSurface: ink,
        onSurfaceVariant: muted,
        outline: outline,
        outlineVariant: Color.lerp(surface, outline, 0.46)!,
      ),
      textTheme: text,
      scaffoldBackgroundColor: surface,
      appBarTheme: theme.appBarTheme.copyWith(
        backgroundColor: surface,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.titleLarge,
      ),
    );
  }
}

abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const xxxl = 48.0;

  static double pageMargin(double width) => width < 360 ? lg : xl;
}

abstract final class AppRadii {
  static const control = 12.0;
  static const panel = 16.0;
  static const card = 24.0;
}

abstract final class AppSizes {
  static const touchTarget = 48.0;
  static const buttonHeight = 56.0;
  static const navigationHeight = 80.0;
  static const icon = 24.0;
  static const compactIcon = 20.0;
  static const contentMaxWidth = 640.0;
}
