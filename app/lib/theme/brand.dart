import 'package:flutter/material.dart';

/// Avetti brand colours and the app's light/dark themes.
class Brand {
  Brand._();

  // From the Avetti logo
  static const blue = Color(0xFF2D529F);
  static const charcoal = Color(0xFF231F20);

  // Supporting tones
  static const blueDeep = Color(0xFF1A3367);
  static const navy = Color(0xFF101F42);
  static const blueLight = Color(0xFF8AA8E8); // primary on dark backgrounds

  // Call actions / states
  static const green = Color(0xFF1FA855);
  static const red = Color(0xFFE5484D);
  static const amber = Color(0xFFF5A524);
  static const grey = Color(0xFF8A93A6);

  /// Background of the in-call screen (both themes).
  static const callGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [blue, blueDeep, navy],
    stops: [0.0, 0.55, 1.0],
  );

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: blue, brightness: b).copyWith(
      primary: dark ? blueLight : blue,
      onPrimary: dark ? navy : Colors.white,
      primaryContainer: dark ? const Color(0xFF233B6F) : const Color(0xFFE6ECF8),
      onPrimaryContainer: dark ? const Color(0xFFDCE6FA) : navy,
      secondary: dark ? blueLight : blue,
      surface: dark ? const Color(0xFF171B23) : Colors.white,
      onSurface: dark ? const Color(0xFFE8EAEF) : charcoal,
      onSurfaceVariant: dark ? const Color(0xFF9BA4B6) : const Color(0xFF5F6778),
      surfaceContainerHighest: dark ? const Color(0xFF232935) : const Color(0xFFEEF1F7),
      surfaceContainerHigh: dark ? const Color(0xFF1E232D) : const Color(0xFFF3F5FA),
      outline: dark ? const Color(0xFF3A4250) : const Color(0xFFC9CFDB),
      outlineVariant: dark ? const Color(0xFF2A303C) : const Color(0xFFE3E7EF),
      error: red,
    );
    final background = dark ? const Color(0xFF0F1218) : const Color(0xFFF4F6FA);
    final fieldFill = dark ? const Color(0xFF1D222C) : const Color(0xFFF4F6FA);
    final radius12 = BorderRadius.circular(12);

    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b);
    final text = base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    );

    return base.copyWith(
      scaffoldBackgroundColor: background,
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
        shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        height: 68,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant)),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              fontSize: 12,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
            )),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: text.labelMedium
            ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelTextStyle: text.labelMedium
            ?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500, fontSize: 12),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fieldFill,
        border: OutlineInputBorder(borderRadius: radius12, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: radius12, borderSide: BorderSide(color: scheme.outlineVariant)),
        focusedBorder: OutlineInputBorder(
            borderRadius: radius12, borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        errorBorder: OutlineInputBorder(
            borderRadius: radius12, borderSide: const BorderSide(color: red)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: radius12),
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: radius12),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: scheme.primaryContainer,
          selectedForegroundColor: scheme.onPrimaryContainer,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1, thickness: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radius12),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius12,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }
}
