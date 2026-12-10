import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'design_tokens.dart';

/// Feedback and disabled roles that complement the Material color scheme.
@immutable
class KaripaColors extends ThemeExtension<KaripaColors> {
  final Color disabledSurface;
  final Color onDisabledSurface;
  final Color success;
  final Color warning;

  const KaripaColors({
    required this.disabledSurface,
    required this.onDisabledSurface,
    required this.success,
    required this.warning,
  });

  static const light = KaripaColors(
    disabledSurface: KaripaPalette.lightDisabled,
    onDisabledSurface: KaripaPalette.ink,
    success: KaripaStatusColors.lightSuccess,
    warning: KaripaStatusColors.lightWarning,
  );

  static const dark = KaripaColors(
    disabledSurface: KaripaPalette.darkDisabled,
    onDisabledSurface: KaripaPalette.darkSecondaryText,
    success: KaripaStatusColors.darkSuccess,
    warning: KaripaStatusColors.darkWarning,
  );

  static KaripaColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<KaripaColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  KaripaColors copyWith({
    Color? disabledSurface,
    Color? onDisabledSurface,
    Color? success,
    Color? warning,
  }) =>
      KaripaColors(
        disabledSurface: disabledSurface ?? this.disabledSurface,
        onDisabledSurface: onDisabledSurface ?? this.onDisabledSurface,
        success: success ?? this.success,
        warning: warning ?? this.warning,
      );

  @override
  KaripaColors lerp(ThemeExtension<KaripaColors>? other, double t) {
    if (other is! KaripaColors) return this;

    return KaripaColors(
      disabledSurface: Color.lerp(disabledSurface, other.disabledSurface, t)!,
      onDisabledSurface:
          Color.lerp(onDisabledSurface, other.onDisabledSurface, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
    );
  }
}

/// Theme-derived colors for the bottom navigation's bounded glass surface.
class KaripaNavigationMaterial {
  const KaripaNavigationMaterial._({
    required this.surface,
    required this.tint,
    required this.edge,
    required this.highlight,
    required this.reflection,
    required this.shadow,
    required this.selectionTint,
    required this.selectionEdge,
    required this.icon,
  });

  factory KaripaNavigationMaterial.from(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final neutral =
        Color.lerp(scheme.surface, scheme.surfaceContainerLow, 0.32)!;
    final surface =
        Color.lerp(neutral, scheme.primaryContainer, dark ? 0.24 : 0.34)!;
    final selection = Color.lerp(
        scheme.tertiaryContainer, scheme.primary, dark ? 0.15 : 0.18)!;
    return KaripaNavigationMaterial._(
      surface: surface,
      tint: surface.withValues(alpha: dark ? 0.82 : 0.79),
      edge: scheme.primary.withValues(alpha: dark ? 0.44 : 0.35),
      highlight: (dark ? scheme.onSurface : Colors.white)
          .withValues(alpha: dark ? 0.13 : 0.46),
      reflection: scheme.primary.withValues(alpha: dark ? 0.10 : 0.08),
      shadow: scheme.shadow.withValues(alpha: dark ? 0.30 : 0.18),
      selectionTint: selection.withValues(alpha: 0.88),
      selectionEdge: scheme.primary.withValues(alpha: 0.48),
      icon: dark ? scheme.onSurfaceVariant : scheme.primary,
    );
  }

  final Color surface;
  final Color tint;
  final Color edge;
  final Color highlight;
  final Color reflection;
  final Color shadow;
  final Color selectionTint;
  final Color selectionEdge;
  final Color icon;
}

class AppTheme {
  static final ThemeData lightTheme = buildTheme();
  static final ThemeData darkTheme = buildTheme(brightness: Brightness.dark);

