// La lista dei desideri non cresce se lo Stylist non è mai aperto, e una sola apertura conta una volta sola
// (la scheda sta in un IndexedStack ed è costruita all'avvio anche se nascosta). Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/screens/home.dart';
import 'package:dressit/storage/settings_repository.dart';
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

Future<void> _openApp(WidgetTester tester, MemoryWishlist wishlist, Map<String, String> settings, FakeWeather weather) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final wardrobe = MemoryWardrobe([garment('c', 'shoes', 'Scarpe C')]);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(
        settings: MemorySettings(settings),
        looks: MemoryLooks(wardrobe),
        wishlist: wishlist,
        weather: weather,
      ),
      child: const MaterialApp(home: HomeShell()),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('senza aprire la scheda Stylist non si registra niente (meteo della città)', (tester) async {
    final wishlist = MemoryWishlist();
    await _openApp(tester, wishlist, _city, FakeWeather(hotWeather));

    expect(wishlist.recordCalls, 0);
    expect(wishlist.all, isEmpty);
  });

  testWidgets('senza aprire la scheda Stylist non si registra niente (senza meteo)', (tester) async {
    final wishlist = MemoryWishlist();
    await _openApp(tester, wishlist, noWeather, FakeWeather(null));

    expect(wishlist.recordCalls, 0);
  });

  testWidgets('aprendo la scheda con il meteo della città il conteggio è 1, non 2', (tester) async {
    final wishlist = MemoryWishlist();
    final weather = FakeWeather(hotWeather);
    await _openApp(tester, wishlist, _city, weather);

    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();

    expect(weather.calls, isNotEmpty);
    expect(wishlist.recordCalls, 1);
    expect({for (final e in wishlist.all) e.category: e.timesSuggested}, {'top': 1, 'bottom': 1});
  });

  testWidgets('aprendo la scheda senza meteo il conteggio è 1', (tester) async {
    final wishlist = MemoryWishlist();
    await _openApp(tester, wishlist, noWeather, FakeWeather(null));

    await tester.tap(find.text('Stylist'));
    await tester.pumpAndSettle();

    expect(wishlist.recordCalls, 1);
  });
}
