import 'package:flutter/material.dart';

import 'screens/home.dart';
import 'storage/local_wardrobe_repository.dart';

/// Colori della versione web (apps/web/src/app/globals.css), chiaro e scuro.
class DressItColors {
  static const lightBg = Color(0xFFF7F5F2);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSubtle = Color(0xFFEFEBE6);
  static const lightLine = Color(0xFFE4DED6);
  static const lightFg = Color(0xFF1F1B2E);
  static const lightMuted = Color(0xFF6F6A78);
  static const lightAccent = Color(0xFF6A4CFF);
  static const lightDanger = Color(0xFFC62F3B);

  static const darkBg = Color(0xFF141220);
  static const darkSurface = Color(0xFF1F1B2E);
  static const darkSubtle = Color(0xFF2A2540);
  static const darkLine = Color(0xFF322C4A);
  static const darkFg = Color(0xFFF2EFFA);
  static const darkMuted = Color(0xFFA59FB8);
  static const darkAccent = Color(0xFFF5C26B);
  static const darkDanger = Color(0xFFFF6B76);
}

ThemeData _theme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme(
    brightness: b,
    primary: dark ? DressItColors.darkAccent : DressItColors.lightAccent,
    onPrimary: dark ? DressItColors.darkSurface : Colors.white,
    secondary: dark ? DressItColors.darkAccent : DressItColors.lightAccent,
    onSecondary: dark ? DressItColors.darkSurface : Colors.white,
    error: dark ? DressItColors.darkDanger : DressItColors.lightDanger,
    onError: Colors.white,
    surface: dark ? DressItColors.darkSurface : DressItColors.lightSurface,
    onSurface: dark ? DressItColors.darkFg : DressItColors.lightFg,
    surfaceContainerHighest: dark ? DressItColors.darkSubtle : DressItColors.lightSubtle,
    onSurfaceVariant: dark ? DressItColors.darkMuted : DressItColors.lightMuted,
    outline: dark ? DressItColors.darkLine : DressItColors.lightLine,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? DressItColors.darkBg : DressItColors.lightBg,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outline),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}

/// L'armadio sul telefono: lo leggono le schermate con `WardrobeScope.of(context)`.
/// Non cambia mai durante la vita dell'app, quindi nessuno si registra per ricostruirsi.
class WardrobeScope extends InheritedWidget {
  const WardrobeScope({super.key, required this.repository, required super.child});
  final LocalWardrobeRepository repository;

  static LocalWardrobeRepository of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WardrobeScope>()!.repository;

  /// Mette [repository] a disposizione di [child] come fa l'app: per provare una schermata da sola nei test.
  @visibleForTesting
  static Widget scope(LocalWardrobeRepository repository, {required Widget child}) =>
      WardrobeScope(repository: repository, child: child);

  @override
  bool updateShouldNotify(WardrobeScope oldWidget) => repository != oldWidget.repository;
}

/// L'app parte direttamente sull'armadio: niente account né server.
class DressItApp extends StatelessWidget {
  const DressItApp({super.key, required this.wardrobe});
  final LocalWardrobeRepository wardrobe;

  @override
  Widget build(BuildContext context) {
    return WardrobeScope(
      repository: wardrobe,
      child: MaterialApp(
        title: 'DressIt',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const HomeShell(),
      ),
    );
  }
}
