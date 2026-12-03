import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Palette: a night commute along a coastal line full of tunnels.
abstract final class P {
  static const galleria = Color(0xFF0F1A2B); // background
  static const vagone = Color(0xFF172539); // raised surface
  static const vagoneAlto = Color(0xFF1E2F48);
  static const binario = Color(0xFF2A3B55); // lines, outlines
  static const gesso = Color(0xFFE9EEF5); // ink
  static const nebbia = Color(0xFF8B9BB4); // muted ink

  static const mare = Color(0xFF34D1B6); // good
  static const ginestra = Color(0xFFF5C04A); // medium
  static const corallo = Color(0xFFFF6F5E); // poor
  static const tunnel = Color(0xFF5A6B86); // no connection
}

const _display = 'BarlowCondensed';
const _body = 'Barlow';
const tabular = [FontFeature.tabularFigures()];

ThemeData buildTheme() {
  final scheme = const ColorScheme.dark(
    surface: P.galleria,
    onSurface: P.gesso,
    onSurfaceVariant: P.nebbia,
    primary: P.mare,
    onPrimary: P.galleria,
    secondary: P.ginestra,
    error: P.corallo,
    onError: P.galleria,
    outline: P.binario,
    outlineVariant: P.binario,
    surfaceContainer: P.vagone,
    surfaceContainerHigh: P.vagoneAlto,
  );

  const text = TextTheme(
    displayLarge: TextStyle(
        fontFamily: _display,
        fontWeight: FontWeight.w600,
        fontSize: 128,
        height: 0.9,
        letterSpacing: -2,
        fontFeatures: tabular),
    displaySmall: TextStyle(
        fontFamily: _display, fontWeight: FontWeight.w600, fontSize: 40, height: 1.0),
    headlineSmall: TextStyle(
        fontFamily: _display,
        fontWeight: FontWeight.w600,
        fontSize: 28,
        height: 1.1,
        fontFeatures: tabular),
    titleLarge: TextStyle(
        fontFamily: _display, fontWeight: FontWeight.w500, fontSize: 22, height: 1.2),
    titleMedium: TextStyle(
        fontFamily: _display,
        fontWeight: FontWeight.w500,
        fontSize: 18,
        height: 1.25,
        fontFeatures: tabular),
    bodyLarge: TextStyle(fontFamily: _body, fontSize: 16, height: 1.45),
    bodyMedium: TextStyle(fontFamily: _body, fontSize: 14, height: 1.45),
    bodySmall: TextStyle(fontFamily: _body, fontSize: 12.5, height: 1.4),
    labelLarge: TextStyle(fontFamily: _body, fontWeight: FontWeight.w500, fontSize: 16),
    labelMedium: TextStyle(fontFamily: _body, fontSize: 13, fontFeatures: tabular),
    labelSmall: TextStyle(fontFamily: _body, fontSize: 11.5, fontFeatures: tabular),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: P.galleria,
    fontFamily: _body,
    textTheme: text.apply(bodyColor: P.gesso, displayColor: P.gesso),
    appBarTheme: const AppBarTheme(
      backgroundColor: P.galleria,
      surfaceTintColor: Colors.transparent,
      foregroundColor: P.gesso,
      elevation: 0,
      titleTextStyle: TextStyle(
          fontFamily: _display, fontWeight: FontWeight.w500, fontSize: 22, color: P.gesso),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(60),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
            fontFamily: _display, fontWeight: FontWeight.w600, fontSize: 22),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: P.vagoneAlto,
      contentTextStyle: TextStyle(fontFamily: _body, color: P.gesso),
      behavior: SnackBarBehavior.floating,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: P.vagone),
    dividerColor: P.binario,
  );
}

/// Shared-axis-like fade+slide for screen transitions (motion that answers a tap).
PageRoute<T> appRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, a, _, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(c),
            child: child,
          ),
        );
      },
    );
