import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const Color primaryBlue = Color(0xFF0D47A1);
  static const Color accentTeal = Color(0xFF00796B);
  static const Color shakthiPink = Color(0xFFD81B60);
  static const Color nonShakthiBlue = Color(0xFF1976D2);

  static ThemeData lightTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryBlue,
      secondary: accentTeal,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFF4F7FB),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        titleTextStyle: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          letterSpacing: 0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
    );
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
