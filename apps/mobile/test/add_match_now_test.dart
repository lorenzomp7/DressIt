// «Abbinalo ora» nel passo «Fatto» di Aggiungi: apre lo stylist con il capo appena salvato dentro ogni proposta.
// Armadio in memoria, servizi finti, nessuna rete; foto finte di 1×1 pixel, dati sintetici.
import 'dart:io';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore, goodQuality, onePhoto, png;
import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';

Item _g(String id, String category) =>
    Item.fromJson({...itemJson(id, category: category, name: 'Capo $id', warmth: 2), 'colors': const <String>[]});

List<Item> _closet() => [
      _g('t1', 'top'),
      _g('t2', 'top'),
      _g('b1', 'bottom'),
      _g('b2', 'bottom'),
      _g('s1', 'shoes'),
      _g('s2', 'shoes'),
    ];

const _none = {SettingsRepository.weatherSourceKey: 'nessuna'};

Future<void> _pump(
  WidgetTester tester,
  MemoryWardrobe wardrobe,
  PhotoStore photos, {
  Map<String, String> settings = _none,
  FakeWeather? weather,
  FakeLocation? location,
  MemoryWishlist? wishlist,
  PhotoSource? pick,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(
        settings: MemorySettings(settings),
        weather: weather,
        location: location,
        wishlist: wishlist,
      ),
      child: MaterialApp(
        home: Scaffold(
          body: AddScreen(photos: pick ?? onePhoto, checkQuality: goodQuality, savePhoto: photos.save),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _name(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(TextField).first, name);
  await tester.pump();
}

/// Aggiunge un capo con la foto finta e arriva a «Fatto!».
Future<void> _addOne(WidgetTester tester, String name, {String? category}) async {
  await tester.tap(find.text('Scatta foto'));
  await tester.pumpAndSettle();
  await _name(tester, name);
  if (category != null) {
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(categoryLabel(category)).last);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Salva'));
  await tester.pumpAndSettle();
  expect(find.text('Fatto!'), findsOneWidget);
}

Future<void> _openMatch(WidgetTester tester, [String? name]) async {
  final button = name == null ? find.text('Abbinalo ora') : find.bySemanticsLabel('Abbinalo ora: $name');
  await tester.ensureVisible(button.first);
  await tester.tap(button.first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('con 2 capi salvati: 2 pulsanti con etichette distinte; nessuno sul capo eliminato', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, MemoryWardrobe(_closet()), PhotoStore(), pick: ({required bool camera}) async => [png, png]);
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    await _name(tester, 'Maglia A');
    await tester.tap(find.text('Salva e continua'));
    await tester.pumpAndSettle();
    await _name(tester, 'Maglia B');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('Abbinalo ora'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Abbinalo ora: Maglia A'), findsOneWidget);
    expect(find.bySemanticsLabel('Abbinalo ora: Maglia B'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('nessun pulsante sul capo «Eliminato dall\'armadio»', (tester) async {
    await _pump(tester, MemoryWardrobe(_closet()), PhotoStore());
    await _addOne(tester, 'Maglia A');
    expect(find.text('Abbinalo ora'), findsOneWidget);
    await tester.tap(find.text('Maglia A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminato dall\'armadio'), findsOneWidget);
    expect(find.text('Abbinalo ora'), findsNothing);
  });

  testWidgets('il tocco apre la pagina «Abbinalo ora»: il capo è in ogni proposta, anche dopo 3 «Mescola»',
      (tester) async {
    await _pump(tester, MemoryWardrobe(_closet()), PhotoStore());
    await _addOne(tester, 'Maglia A');
    await _openMatch(tester);
    expect(find.text('Abbinalo ora'), findsOneWidget, reason: 'titolo della pagina');
    expect(find.text('Con «Maglia A»'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      final button = find.text('Mescola');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Maglia A'), findsOneWidget, reason: 'dopo il tocco ${i + 1}');
    }
  });

  testWidgets('capo accessorio: la proposta ha sopra + sotto + scarpe + l\'accessorio', (tester) async {
    await _pump(tester, MemoryWardrobe(_closet()), PhotoStore());
    await _addOne(tester, 'Cintura nera', category: 'accessory');
    await _openMatch(tester);
    expect(find.text('Cintura nera'), findsOneWidget);
    expect(find.text('Accessori'), findsOneWidget);
    expect(find.text('Sopra'), findsOneWidget);
    expect(find.text('Sotto'), findsOneWidget);
    expect(find.text('Scarpe'), findsOneWidget);
  });

  testWidgets('rete: senza meteo nessuna chiamata e nessun client HTTP', (tester) async {
    final weather = FakeWeather(hotWeather);
    final location = FakeLocation(const LocationResult.ok(45.0, 9.0));
    var clients = 0;
    await HttpOverrides.runZoned(() async {
      await _pump(tester, MemoryWardrobe(_closet()), PhotoStore(), weather: weather, location: location);
      await _addOne(tester, 'Maglia A');
      await _openMatch(tester);
      expect(find.text('Con «Maglia A»'), findsOneWidget);
    }, createHttpClient: (context) {
      clients++;
      throw StateError('nessuna rete');
    });
    expect(clients, 0);
    expect(weather.calls, isEmpty);
    expect(weather.dayCalls, isEmpty);
    expect(location.asked, isEmpty);
  });

  testWidgets('rete: con la città salvata esattamente 1 richiesta di meteo e nient\'altro', (tester) async {
    final weather = FakeWeather(hotWeather);
    final location = FakeLocation(const LocationResult.ok(45.0, 9.0));
    var clients = 0;
    await HttpOverrides.runZoned(() async {
      await _pump(
        tester,
        MemoryWardrobe(_closet()),
        PhotoStore(),
        settings: {
          SettingsRepository.weatherSourceKey: 'citta',
          SettingsRepository.weatherCityKey: '{"name":"Torino","lat":45.07,"lon":7.69}',
        },
        weather: weather,
        location: location,
      );
      await _addOne(tester, 'Maglia A');
      await _openMatch(tester);
    }, createHttpClient: (context) {
      clients++;
      throw StateError('nessuna rete');
    });
    expect(clients, 0);
    expect(weather.calls, hasLength(1));
    expect(weather.dayCalls, isEmpty);
    expect(weather.daysCalls, isEmpty);
    expect(location.asked, isEmpty);
  });

  testWidgets('armadio senza sotto né scarpe: spiegazione e nessuna riga nella lista dei desideri', (tester) async {
    final wishlist = MemoryWishlist();
    await _pump(tester, MemoryWardrobe(), PhotoStore(), wishlist: wishlist);
    await _addOne(tester, 'Maglia A');
    await _openMatch(tester);
    expect(find.text('Con «Maglia A» oggi non trovo un outfit completo tra i capi adatti al meteo.'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(wishlist.recordCalls, 0);
    expect(await wishlist.list(), isEmpty);
  });
}
