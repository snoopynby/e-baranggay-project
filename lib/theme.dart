import 'package:flutter/material.dart';

const Color navy = Color(0xFF14284D);
const Color primaryBlue = Color(0xFF193B78);
const Color maroon = Color(0xFF702B36);
const Color goldenYellow = Color(0xFFEBCB50);
const Color offWhite = Color(0xFFF4F6FA);

final ThemeData portalTheme = ThemeData(
  useMaterial3: true,
  scaffoldBackgroundColor: offWhite,
  colorScheme: ColorScheme.fromSeed(
    seedColor: primaryBlue,
    primary: primaryBlue,
    secondary: maroon,
    tertiary: goldenYellow,
    surface: Colors.white,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: primaryBlue,
    foregroundColor: Colors.white,
    elevation: 0,
    centerTitle: false,
  ),
  // FIXED: Changed CardTheme to CardThemeData
  cardTheme: CardThemeData(
    color: Colors.white,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: Color(0xFFE4E7EC)),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: maroon,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  ),
);