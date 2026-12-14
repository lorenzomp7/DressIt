// Lo Stylist con una capsula: solo i suoi capi (anche con meteo freddo), fuori dalle date tutto l'armadio con
// una frase, capsula vuota, scelta dal chip, niente lista dei desideri. Armadio e servizi in memoria, dati sintetici.
import 'dart:convert';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_capsules.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'memory_wishlist.dart';
import 'stylist_fakes.dart';
import 'stylist_screen_test.dart' show pumpStylist;

Item garment(String id, String category, String name, {int warmth = 4, String? lastWornAt}) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': warmth, 'lastWornAt': lastWornAt});

/// Tre capi «della capsula» usati da poco e tre «fuori» mai usati: senza capsula vincerebbero i secondi.
MemoryWardrobe closet() => MemoryWardrobe([
      garment('a', 'top', 'Maglia A', lastWornAt: '2026-12-10'),
      garment('b', 'bottom', 'Jeans B', lastWornAt: '2026-12-10'),
      garment('c', 'shoes', 'Scarpe C', lastWornAt: '2026-12-10'),
      garment('x', 'top', 'Maglia X'),
      garment('y', 'bottom', 'Jeans Y'),
      garment('z', 'shoes', 'Scarpe Z'),
    ]);

const noWeather = {SettingsRepository.weatherSourceKey: 'nessuna'};

