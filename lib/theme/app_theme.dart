import 'package:material_ui/material_ui.dart';

/// Material 3 light and dark theme definitions for SmartRoom.
class AppTheme {
  const AppTheme._();

  static const Color _seedColor = Color(0xFF0E7490);
  static const Color temperatureColor = Color(0xFFEA580C);
  static const Color humidityColor = Color(0xFF0284C7);
  static const Color predictedTempColor = Color(0xFFF59E0B);
  static const Color predictedHumidityColor = Color(0xFF14B8A6);
  static const Color onlineColor = Color(0xFF15803D);
  static const Color onlineColorDark = Color(0xFF4ADE80);
  static const Color warningColor = Color(0xFFB45309);
  static const Color warningColorDark = Color(0xFFFBBF24);

  /// WCAG-accessible online status color matching the active brightness.
  static Color onlineColorFor(Brightness brightness) =>
      brightness == Brightness.dark ? onlineColorDark : onlineColor;

  /// WCAG-accessible warning status color matching the active brightness.
  static Color warningColorFor(Brightness brightness) =>
      brightness == Brightness.dark ? warningColorDark : warningColor;

  static ThemeData light() => _buildTheme(Brightness.light);

  static ThemeData dark() => _buildTheme(Brightness.dark);

  static ThemeMode resolveThemeMode(String storageKey) {
    switch (storageKey) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static ThemeData _buildTheme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: brightness,
    );
    final isDark = brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark
          ? const Color(0xFF0B1218)
          : const Color(0xFFF4F7FA),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? const Color(0xFF13202B) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: scheme.primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
    );
  }
}
