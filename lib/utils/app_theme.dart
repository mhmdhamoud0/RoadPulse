import 'package:flutter/material.dart';

import '../models/road_incident.dart';

/// All colors used in the app live here, so the look stays consistent
/// and can be changed in one place.
///
/// Style: "premium dark dashboard".
///
/// The palette is built on a slate scale (greys with a slight blue
/// undertone) instead of pure black/grey, which reads as calmer and more
/// "product-like". Every color has a single job:
///   - emerald  = the brand and anything you can tap to act
///   - rose / amber / blue = the three incident types, nothing else
///   - slate    = backgrounds and text
class AppColors {
  AppColors._(); // Not meant to be instantiated.

  // Base layers, from back to front (deep slate-navy).
  static const background = Color(0xFF0A0E14);
  static const surface = Color(0xFF111720);
  static const surfaceRaised = Color(0xFF18202B);

  /// Frosted glass: a see-through white tint plus a faint white border.
  static const glass = Color(0x0DFFFFFF); // ~5% white
  static const glassStrong = Color(0xD9111720); // cards over the map
  static const glassBorder = Color(0x17FFFFFF); // ~9% white

  // Text (slate scale: high, medium, low emphasis).
  static const textPrimary = Color(0xFFE6EDF5);
  static const textSecondary = Color(0xFF94A3B8);
  static const textMuted = Color(0xFF64748B);

  // Brand accent: emerald "pulse" green.
  static const accent = Color(0xFF34D399);
  static const onAccent = Color(0xFF042F1E);

  // One color per incident type, tuned to equal brightness so no type
  // shouts louder than the others.
  static const pothole = Color(0xFFFB7185); // rose
  static const bump = Color(0xFFFBBF24); // amber
  static const traffic = Color(0xFF60A5FA); // blue

  static const danger = Color(0xFFF87171);
}

/// Spacing scale. Fixed steps keep margins consistent between screens.
class AppSpacing {
  AppSpacing._();

  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;

  static const radius = 20.0;
  static const radiusSmall = 12.0;

  /// Space to leave at the bottom of scrolling pages so the last item is
  /// not hidden behind the floating navigation bar.
  static const navClearance = 112.0;
}

/// Soft colored glow used under accent buttons, markers and selected cards.
/// Kept subtle on purpose: strong glows look flashy rather than premium.
List<BoxShadow> glow(Color color, {double strength = 0.3, double blur = 24}) =>
    [BoxShadow(color: color.withValues(alpha: strength), blurRadius: blur)];

/// Adds display info (label, icon, color) to [IncidentType].
///
/// An `extension` lets us write `incident.type.color` even though the enum
/// itself lives in the models folder and knows nothing about the UI.
extension IncidentTypeStyle on IncidentType {
  String get label => switch (this) {
        IncidentType.pothole => 'Pothole',
        IncidentType.bump => 'Bump',
        IncidentType.traffic => 'Traffic',
      };

  String get pluralLabel => switch (this) {
        IncidentType.pothole => 'Potholes',
        IncidentType.bump => 'Bumps',
        IncidentType.traffic => 'Traffic',
      };

  IconData get icon => switch (this) {
        IncidentType.pothole => Icons.warning_amber_rounded,
        IncidentType.bump => Icons.vibration_rounded,
        IncidentType.traffic => Icons.traffic_rounded,
      };

  Color get color => switch (this) {
        IncidentType.pothole => AppColors.pothole,
        IncidentType.bump => AppColors.bump,
        IncidentType.traffic => AppColors.traffic,
      };
}

extension TrafficSeverityStyle on TrafficSeverity {
  String get label => switch (this) {
        TrafficSeverity.slow => 'Slow',
        TrafficSeverity.heavy => 'Heavy',
        TrafficSeverity.blocked => 'Blocked',
      };
}

/// How a new screen enters: it fades in while sliding a short distance from
/// the right, and the screen underneath drifts slightly left. Going back
/// plays the same thing in reverse.
///
/// `animation` runs 0 → 1 as *this* page opens; `secondaryAnimation` runs
/// 0 → 1 when *another* page opens on top of it.
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // `drive` + `chain` turns the 0 → 1 value into an eased offset.
    final slideIn = animation.drive(
      Tween(begin: const Offset(0.12, 0), end: Offset.zero)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    final fadeIn = animation.drive(CurveTween(curve: Curves.easeOut));
    final slideAway = secondaryAnimation.drive(
      Tween(begin: Offset.zero, end: const Offset(-0.06, 0))
          .chain(CurveTween(curve: Curves.easeOutCubic)),
    );

    return SlideTransition(
      position: slideAway,
      child: FadeTransition(
        opacity: fadeIn,
        child: SlideTransition(position: slideIn, child: child),
      ),
    );
  }
}

/// Builds the single [ThemeData] used by the whole app.
class AppTheme {
  AppTheme._();

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: Brightness.dark,
    ).copyWith(
      primary: AppColors.accent,
      onPrimary: AppColors.onAccent,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.glassBorder,
      error: AppColors.danger,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: colorScheme);

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.background,
      // Every pushed screen (Report Traffic, Export) uses our transition.
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: const SmoothPageTransitionsBuilder(),
        },
      ),
      // Tap ripples tinted with the accent instead of plain white.
      splashColor: AppColors.accent.withValues(alpha: 0.08),
      highlightColor: AppColors.accent.withValues(alpha: 0.04),
      textTheme: base.textTheme
          .copyWith(
            // Large page titles ("My Road Log").
            headlineLarge: const TextStyle(
                fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1),
            headlineMedium: const TextStyle(
                fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.6),
            titleLarge: const TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3),
            titleMedium: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.1),
            bodyMedium: const TextStyle(fontSize: 14, height: 1.4),
          )
          .apply(
            bodyColor: AppColors.textPrimary,
            displayColor: AppColors.textPrimary,
          ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.onAccent,
          disabledBackgroundColor: AppColors.surfaceRaised,
          disabledForegroundColor: AppColors.textMuted,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusSmall + 4),
          ),
          textStyle: const TextStyle(
              fontWeight: FontWeight.w800, fontSize: 16, letterSpacing: 0.2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: AppColors.glassBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusSmall + 4),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.accent,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.glass,
        hintStyle: const TextStyle(color: AppColors.textMuted),
        contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.md + 2),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusSmall + 4),
          borderSide: const BorderSide(color: AppColors.glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusSmall + 4),
          borderSide: const BorderSide(color: AppColors.glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusSmall + 4),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: AppColors.glass,
          selectedBackgroundColor: AppColors.accent.withValues(alpha: 0.15),
          selectedForegroundColor: AppColors.accent,
          side: const BorderSide(color: AppColors.glassBorder),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? AppColors.onAccent
                : AppColors.textSecondary),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? AppColors.accent
                : AppColors.surfaceRaised),
        trackOutlineColor:
            const WidgetStatePropertyAll(AppColors.glassBorder),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.surfaceRaised,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.glassBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radius),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        dragHandleColor: AppColors.textMuted,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceRaised,
        contentTextStyle: TextStyle(
            color: AppColors.textPrimary, fontWeight: FontWeight.w600),
        // Lift snackbars above the floating navigation bar.
        insetPadding: EdgeInsets.fromLTRB(16, 0, 16, 100),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          side: BorderSide(color: AppColors.glassBorder),
        ),
      ),
      progressIndicatorTheme:
          const ProgressIndicatorThemeData(color: AppColors.accent),
      dividerTheme:
          const DividerThemeData(color: AppColors.glassBorder, space: 1),
    );
  }
}
