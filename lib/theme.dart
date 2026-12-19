import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Warna mengikuti gaya Pixelfed: putih bersih, teks hitam pekat, aksen biru, like merah.
const likeColor = Color(0xFFEF4444);
const accentColor = Color(0xFF0066CC);

/// Pilihan tema aplikasi (ikut sistem, terang, atau gelap).
final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);

Future<void> loadThemeMode() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    themeMode.value = switch (prefs.getString('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  } catch (_) {}
}

Future<void> saveThemeMode(ThemeMode mode) async {
  themeMode.value = mode;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme', mode.name);
  } catch (_) {}
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
  final ink = dark ? const Color(0xFFF5F5F7) : const Color(0xFF111113);
  final tile = dark ? const Color(0xFF1C1C1E) : const Color(0xFFF5F5F7);
  final line = dark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA);
  final scheme = ColorScheme.fromSeed(
    seedColor: accentColor,
    brightness: brightness,
  ).copyWith(
    primary: dark ? const Color(0xFF4DA3FF) : accentColor,
    surface: bg,
    onSurface: ink,
    surfaceContainerHighest: tile,
    outlineVariant: line,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bg,
      indicatorColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      height: 58,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
    ),
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tile,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorColor: ink,
      labelColor: ink,
      unselectedLabelColor: dark ? const Color(0xFF8E8E93) : const Color(0xFF86868B),
      dividerColor: line,
    ),
  );
}
