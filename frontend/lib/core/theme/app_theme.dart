import 'package:material_ui/material_ui.dart';

class AppTheme {
  // KSRTC brand palette (taken from the bus livery: red, silver, yellow stripe).
  static const Color ksrtcRed = Color(0xFFC62828);
  static const Color ksrtcRedDark = Color(0xFF8E1414);
  static const Color ksrtcSilver = Color(0xFF546E7A);
  static const Color ksrtcYellow = Color(0xFFFFC107);

  // Data-visualisation colours (kept stable for charts).
  static const Color primaryBlue = Color(0xFF0D47A1);
  static const Color accentTeal = Color(0xFF00796B);
  static const Color shakthiPink = Color(0xFFD81B60);
  static const Color nonShakthiBlue = Color(0xFF1976D2);

  static const Color surfaceBg = Color(0xFFF6F4F3);
  static const Color borderColor = Color(0xFFE7E1DF);

  static const LinearGradient brandGradient = LinearGradient(
    colors: [ksrtcRedDark, ksrtcRed, Color(0xFFD32F2F)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static ThemeData lightTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: ksrtcRed,
      primary: ksrtcRed,
      secondary: ksrtcSilver,
      tertiary: ksrtcYellow,
      onTertiary: Colors.black,
      brightness: Brightness.light,
    );

    final shape12 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: surfaceBg,
      visualDensity: VisualDensity.standard,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 2,
        backgroundColor: ksrtcRed,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: 0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: borderColor),
        ),
      ),
      chipTheme: ChipThemeData(
        color: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return const Color(0xFFE2E8F0);
          }
          if (states.contains(WidgetState.selected)) {
            return ksrtcRed;
          }
          return const Color(0xFFF1F5F9);
        }),
        backgroundColor: const Color(0xFFF1F5F9),
        disabledColor: const Color(0xFFE2E8F0),
        selectedColor: ksrtcRed,
        secondarySelectedColor: ksrtcRed,
        checkmarkColor: Colors.white,
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const BorderSide(color: ksrtcRed);
          }
          return const BorderSide(color: Color(0xFFD5DDE5));
        }),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        labelStyle: TextStyle(
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return Colors.white;
            }
            return const Color(0xFF1E293B);
          }),
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
        ),
        secondaryLabelStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: shape12,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: shape12,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: ksrtcRed, width: 1.6),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: ksrtcRed,
          selectedForegroundColor: Colors.white,
          shape: shape12,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF263238),
        shape: shape12,
      ),
      dividerTheme: const DividerThemeData(color: borderColor, thickness: 1),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: ksrtcRed),
    );
  }

  static ThemeData darkTheme() {
    const background = Color(0xFF101419);
    const surface = Color(0xFF1A2027);
    const border = Color(0xFF303943);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: ksrtcRed,
      primary: const Color(0xFFFF6B62),
      onPrimary: const Color(0xFF260604),
      secondary: const Color(0xFFB0BEC5),
      tertiary: ksrtcYellow,
      onTertiary: Colors.black,
      brightness: Brightness.dark,
      surface: surface,
    );

    final shape12 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: Color(0xFFF1F5F9)),
        bodyMedium: TextStyle(color: Color(0xFFF1F5F9)),
        bodySmall: TextStyle(color: Color(0xFFCBD5E1)),
        titleLarge: TextStyle(color: Color(0xFFF8FAFC)),
        titleMedium: TextStyle(color: Color(0xFFF1F5F9)),
        titleSmall: TextStyle(color: Color(0xFFF1F5F9)),
        labelLarge: TextStyle(color: Color(0xFFF1F5F9)),
        labelMedium: TextStyle(color: Color(0xFFE2E8F0)),
        labelSmall: TextStyle(color: Color(0xFFCBD5E1)),
      ),
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 2,
        backgroundColor: Color(0xFF8E1414),
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: 0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withValues(alpha: 0.2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: border),
        ),
      ),
      chipTheme: ChipThemeData(
        color: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return const Color(0xFF222A32);
          }
          if (states.contains(WidgetState.selected)) {
            return ksrtcRed;
          }
          return const Color(0xFF29313A);
        }),
        backgroundColor: const Color(0xFF29313A),
        disabledColor: const Color(0xFF222A32),
        selectedColor: ksrtcRed,
        secondarySelectedColor: ksrtcRed,
        checkmarkColor: Colors.white,
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const BorderSide(color: ksrtcRed);
          }
          return const BorderSide(color: Color(0xFF45515E));
        }),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        labelStyle: TextStyle(
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return Colors.white;
            }
            return const Color(0xFFF1F5F9);
          }),
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
        ),
        secondaryLabelStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: shape12,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: shape12,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF222A32),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFFF6B62), width: 1.6),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: ksrtcRed,
          selectedForegroundColor: Colors.white,
          shape: shape12,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF303943),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
        actionTextColor: const Color(0xFFFFB4AC),
        shape: shape12,
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 1),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: Color(0xFFFF6B62),
      ),
    );
  }

  static Color chipBackground(ThemeData theme, {required bool selected}) {
    if (selected) return ksrtcRed;
    return theme.brightness == Brightness.dark
        ? const Color(0xFF29313A)
        : const Color(0xFFF1F5F9);
  }

  static Color chipForeground(ThemeData theme, {required bool selected}) {
    if (selected) return Colors.white;
    return theme.brightness == Brightness.dark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF1E293B);
  }

  static BorderSide chipBorder(ThemeData theme, {required bool selected}) {
    if (selected) return const BorderSide(color: ksrtcRed);
    return BorderSide(
      color: theme.brightness == Brightness.dark
          ? const Color(0xFF45515E)
          : const Color(0xFFD5DDE5),
    );
  }

  static TextStyle chipLabelStyle(
    ThemeData theme, {
    required bool selected,
    double fontSize = 12.5,
  }) {
    return TextStyle(
      color: chipForeground(theme, selected: selected),
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      fontSize: fontSize,
    );
  }

  static Color accentText(ThemeData theme, Color accent) {
    return theme.brightness == Brightness.dark
        ? Color.lerp(accent, Colors.white, 0.60)!
        : Color.lerp(accent, Colors.black, 0.34)!;
  }

  static Color badgeColor(String label) {
    switch (label.toLowerCase()) {
      case 'very high':
      case 'overloaded':
      case 'critical':
      case 'priority 1 - critical':
        return const Color(0xFFC62828);
      case 'high':
      case 'priority 2 - high':
        return const Color(0xFFEF6C00);
      case 'medium':
      case 'moderate':
      case 'priority 3 - moderate':
        return const Color(0xFF1565C0);
      case 'low':
      case 'normal':
      case 'healthy capacity':
        return const Color(0xFF2E7D32);
      default:
        return const Color(0xFF455A64);
    }
  }
}
