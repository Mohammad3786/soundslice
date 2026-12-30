import 'package:material_ui/material_ui.dart';

class StudioColors {
  static const bg = Color(0xFF0D1117);
  static const surface = Color(0xFF161B22);
  static const surfaceElevated = Color(0xFF1F2733);
  static const border = Color(0xFF2D3748);
  static const textPrimary = Color(0xFFF3F4F6);
  static const textSecondary = Color(0xFF9CA3AF);
  static const accent = Color(0xFF38BDF8);
  static const success = Color(0xFF34D399);
  static const warning = Color(0xFFFBBF24);
  static const danger = Color(0xFFF87171);
  static const proGold = Color(0xFFF59E0B);
}

ThemeData buildStudioTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: StudioColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: StudioColors.accent,
      secondary: StudioColors.success,
      surface: StudioColors.surface,
      error: StudioColors.danger,
      onPrimary: Color(0xFF06131E),
      onSurface: StudioColors.textPrimary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: StudioColors.surface,
      foregroundColor: StudioColors.textPrimary,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: StudioColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: StudioColors.border),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: StudioColors.accent,
      thumbColor: StudioColors.accent,
      inactiveTrackColor: StudioColors.border,
      overlayShape: RoundSliderOverlayShape(overlayRadius: 20),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48), // PRD accessibility requirement
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: StudioColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: StudioColors.surfaceElevated,
      contentTextStyle: const TextStyle(color: StudioColors.textPrimary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
