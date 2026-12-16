import 'package:flutter/material.dart';

// Paleta tomada del icono de SolPerú: verde neón, dorado/naranja del sol y negro profundo.
const kNeon = Color(0xFF3DDC11); // verde neón brillante (modo oscuro)
const kGreen = Color(0xFF159A00); // verde principal (modo claro)
const kGreenDeep = Color(0xFF0B5E0B);
const kGold = Color(0xFFFFB800);
const kOrange = Color(0xFFFF7A00);
const kInk = Color(0xFF040A04); // fondo oscuro
const kInk2 = Color(0xFF0C170C); // tarjetas oscuras
const kLightBg = Color(0xFFF3F8F1);

const kHero = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF0E3A0E), Color(0xFF040A04)],
);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final primary = dark ? kNeon : kGreen;
  final scheme = ColorScheme.fromSeed(seedColor: kGreen, brightness: b).copyWith(
    primary: primary,
    onPrimary: dark ? kInk : Colors.white,
    secondary: kGold,
    secondaryContainer: dark ? const Color(0xFF14391A) : const Color(0xFFD8F5CF),
    onSecondaryContainer: dark ? const Color(0xFFBFF5B0) : const Color(0xFF0A4A00),
    surface: dark ? kInk : kLightBg,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? kInk : kLightBg,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? kInk2 : Colors.white,
      indicatorColor: dark ? const Color(0xFF14391A) : const Color(0xFFD8F5CF),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
