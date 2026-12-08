import 'dart:io';

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

final ValueNotifier<ThemeMode> appThemeMode = ValueNotifier(ThemeMode.system);
final ValueNotifier<bool> appDynamicColor = ValueNotifier(false);

Future<void> loadSavedThemeMode() async {
  try {
    final file = File(p.join(await getDatabasesPath(), 'theme_mode.txt'));
    if (!await file.exists()) return;
    final raw = (await file.readAsString()).trim();
    appThemeMode.value = switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  } catch (_) {}
}

Future<void> setAppThemeMode(ThemeMode mode) async {
  appThemeMode.value = mode;
  try {
    final file = File(p.join(await getDatabasesPath(), 'theme_mode.txt'));
    await file.writeAsString(mode.name);
  } catch (_) {}
}

Future<void> loadSavedDynamicColor() async {
  try {
    final file = File(p.join(await getDatabasesPath(), 'dynamic_color.txt'));
    if (!await file.exists()) return;
    appDynamicColor.value = (await file.readAsString()).trim() == 'true';
  } catch (_) {}
}

Future<void> setAppDynamicColor(bool enabled) async {
  appDynamicColor.value = enabled;
  try {
    final file = File(p.join(await getDatabasesPath(), 'dynamic_color.txt'));
    await file.writeAsString(enabled ? 'true' : 'false');
  } catch (_) {}
}

abstract final class LabBenchColors {
  static const Color graphiteInk = Color(0xFF1F1B16);
  static const Color deepIndigo = Color(0xFF3F4A7A);
  static const Color fieldOlive = Color(0xFF5A6630);
  static const Color mossLight = Color(0xFFA3B06B);
  static const Color mutedPeriwinkle = Color(0xFF9AA3D6);
  static const Color finBlue = Color(0xFF7D87BA);
  static const Color labPaper = Color(0xFFF7F4EE);
  static const Color fogBlue = Color(0xFFEFE9DF);
  static const Color benchBlack = Color(0xFF161513);
  static const Color benchCard = Color(0xFF1C1A18);
  static const Color benchRaised = Color(0xFF262421);
  static const Color benchInk = Color(0xFFEFE9DE);
  static const Color benchSecondary = Color(0xFFAAA398);
  static const Color steelGrey = Color(0xFF5E554A);
  static const Color copperTrace = Color(0xFFB5703A);
  static const Color cardSurface = Color(0xFFFDFBF7);
}

final TextStyle _monoBase = GoogleFonts.ibmPlexMono(
  fontFeatures: const [FontFeature.tabularFigures()],
);

TextStyle monoFigureStyle(
  BuildContext context, {
  double? fontSize,
  Color? color,
  FontWeight fontWeight = FontWeight.w500,
}) {
  final base = Theme.of(context).textTheme.bodyMedium;
  return _monoBase.copyWith(
    fontSize: fontSize ?? base?.fontSize ?? 14,
    fontWeight: fontWeight,
    color: color ?? Theme.of(context).colorScheme.onSurface,
  );
}

ThemeData buildLabBenchTheme() => buildStoicLightTheme();

ThemeData buildThemeFromScheme(ColorScheme scheme) => _buildStoicTheme(
  scheme: scheme,
  primaryActionBg: scheme.primary,
  primaryActionFg: scheme.onPrimary,
);

ThemeData buildStoicLightTheme() {
  const hairline = Color(0x141F1B16); // primary text at 8%
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: LabBenchColors.fieldOlive,
    onPrimary: LabBenchColors.cardSurface,
    primaryContainer: LabBenchColors.fogBlue,
    onPrimaryContainer: LabBenchColors.graphiteInk,
    secondary: LabBenchColors.deepIndigo,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFE5E9D6),
    onSecondaryContainer: LabBenchColors.graphiteInk,
    tertiary: LabBenchColors.copperTrace,
    onTertiary: Colors.white,
    surface: LabBenchColors.labPaper,
    onSurface: LabBenchColors.graphiteInk,
    onSurfaceVariant: LabBenchColors.steelGrey,
    outline: LabBenchColors.steelGrey,
    outlineVariant: hairline,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: LabBenchColors.cardSurface,
    surfaceContainer: LabBenchColors.fogBlue,
    error: Color(0xFFDC2626),
    onError: Colors.white,
  );
  return _buildStoicTheme(
    scheme: scheme,
    primaryActionBg: LabBenchColors.graphiteInk,
    primaryActionFg: LabBenchColors.cardSurface,
  );
}

ThemeData buildStoicDarkTheme() {
  const hairline = Color(0x14EFE9DE); // primary text at 8%
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: LabBenchColors.mossLight,
    onPrimary: LabBenchColors.benchBlack,
    primaryContainer: LabBenchColors.benchRaised,
    onPrimaryContainer: LabBenchColors.benchInk,
    secondary: LabBenchColors.finBlue,
    onSecondary: LabBenchColors.benchBlack,
    secondaryContainer: Color(0xFF2B2E24),
    onSecondaryContainer: LabBenchColors.benchInk,
    tertiary: LabBenchColors.copperTrace,
    onTertiary: LabBenchColors.benchBlack,
    surface: LabBenchColors.benchBlack,
    onSurface: LabBenchColors.benchInk,
    onSurfaceVariant: LabBenchColors.benchSecondary,
    outline: LabBenchColors.benchSecondary,
    outlineVariant: hairline,
    surfaceContainerLowest: Color(0xFF12110F),
    surfaceContainerLow: LabBenchColors.benchCard,
    surfaceContainer: LabBenchColors.benchRaised,
    error: Color(0xFFE5484D),
    onError: LabBenchColors.benchBlack,
  );
  return _buildStoicTheme(
    scheme: scheme,
    primaryActionBg: LabBenchColors.benchInk,
    primaryActionFg: LabBenchColors.benchBlack,
  );
}

ThemeData _buildStoicTheme({
  required ColorScheme scheme,
  required Color primaryActionBg,
  required Color primaryActionFg,
}) {
  final baseText = GoogleFonts.dmSansTextTheme(
    scheme.brightness == Brightness.dark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme,
  ).apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);

  final textTheme = baseText.copyWith(
    headlineLarge: GoogleFonts.newsreader(
      fontSize: 30,
      fontWeight: FontWeight.w500,
      height: 1.15,
      color: scheme.onSurface,
    ),
    headlineMedium: GoogleFonts.newsreader(
      fontSize: 26,
      fontWeight: FontWeight.w500,
      height: 1.18,
      color: scheme.onSurface,
    ),
    headlineSmall: GoogleFonts.newsreader(
      fontSize: 22,
      fontWeight: FontWeight.w500,
      height: 1.2,
      color: scheme.onSurface,
    ),
    titleLarge: GoogleFonts.newsreader(
      fontSize: 20,
      fontWeight: FontWeight.w500,
      height: 1.2,
      color: scheme.onSurface,
    ),
    titleMedium: baseText.titleMedium?.copyWith(fontWeight: FontWeight.w500),
    titleSmall: baseText.titleSmall?.copyWith(fontWeight: FontWeight.w500),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    textTheme: textTheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primaryActionBg,
        foregroundColor: primaryActionFg,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.primary, width: 1.2),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      side: BorderSide(color: scheme.outlineVariant),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.surfaceContainer,
    ),
  );
}