  /// Disabling network fonts is a test seam, not an app setting change.
  static ThemeData buildTheme({
    Brightness brightness = Brightness.light,
    bool useGoogleFonts = true,
  }) {
    final dark = brightness == Brightness.dark;
    final scheme = _colorScheme(brightness);
    final tokens = dark ? KaripaColors.dark : KaripaColors.light;
    final text = _textTheme(scheme, useGoogleFonts);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.control),
    );
    final primaryStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(
          Size(AppSizes.touchTarget, AppSizes.buttonHeight)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(
          horizontal: AppSpacing.xl, vertical: AppSpacing.lg)),
      shape: WidgetStatePropertyAll(shape),
      textStyle: WidgetStatePropertyAll(text.labelLarge),
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? tokens.disabledSurface
              : scheme.primary),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? tokens.onDisabledSurface
              : scheme.onPrimary),
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: scheme.onSurface, width: 3);
        }
        return BorderSide(
          color: states.contains(WidgetState.disabled)
              ? scheme.outline
              : scheme.primary,
          width: 1.5,
        );
      }),
    );
    final secondaryStyle = primaryStyle.copyWith(
      backgroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? tokens.disabledSurface
              : scheme.surface),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled)
              ? tokens.onDisabledSurface
              : scheme.primary),
    );
    OutlineInputBorder inputBorder(Color color, double width) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      disabledColor: tokens.onDisabledSurface,
      textTheme: text,
      iconTheme: IconThemeData(color: scheme.onSurface, size: AppSizes.icon),
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      filledButtonTheme: FilledButtonThemeData(style: primaryStyle),
      elevatedButtonTheme: ElevatedButtonThemeData(style: primaryStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(style: secondaryStyle),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        disabledForegroundColor: tokens.onDisabledSurface,
        minimumSize: const Size(AppSizes.touchTarget, AppSizes.touchTarget),
        textStyle: text.labelLarge,
      )),
      iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
        foregroundColor: scheme.primary,
        minimumSize: const Size.square(AppSizes.touchTarget),
      )),
      appBarTheme: AppBarThemeData(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.primary,
        surfaceTintColor: scheme.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleLarge,
        centerTitle: false,
      ),
      drawerTheme: DrawerThemeData(
          backgroundColor: scheme.surface, surfaceTintColor: scheme.surface),
      navigationRailTheme: NavigationRailThemeData(
          backgroundColor: scheme.surface,
          indicatorColor: scheme.tertiaryContainer,
          selectedIconTheme: IconThemeData(color: scheme.onTertiaryContainer)),
      bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: scheme.surfaceContainer,
          modalBackgroundColor: scheme.surfaceContainer,
          surfaceTintColor: scheme.surfaceContainer),
      dialogTheme: DialogThemeData(
          backgroundColor: scheme.surfaceContainerLow,
          surfaceTintColor: scheme.surfaceContainerLow),
      popupMenuTheme: PopupMenuThemeData(
          color: scheme.surfaceContainerLow,
          surfaceTintColor: scheme.surfaceContainerLow),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.card),
            side: BorderSide(color: scheme.outlineVariant)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        labelStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        hintStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        errorStyle: text.bodySmall?.copyWith(color: scheme.error),
        errorMaxLines: 4,
        border: inputBorder(scheme.outline, 1),
        enabledBorder: inputBorder(scheme.outline, 1),
        disabledBorder: inputBorder(scheme.outlineVariant, 1),
        focusedBorder: inputBorder(scheme.primary, 3),
        errorBorder: inputBorder(scheme.error, 2),
        focusedErrorBorder: inputBorder(scheme.error, 3),
        contentPadding: const EdgeInsets.all(AppSpacing.lg),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: AppSizes.navigationHeight,
        backgroundColor: scheme.surface,
        surfaceTintColor: scheme.surface,
        indicatorColor: scheme.tertiaryContainer,
        indicatorShape:
            StadiumBorder(side: BorderSide(color: scheme.outline, width: 1.5)),
        labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? scheme.onTertiaryContainer
                  : scheme.onSurface,
            )),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: scheme.surface,
        selectedItemColor: scheme.primary,
        unselectedItemColor: scheme.onSurfaceVariant,
        selectedLabelStyle:
            text.labelMedium?.copyWith(fontWeight: FontWeight.w800),
        unselectedLabelStyle: text.labelMedium,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.tertiaryContainer,
        disabledColor: tokens.disabledSurface,
        labelStyle: text.labelMedium?.copyWith(
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return tokens.onDisabledSurface;
            }
            return states.contains(WidgetState.selected)
                ? scheme.onTertiaryContainer
                : scheme.onSurface;
          }),
        ),
        checkmarkColor: scheme.onTertiaryContainer,
        side: WidgetStateBorderSide.resolveWith((states) => BorderSide(
            color: states.contains(WidgetState.selected) &&
                    !states.contains(WidgetState.disabled)
                ? scheme.primary
                : scheme.outline)),
        padding: const EdgeInsets.all(AppSpacing.sm),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          selectedBackgroundColor: scheme.tertiaryContainer,
          selectedForegroundColor: scheme.onTertiaryContainer,
          side: BorderSide(color: scheme.outline),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerLow,
        circularTrackColor: scheme.surfaceContainerLow,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        smallSizeConstraints: const BoxConstraints.tightFor(
            width: AppSizes.touchTarget, height: AppSizes.touchTarget),
        shape:
            shape.copyWith(side: BorderSide(color: scheme.outline, width: 1.5)),
        elevation: 0,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.surface),
        checkColor: WidgetStatePropertyAll(scheme.onPrimary),
        side: BorderSide(color: scheme.outline, width: 2),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return scheme.outline;
          return states.contains(WidgetState.selected)
              ? scheme.onTertiaryContainer
              : scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return tokens.disabledSurface;
          }
          return states.contains(WidgetState.selected)
              ? scheme.tertiaryContainer
              : scheme.surface;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) &&
                    !states.contains(WidgetState.disabled)
                ? scheme.primary
                : scheme.outline),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.outline,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.16),
        activeTickMarkColor: scheme.onPrimary,
        inactiveTickMarkColor: scheme.surface,
        valueIndicatorColor: scheme.primary,
        valueIndicatorTextStyle:
            TextStyle(color: scheme.onPrimary, fontWeight: FontWeight.w600),
      ),
      dividerTheme:
          DividerThemeData(color: scheme.outlineVariant, space: AppSpacing.xl),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.inverseSurface,
        contentTextStyle:
            text.bodyMedium?.copyWith(color: scheme.onInverseSurface),
        actionTextColor: scheme.onInverseSurface,
        behavior: SnackBarBehavior.floating,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.outline.withValues(alpha: 0.28),
        selectionHandleColor: scheme.primary,
      ),
      extensions: [tokens],
    );
  }

  static ColorScheme _colorScheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background =
        dark ? KaripaPalette.darkBackground : KaripaPalette.merino;
    final cardSurface = dark ? KaripaPalette.ink : KaripaPalette.warmIvory;
    final featureSurface =
        dark ? KaripaPalette.darkFeature : KaripaPalette.paleBlue;
    final selectedContainer = dark
        ? Color.lerp(featureSurface, KaripaPalette.rockBlue, 0.13)!
        : KaripaPalette.paleBlue;
    final primary = dark ? KaripaPalette.rockBlue : KaripaPalette.veniceBlue;
    final textPrimary = dark ? KaripaPalette.paleBlue : KaripaPalette.ink;
    final textSecondary =
        dark ? KaripaPalette.darkSecondaryText : KaripaPalette.ink;
    final onSelected = dark ? textPrimary : primary;
    final divider = Color.alphaBlend(
      KaripaPalette.sageGreen.withValues(alpha: dark ? 0.12 : 0.18),
      dark ? KaripaPalette.darkDivider : KaripaPalette.lightDivider,
    );
    final error =
        dark ? KaripaStatusColors.darkError : KaripaStatusColors.lightError;
    return ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: dark ? KaripaPalette.ink : KaripaPalette.merino,
      primaryContainer: featureSurface,
      onPrimaryContainer: onSelected,
      primaryFixed: KaripaPalette.paleBlue,
      primaryFixedDim: KaripaPalette.rockBlue,
      onPrimaryFixed: KaripaPalette.ink,
      onPrimaryFixedVariant: KaripaPalette.ink,
      secondary: KaripaPalette.rockBlue,
      onSecondary: KaripaPalette.ink,
      secondaryContainer: featureSurface,
      onSecondaryContainer: textPrimary,
      secondaryFixed: KaripaPalette.paleBlue,
      secondaryFixedDim: KaripaPalette.rockBlue,
      onSecondaryFixed: KaripaPalette.ink,
      onSecondaryFixedVariant: KaripaPalette.ink,
      tertiary: selectedContainer,
      onTertiary: onSelected,
      tertiaryContainer: selectedContainer,
      onTertiaryContainer: onSelected,
      tertiaryFixed: KaripaPalette.paleBlue,
      tertiaryFixedDim: KaripaPalette.paleBlue,
      onTertiaryFixed: KaripaPalette.veniceBlue,
      onTertiaryFixedVariant: KaripaPalette.veniceBlue,
      error: error,
      onError: dark ? KaripaPalette.ink : KaripaPalette.merino,
      errorContainer: dark
          ? KaripaStatusColors.darkErrorContainer
          : KaripaStatusColors.lightErrorContainer,
      onErrorContainer: error,
      surface: background,
      onSurface: textPrimary,
      surfaceDim: cardSurface,
      surfaceBright: background,
      surfaceContainerLowest: background,
      surfaceContainerLow: cardSurface,
      surfaceContainer: cardSurface,
      surfaceContainerHigh: cardSurface,
      surfaceContainerHighest: cardSurface,
      onSurfaceVariant: textSecondary,
      outline: dark ? KaripaPalette.darkOutline : KaripaPalette.lightOutline,
      outlineVariant: divider,
      inverseSurface: dark ? KaripaPalette.merino : KaripaPalette.ink,
      onInverseSurface: dark ? KaripaPalette.ink : KaripaPalette.merino,
      inversePrimary: dark ? KaripaPalette.veniceBlue : KaripaPalette.rockBlue,
      shadow: KaripaPalette.ink,
      scrim: KaripaPalette.ink,
      surfaceTint: background,
    );
  }

  static TextTheme _textTheme(ColorScheme scheme, bool useGoogleFonts) {
    final heading = scheme.brightness == Brightness.dark
        ? scheme.onSurface
        : scheme.primary;

    TextStyle display(double size) {
      final style = TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w800,
          height: 1.15,
          letterSpacing: -0.6,
          color: heading);
      return useGoogleFonts
          ? GoogleFonts.manrope(textStyle: style)
          : style.copyWith(fontFamily: 'Manrope');
    }

    TextStyle body(double size, FontWeight weight, {Color? color}) {
      final style = TextStyle(
          fontSize: size,
          fontWeight: weight,
          height: 1.4,
          color: color ?? scheme.onSurface);
      return useGoogleFonts
          ? GoogleFonts.inter(textStyle: style)
          : style.copyWith(fontFamily: 'Inter');
    }

    return TextTheme(
      displayLarge: display(48),
      displayMedium: display(40),
      displaySmall: display(36),
      headlineLarge: display(32),
      headlineMedium: display(28),
      headlineSmall: display(24),
      titleLarge: body(22, FontWeight.w700, color: heading),
      titleMedium: body(18, FontWeight.w700, color: heading),
      titleSmall: body(16, FontWeight.w700, color: heading),
      bodyLarge: body(18, FontWeight.w400),
      bodyMedium: body(16, FontWeight.w400),
      bodySmall: body(14, FontWeight.w400),
      labelLarge: body(16, FontWeight.w700),
      labelMedium: body(14, FontWeight.w600),
      labelSmall: body(14, FontWeight.w600),
    );
  }
}
