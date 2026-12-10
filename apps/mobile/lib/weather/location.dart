import 'package:geolocator/geolocator.dart';

/// Com'è andata la richiesta della posizione.
enum LocationStatus {
  ok,

  /// L'utente ha rifiutato (o il permesso non c'è e non lo si è chiesto): si può richiedere al prossimo tocco.
  negato,

  /// Rifiutato con «Non chiedere più»: solo dalle impostazioni di Android.
  negatoSempre,

  /// La posizione del telefono è spenta.
  servizioSpento,

  /// Posizione non ottenuta (tempo scaduto, nessun segnale, errore del sistema).
  errore,
}

class LocationResult {
  const LocationResult.ok(double this.lat, double this.lon) : status = LocationStatus.ok;
  const LocationResult._(this.status)
      : lat = null,
        lon = null;

  static const negato = LocationResult._(LocationStatus.negato);
  static const negatoSempre = LocationResult._(LocationStatus.negatoSempre);
  static const servizioSpento = LocationResult._(LocationStatus.servizioSpento);
  static const errore = LocationResult._(LocationStatus.errore);

  final LocationStatus status;

  /// Presenti solo con [LocationStatus.ok]. Non si salvano mai: servono per una richiesta di meteo e basta.
  final double? lat;
  final double? lon;
}

/// La posizione approssimativa del telefono, per il meteo. Nei test si sostituisce.
abstract class LocationSource {
  /// La posizione di adesso. Con [askPermission] falso non compare mai la richiesta del permesso:
  /// senza permesso già dato il risultato è [LocationStatus.negato]. L'app chiede il permesso solo
  /// al tocco di «Usa la mia posizione», mai all'avvio.
  Future<LocationResult> locate({required bool askPermission});
}

/// Posizione di Android a precisione bassa (solo `ACCESS_COARSE_LOCATION`, circa 1-3 km) con il
/// LocationManager del sistema: niente Google Play Services, niente GPS fine.
class AndroidLocationSource implements LocationSource {
  /// [platform] di norma è quello del plugin; i test ne passano uno finto.
  AndroidLocationSource({GeolocatorPlatform? platform, this.timeLimit = const Duration(seconds: 10)})
      : _platform = platform;

  final GeolocatorPlatform? _platform;
  final Duration timeLimit;

  GeolocatorPlatform get _geolocator => _platform ?? GeolocatorPlatform.instance;

  @override
  Future<LocationResult> locate({required bool askPermission}) async {
    try {
      var permission = await _geolocator.checkPermission();
      if (permission == LocationPermission.denied && askPermission) {
        permission = await _geolocator.requestPermission();
      }
      switch (permission) {
        case LocationPermission.denied:
          return LocationResult.negato;
        case LocationPermission.deniedForever:
          return LocationResult.negatoSempre;
        case LocationPermission.unableToDetermine:
          return LocationResult.errore;
        case LocationPermission.whileInUse:
        case LocationPermission.always:
          break;
      }
      if (!await _geolocator.isLocationServiceEnabled()) return LocationResult.servizioSpento;
      final position = await _geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.low,
          forceLocationManager: true,
          timeLimit: timeLimit,
        ),
      );
      return LocationResult.ok(position.latitude, position.longitude);
    } on PermissionDeniedException {
      return LocationResult.negato;
    } on LocationServiceDisabledException {
      return LocationResult.servizioSpento;
    } catch (_) {
      return LocationResult.errore;
    }
  }
}
