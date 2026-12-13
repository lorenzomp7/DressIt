// Mancanze dello Stylist nella lista dei desideri dentro HomeShell: cambi di scheda, meteo in ritardo, meteo in
// errore, meteo a mano, armadio che cambia. Dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/screens/home.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';
import 'stylist_records_proposal_test.dart' show garment, noWeather;

const _city = {
  SettingsRepository.weatherSourceKey: 'citta',
  SettingsRepository.weatherCityKey: '{"name":"Torino","lat":45.07,"lon":7.69}',
};

/// Un meteo che risponde solo quando il test lo decide (meteo in ritardo).
class _SlowWeather extends FakeWeather {
  _SlowWeather(super.summary);
  final gate = Completer<void>();

  @override
  Future<WeatherSummary?> forecast(double lat, double lon) async {
    await gate.future;
    return super.forecast(lat, lon);
  }
}

Future<void> _open(WidgetTester tester, MemoryWardrobe wardrobe, MemoryWishlist wishlist,
    Map<String, String> settings, FakeWeather weather) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(
          settings: MemorySettings(settings), looks: MemoryLooks(wardrobe), wishlist: wishlist, weather: weather),
      child: const MaterialApp(home: HomeShell()),
    ),
  ));
  await tester.pumpAndSettle();
}

Map<String, int> _counts(MemoryWishlist w) => {for (final e in w.all) e.category: e.timesSuggested};

void main() {
  testWidgets('Stylist, Armadio e di nuovo Stylist con lo stesso meteo: il conteggio resta 1', (tester) async {
    final wishlist = MemoryWishlist();
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    await _open(tester, wardrobe, wishlist, _city, FakeWeather(hotWeather));

    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Armadio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();

    expect(wishlist.recordCalls, 1);
    expect(_counts(wishlist), {'top': 1, 'bottom': 1});
  });

  testWidgets('meteo in ritardo: finché non arriva non si registra, poi una volta sola', (tester) async {
    final wishlist = MemoryWishlist();
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    final weather = _SlowWeather(hotWeather);
    await _open(tester, wardrobe, wishlist, _city, weather);

    await tester.tap(find.text('Stylist'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(wishlist.recordCalls, 0);

    weather.gate.complete();
    await tester.pumpAndSettle();

    expect(wishlist.recordCalls, 1);
    expect(_counts(wishlist), {'top': 1, 'bottom': 1});
  });

  testWidgets('meteo in errore (nessuna risposta): la mancanza si registra una volta, senza meteo', (tester) async {
    final wishlist = MemoryWishlist();
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    await _open(tester, wardrobe, wishlist, _city, FakeWeather(null));

    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Meteo non disponibile'), findsOneWidget);
    expect(wishlist.recordCalls, 1);
    expect(_counts(wishlist), {'top': 1, 'bottom': 1});
  });

  testWidgets('meteo a mano nella scheda: una voce per la proposta senza meteo e una per quella a mano', (tester) async {
    final wishlist = MemoryWishlist();
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    await _open(tester, wardrobe, wishlist, noWeather, FakeWeather(null));

    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Imposta il meteo a mano'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('meteo-min')), '24');
    await tester.enterText(find.byKey(const ValueKey('meteo-max')), '30');
    await tester.tap(find.text('Usa per questa proposta'));
    await tester.pumpAndSettle();

    expect(_counts(wishlist), {'top': 2, 'bottom': 2});
  });

  testWidgets('aggiungendo un capo dalla scheda Aggiungi e tornando allo Stylist conta solo la mancanza rimasta',
      (tester) async {
    final wishlist = MemoryWishlist();
    final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
    await _open(tester, wardrobe, wishlist, noWeather, FakeWeather(null));

    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();
    expect(_counts(wishlist), {'top': 1, 'bottom': 1});

    await tester.tap(find.text('Armadio'));
    await tester.pumpAndSettle();
    await wardrobe.saveItem(garment('a', 'top', 'Maglia A'));
    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();

    expect(_counts(wishlist), {'top': 1, 'bottom': 2});
  });

  testWidgets('senza capi (armadio vuoto) aprire lo Stylist non registra niente', (tester) async {
    final wishlist = MemoryWishlist();
    await _open(tester, MemoryWardrobe([]), wishlist, noWeather, FakeWeather(null));

    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();

    expect(wishlist.recordCalls, 0);
  });
}