void main() {
  Future<Capsule> office(MemoryCapsules capsules, {String? from, String? to, List<String> ids = const ['a', 'b', 'c']}) =>
      capsules.createCapsule(name: 'Ufficio', startsOn: from, endsOn: to, itemIds: ids);

  testWidgets('con la capsula scelta si propongono solo i suoi capi, anche se gli altri sono meno usati', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await office(capsules);
    final settings = MemorySettings({...noWeather, SettingsRepository.stylistCapsuleKey: capsule.id});
    await pumpStylist(tester, wardrobe, fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules));

    expect(find.text('Capsula: Ufficio'), findsOneWidget);
    expect(find.byKey(const ValueKey('capsula-attiva')), findsOneWidget);
    for (final name in ['Maglia A', 'Jeans B', 'Scarpe C']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    for (final name in ['Maglia X', 'Jeans Y', 'Scarpe Z']) {
      expect(find.text(name), findsNothing, reason: name);
    }
  });

  testWidgets('senza capsula la stessa proposta usa i capi meno usati (il confronto ha senso)', (tester) async {
    final wardrobe = closet();
    await pumpStylist(tester, wardrobe, fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe)));
    expect(find.text('Maglia X'), findsOneWidget);
    expect(find.text('Maglia A'), findsNothing);
    // Nessuna capsula: nemmeno il chip.
    expect(find.byKey(const ValueKey('capsula-scelta')), findsNothing);
  });

  testWidgets('meteo freddo e capsula senza capospalla: il cappotto dell\'armadio non entra, nemmeno ripescato',
      (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
      garment('k', 'outerwear', 'Cappotto', warmth: 5),
    ]);
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await office(capsules);
    final settings = MemorySettings({
      SettingsRepository.weatherSourceKey: 'citta',
      SettingsRepository.weatherCityKey: jsonEncode({'name': 'Firenze', 'lat': 43.77, 'lon': 11.26}),
      SettingsRepository.stylistCapsuleKey: capsule.id,
    });
    await pumpStylist(tester, wardrobe,
        fakeServices(settings: settings, weather: FakeWeather(coldWeather), looks: MemoryLooks(wardrobe), capsules: capsules));

    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Cappotto'), findsNothing);
  });

  testWidgets('meteo freddo senza capsula: il cappotto c\'è (il confronto ha senso)', (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
      garment('k', 'outerwear', 'Cappotto', warmth: 5),
    ]);
    final settings = MemorySettings({
      SettingsRepository.weatherSourceKey: 'citta',
      SettingsRepository.weatherCityKey: jsonEncode({'name': 'Firenze', 'lat': 43.77, 'lon': 11.26}),
    });
    await pumpStylist(
        tester, wardrobe, fakeServices(settings: settings, weather: FakeWeather(coldWeather), looks: MemoryLooks(wardrobe)));
    expect(find.text('Cappotto'), findsOneWidget);
  });

  testWidgets('fuori dalle date della capsula si propone da tutto l\'armadio e lo si dice', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await office(capsules, from: '2020-01-01', to: '2020-01-31');
    final settings = MemorySettings({...noWeather, SettingsRepository.stylistCapsuleKey: capsule.id});
    await pumpStylist(tester, wardrobe, fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules));

    expect(find.byKey(const ValueKey('capsula-fuori-date')), findsOneWidget);
    expect(find.textContaining('La capsula «Ufficio» vale dal 01/01/2020 al 31/01/2020: propongo da tutto l\'armadio'),
        findsOneWidget);
    expect(find.byKey(const ValueKey('capsula-attiva')), findsNothing);
    expect(find.text('Maglia X'), findsOneWidget);
    expect(find.text('Maglia A'), findsNothing);
  });

  testWidgets('capsula vuota: nessuna proposta, «Usa tutto l\'armadio» la toglie dalla scelta', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await capsules.createCapsule(name: 'Vuota');
    final settings = MemorySettings({...noWeather, SettingsRepository.stylistCapsuleKey: capsule.id});
    await pumpStylist(tester, wardrobe, fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules));

    expect(find.textContaining('Nella capsula «Vuota» non ci sono capi adatti'), findsOneWidget);
    expect(find.text('Maglia X'), findsNothing);
    expect(find.text('Maglia A'), findsNothing);
    expect(find.text('Aggiungi un capo'), findsOneWidget);

    await tester.tap(find.text('Usa tutto l\'armadio'));
    await tester.pumpAndSettle();
    expect(find.text('Maglia X'), findsOneWidget);
    expect(settings.store.containsKey(SettingsRepository.stylistCapsuleKey), isFalse);
    expect(find.text('Capsula: tutto l\'armadio'), findsOneWidget);
  });

  testWidgets('una capsula che non esiste più viene ignorata e la scelta si toglie', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    await office(capsules);
    final settings = MemorySettings({...noWeather, SettingsRepository.stylistCapsuleKey: 'capsula-eliminata'});
    await pumpStylist(tester, wardrobe, fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules));

    expect(find.text('Maglia X'), findsOneWidget);
    expect(find.text('Capsula: tutto l\'armadio'), findsOneWidget);
    expect(settings.store.containsKey(SettingsRepository.stylistCapsuleKey), isFalse);
  });

  testWidgets('il chip apre la scelta: capsule e «Tutto l\'armadio»; la scelta si salva', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await office(capsules);
    final settings = MemorySettings(noWeather);
    await pumpStylist(tester, wardrobe, fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules));
    expect(find.text('Capsula: tutto l\'armadio'), findsOneWidget);
    expect(find.text('Maglia X'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('capsula-scelta')));
    await tester.pumpAndSettle();
    expect(find.text('Tutto l\'armadio'), findsOneWidget);
    expect(find.text('3 capi'), findsOneWidget);
    await tester.tap(find.text('Ufficio'));
    await tester.pumpAndSettle();
    expect(settings.store[SettingsRepository.stylistCapsuleKey], capsule.id);
    expect(find.text('Capsula: Ufficio'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Maglia X'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('capsula-scelta')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tutto l\'armadio'));
    await tester.pumpAndSettle();
    expect(settings.store.containsKey(SettingsRepository.stylistCapsuleKey), isFalse);
    expect(find.text('Maglia X'), findsOneWidget);
  });

  testWidgets('con una capsula che vale le mancanze non vanno nella lista dei desideri', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    // La capsula ha solo le scarpe: mancano sopra e sotto, ma nell'armadio ci sono.
    final capsule = await office(capsules, ids: ['c']);
    final wishlist = MemoryWishlist();
    final settings = MemorySettings({...noWeather, SettingsRepository.stylistCapsuleKey: capsule.id});
    await pumpStylist(
        tester, wardrobe, fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules, wishlist: wishlist));

    expect(find.textContaining('ti mancano'), findsOneWidget);
    expect(wishlist.recordCalls, 0);
    expect(wishlist.all, isEmpty);
  });

  testWidgets('anche la pagina di un giorno pianificato usa la capsula', (tester) async {
    final wardrobe = closet();
    final capsules = MemoryCapsules(wardrobe);
    final capsule = await office(capsules);
    final settings = MemorySettings({...noWeather, SettingsRepository.stylistCapsuleKey: capsule.id});
    final services = fakeServices(settings: settings, looks: MemoryLooks(wardrobe), capsules: capsules);
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = dayAfter(DateTime.now(), 1);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: services,
        child: MaterialApp(home: StylistScreen(planDay: day, onAddItems: () {})),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Maglia X'), findsNothing);
    expect(find.textContaining('Pianifica per'), findsOneWidget);
  });
}
