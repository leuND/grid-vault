import 'package:material_ui/material_ui.dart';

abstract final class LabBenchColors {
  static const Color graphiteInk = Color(0xFF1E2124);
  static const Color deepIndigo = Color(0xFF3F4A7A);
  static const Color fieldOlive = Color(0xFF5A6630);
  static const Color mossLight = Color(0xFFA3B06B);
  static const Color mutedPeriwinkle = Color(0xFF9AA3D6);
  static const Color finBlue = Color(0xFF7D87BA);
  static const Color labPaper = Color(0xFFF2EFE6);
  static const Color fogBlue = Color(0xFFDCE3EA);
  static const Color benchBlack = Color(0xFF16181B);
  static const Color steelGrey = Color(0xFF6E737A);
  static const Color copperTrace = Color(0xFFB5703A);
  static const Color cardSurface = Color(0xFFFAF8F2);
}

ThemeData buildLabBenchTheme() {
  const outlineVariant = Color(0xFFC8CDD4);

  return ThemeData(
    colorScheme: const ColorScheme(
      brightness: Brightness.light,
      primary: LabBenchColors.deepIndigo,
      onPrimary: Colors.white,
      primaryContainer: LabBenchColors.fogBlue,
      onPrimaryContainer: LabBenchColors.graphiteInk,
      secondary: LabBenchColors.fieldOlive,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFE5E9D6),
      onSecondaryContainer: LabBenchColors.graphiteInk,
      tertiary: LabBenchColors.copperTrace,
      onTertiary: Colors.white,
      surface: LabBenchColors.labPaper,
      onSurface: LabBenchColors.graphiteInk,
      onSurfaceVariant: LabBenchColors.steelGrey,
      outline: LabBenchColors.steelGrey,
      outlineVariant: outlineVariant,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: LabBenchColors.cardSurface,
      surfaceContainer: LabBenchColors.fogBlue,
      error: Color(0xFFB3261E),
      onError: Colors.white,
    ),
    scaffoldBackgroundColor: LabBenchColors.labPaper,
    appBarTheme: const AppBarTheme(
      backgroundColor: LabBenchColors.labPaper,
      foregroundColor: LabBenchColors.graphiteInk,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    cardTheme: CardThemeData(
      color: LabBenchColors.cardSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: outlineVariant),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: LabBenchColors.cardSurface,
      indicatorColor: LabBenchColors.fogBlue,
    ),
  );
}
