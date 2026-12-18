import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'ai/ai_channel.dart';
import 'ai/garment_labeler.dart';
import 'ai/stylist_writer.dart';
import 'feedback.dart';
import 'reduced_motion.dart';
import 'screens/database_too_new.dart';
import 'screens/home.dart';
import 'storage/local_capsules_repository.dart';
import 'storage/local_looks_repository.dart';
import 'storage/local_trips_repository.dart';
import 'storage/local_plans_repository.dart';
import 'storage/local_proposals_repository.dart';
import 'storage/local_style_votes_repository.dart';
import 'storage/local_wardrobe_repository.dart';
import 'storage/local_wishlist_repository.dart';
import 'storage/settings_repository.dart';
import 'today_weather.dart';
import 'weather/location.dart';
import 'weather/open_meteo.dart';

/// Colori della versione web (apps/web/src/app/globals.css), chiaro e scuro. Due ritocchi per il contrasto
/// minimo 4,5:1 (test/theme_contrast_test.dart): `lightMuted` un po' più scuro e, nel tema scuro, testo
/// scuro (non bianco) sul rosso degli errori.
class DressItColors {
  static const lightBg = Color(0xFFF7F5F2);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSubtle = Color(0xFFEFEBE6);
  static const lightLine = Color(0xFFE4DED6);
  static const lightFg = Color(0xFF1F1B2E);
  static const lightMuted = Color(0xFF66616F);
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
    onError: dark ? DressItColors.darkSurface : Colors.white,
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
    // Con «riduci animazioni» di Android i cambi pagina sono istantanei.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: ReducedMotionPageTransitionsBuilder(PredictiveBackPageTransitionsBuilder()),
      TargetPlatform.iOS: ReducedMotionPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
      TargetPlatform.macOS: ReducedMotionPageTransitionsBuilder(CupertinoPageTransitionsBuilder()),
      TargetPlatform.windows: ReducedMotionPageTransitionsBuilder(ZoomPageTransitionsBuilder()),
      TargetPlatform.linux: ReducedMotionPageTransitionsBuilder(ZoomPageTransitionsBuilder()),
    }),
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
  final WardrobeRepository repository;

  static WardrobeRepository of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WardrobeScope>()!.repository;

  /// Mette [repository] a disposizione di [child] come fa l'app: per provare una schermata da sola nei test.
  @visibleForTesting
  static Widget scope(WardrobeRepository repository, {required Widget child}) =>
      WardrobeScope(repository: repository, child: child);

  @override
  bool updateShouldNotify(WardrobeScope oldWidget) => repository != oldWidget.repository;
}

/// I servizi dello stylist e dei look: scelte salvate, meteo, posizione e look salvati. L'app usa quelli
/// veri ([AppServices.onThisPhone]); i test ne passano di finti.
class AppServices {
  const AppServices({
    required this.settings,
    required this.weather,
    required this.location,
    required this.looks,
    required this.votes,
    required this.plans,
    required this.proposals,
    required this.wishlist,
    required this.capsules,
    required this.trips,
    required this.todayWeather,
    required this.feedback,
    this.labeler,
    this.stylistWriter = const RuleStylist(),
  });

  final SettingsRepository settings;

  /// Chi propone categoria e tipo dalla foto in «Aggiungi» (ML Kit sul telefono); null = nessuna proposta.
  final GarmentLabeler? labeler;

  /// Chi scrive la frase di presentazione dello stylist: le regole, o Gemini Nano se il telefono lo ha pronto.
  final StylistWriter stylistWriter;

  /// «Animazioni e vibrazione»: in memoria, letto dal database all'avvio.
  final FeedbackPrefs feedback;
  final WeatherClient weather;
  final LocationSource location;
  final LocalLooksRepository looks;

  /// I voti di stile (pollice su e giù) delle proposte e dei look.
  final LocalStyleVotesRepository votes;

  /// I look pianificati per i giorni della settimana.
  final LocalPlansRepository plans;

  /// Le ultime 20 proposte dello stylist.
  final LocalProposalsRepository proposals;

  /// La lista dei desideri: le categorie di capo che lo stylist ha detto mancare.
  final LocalWishlistRepository wishlist;

  /// Le capsule: gruppi di capi a cui lo stylist può limitarsi.
  final LocalCapsulesRepository capsules;

  /// I viaggi con la valigia.
  final LocalTripsRepository trips;

  /// Il meteo di oggi letto dallo Stylist in questa sessione, solo in memoria: lo usa la home.
  final TodayWeather todayWeather;

  /// Da chiamare all'avvio: legge «Animazioni e vibrazione» dal database (finché non arriva vale acceso).
  Future<void> start() => feedback.load(settings);

  /// Impostazioni e look nel database del telefono, meteo di Open-Meteo, posizione approssimativa di Android.
  factory AppServices.onThisPhone(LocalWardrobeRepository wardrobe) {
    final ai = MlKitChannel();
    return AppServices(
        labeler: GarmentLabeler(ai),
        stylistWriter: GeminiNanoStylist(ai),
        settings: SettingsRepository(wardrobe.database),
        weather: WeatherClient(),
        location: AndroidLocationSource(),
        looks: LocalLooksRepository(wardrobe.database),
        votes: LocalStyleVotesRepository(wardrobe.database),
        plans: LocalPlansRepository(wardrobe.database),
        proposals: LocalProposalsRepository(wardrobe.database),
        wishlist: LocalWishlistRepository(wardrobe.database),
        capsules: LocalCapsulesRepository(wardrobe.database),
        trips: LocalTripsRepository(wardrobe.database),
        todayWeather: TodayWeather(),
        feedback: FeedbackPrefs(),
      );
  }
}

/// I servizi dell'app, per le schermate: `ServicesScope.of(context)`.
class ServicesScope extends InheritedWidget {
  const ServicesScope({super.key, required this.services, required super.child});
  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServicesScope>()!.services;

  /// Come [of], ma null se la schermata è provata da sola, senza servizi.
  static AppServices? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServicesScope>()?.services;

  @override
  bool updateShouldNotify(ServicesScope oldWidget) => services != oldWidget.services;
}

/// L'app parte direttamente sull'armadio: niente account né server.
class DressItApp extends StatelessWidget {
  const DressItApp({super.key, required this.wardrobe, required this.services, this.databaseReady});
  final WardrobeRepository wardrobe;
  final AppServices services;

  /// L'apertura del database, se la controlla l'app (`main.dart`): se riesce, o fallisce per un altro
  /// motivo, si vede l'armadio come sempre; se il database è più nuovo dell'app, al suo posto una pagina di avviso.
  final Future<Object?>? databaseReady;

  @override
  Widget build(BuildContext context) {
    return WardrobeScope(
      repository: wardrobe,
      child: ServicesScope(
        services: services,
        child: FeedbackScope(
          notifier: services.feedback,
          child: MaterialApp(
            title: 'DressIt',
            debugShowCheckedModeBanner: false,
            theme: _theme(Brightness.light),
            darkTheme: _theme(Brightness.dark),
            home: databaseReady == null
                ? const HomeShell()
                : DatabaseGate(ready: databaseReady!, child: const HomeShell()),
          ),
        ),
      ),
    );
  }
}
