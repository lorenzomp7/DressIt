// AndroidLocationSource con una piattaforma finta del plugin: nessun telefono, nessun permesso vero.
import 'dart:async';

import 'package:dressit/weather/location.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class FakeGeolocator extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  FakeGeolocator({
    this.permission = LocationPermission.whileInUse,
    this.afterRequest = LocationPermission.whileInUse,
    this.serviceEnabled = true,
  });

  LocationPermission permission;
  LocationPermission afterRequest;
  bool serviceEnabled;
  Object? error;
  final List<String> calls = [];
  LocationSettings? settings;

  @override
  Future<LocationPermission> checkPermission() async {
    calls.add('check');
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    calls.add('request');
    return permission = afterRequest;
  }

  @override
  Future<bool> isLocationServiceEnabled() async {
    calls.add('service');
    return serviceEnabled;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    calls.add('position');
    settings = locationSettings;
    final e = error;
    if (e != null) throw e;
    return Position(
      latitude: 45.4642,
      longitude: 9.19,
      timestamp: DateTime.utc(2026, 12, 10),
      accuracy: 2000,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

void main() {
  test('permesso già dato: la posizione, a precisione bassa e con il LocationManager', () async {
    final platform = FakeGeolocator();
    final result = await AndroidLocationSource(platform: platform).locate(askPermission: false);
    expect(result.status, LocationStatus.ok);
    expect(result.lat, 45.4642);
    expect(result.lon, 9.19);
    expect(platform.calls, ['check', 'service', 'position']);
    final settings = platform.settings as AndroidSettings;
    expect(settings.accuracy, LocationAccuracy.low);
    expect(settings.forceLocationManager, isTrue);
    expect(settings.timeLimit, isNotNull);
  });

  test('senza permesso e senza chiederlo: negato, e il permesso non si chiede mai', () async {
    final platform = FakeGeolocator(permission: LocationPermission.denied);
    final result = await AndroidLocationSource(platform: platform).locate(askPermission: false);
    expect(result.status, LocationStatus.negato);
    expect(result.lat, isNull);
    expect(platform.calls, ['check']);
  });

  test('chiedendolo: il permesso si chiede una volta, poi la posizione', () async {
    final platform = FakeGeolocator(permission: LocationPermission.denied);
    final result = await AndroidLocationSource(platform: platform).locate(askPermission: true);
    expect(result.status, LocationStatus.ok);
    expect(platform.calls, ['check', 'request', 'service', 'position']);
  });

  test('l\'utente rifiuta: negato; rifiuta per sempre: negatoSempre', () async {
    final refused = FakeGeolocator(permission: LocationPermission.denied, afterRequest: LocationPermission.denied);
    expect((await AndroidLocationSource(platform: refused).locate(askPermission: true)).status, LocationStatus.negato);
    expect(refused.calls, ['check', 'request']);

    final never =
        FakeGeolocator(permission: LocationPermission.denied, afterRequest: LocationPermission.deniedForever);
    expect((await AndroidLocationSource(platform: never).locate(askPermission: true)).status, LocationStatus.negatoSempre);

    // Già rifiutato per sempre: non si richiede, nemmeno al tocco.
    final already = FakeGeolocator(permission: LocationPermission.deniedForever);
    expect((await AndroidLocationSource(platform: already).locate(askPermission: true)).status, LocationStatus.negatoSempre);
    expect(already.calls, ['check']);
  });

  test('posizione del telefono spenta: servizioSpento, senza cercare la posizione', () async {
    final platform = FakeGeolocator(serviceEnabled: false);
    final result = await AndroidLocationSource(platform: platform).locate(askPermission: true);
    expect(result.status, LocationStatus.servizioSpento);
    expect(platform.calls, ['check', 'service']);
  });

  test('errori del sistema: tempo scaduto e altro sono «errore»; i due errori noti hanno il loro stato', () async {
    for (final e in [TimeoutException('scaduto'), StateError('boh'), Exception('x')]) {
      final platform = FakeGeolocator()..error = e;
      expect((await AndroidLocationSource(platform: platform).locate(askPermission: true)).status, LocationStatus.errore);
    }
    final denied = FakeGeolocator()..error = const PermissionDeniedException('no');
    expect((await AndroidLocationSource(platform: denied).locate(askPermission: true)).status, LocationStatus.negato);
    final off = FakeGeolocator()..error = const LocationServiceDisabledException();
    expect((await AndroidLocationSource(platform: off).locate(askPermission: true)).status, LocationStatus.servizioSpento);
  });

  test('permesso non determinabile: errore', () async {
    final platform = FakeGeolocator(permission: LocationPermission.unableToDetermine);
    expect((await AndroidLocationSource(platform: platform).locate(askPermission: true)).status, LocationStatus.errore);
  });
}
