import 'package:flutter/material.dart';

import 'api.dart';
import 'models.dart';
import 'screens/home.dart';
import 'screens/login.dart';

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

/// Chi è entrato: lo leggono le schermate con `Session.of(context)`.
class Session extends ChangeNotifier {
  Session(this.api);
  final Api api;
  User? user;
  bool loading = true;

  Future<void> start() async {
    api.onUnauthorized = () => signOut();
    api.wakeUp();
    final token = await api.tokens.read();
    if (token != null) {
      try {
        final (u, renewed) = await api.me();
        if (renewed != null) await api.tokens.write(renewed);
        user = u;
      } on ApiError catch (e) {
        // Server irraggiungibile: il token resta, si riprova al prossimo avvio.
        if (e.status != 0) await api.tokens.write(null);
      }
    }
    loading = false;
    notifyListeners();
  }

  Future<void> signIn(AuthResult r) async {
    await api.tokens.write(r.token);
    user = r.user;
    notifyListeners();
  }

  Future<void> signOut() async {
    await api.tokens.write(null);
    user = null;
    notifyListeners();
  }

  static Session of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SessionScope>()!.notifier!;

  /// Mette [s] a disposizione di [child] come fa l'app: per provare una schermata da sola nei test.
  @visibleForTesting
  static Widget scope(Session s, {required Widget child}) => _SessionScope(session: s, child: child);
}

class _SessionScope extends InheritedNotifier<Session> {
  const _SessionScope({required Session session, required super.child}) : super(notifier: session);
}

class DressItApp extends StatefulWidget {
  const DressItApp({super.key, required this.api});
  final Api api;

  @override
  State<DressItApp> createState() => _DressItAppState();
}

class _DressItAppState extends State<DressItApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final Session session = Session(widget.api)..start();

  @override
  void initState() {
    super.initState();
    // Uscendo (o con la sessione scaduta) si chiudono le schermate aperte sopra la principale.
    session.addListener(() {
      if (session.user == null) _navigator.currentState?.popUntil((r) => r.isFirst);
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SessionScope(
      session: session,
      child: MaterialApp(
        title: 'DressIt',
        navigatorKey: _navigator,
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const _Gate(),
      ),
    );
  }
}

class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    final s = Session.of(context);
    if (s.loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return s.user == null ? const LoginScreen() : const HomeShell();
  }
}
