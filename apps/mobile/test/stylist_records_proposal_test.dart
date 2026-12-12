// Lo Stylist registra la proposta mostrata tra le ultime 20, una volta per ogni proposta diversa. Armadio e
// servizi in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/recent_proposals.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_proposals.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 3});

MemoryWardrobe closet() => MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
    ]);

const noWeather = {SettingsRepository.weatherSourceKey: 'nessuna'};

Future<void> pump(WidgetTester tester, MemoryWardrobe wardrobe, AppServices services, {String? planDay}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: services,
      child: MaterialApp(home: Scaffold(body: StylistScreen(onAddItems: () {}, planDay: planDay))),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la proposta mostrata si registra una volta, senza meteo', (tester) async {
    final wardrobe = closet();
    final proposals = MemoryProposals(wardrobe);
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), proposals: proposals));

    expect(find.text('Salva come look'), findsOneWidget);
    expect(proposals.all.length, 1);
    final recorded = proposals.all.single;
    expect(recorded.weatherKind, ProposalWeatherKind.nessuno);
    expect(recorded.weather, isNull);
    expect({for (final i in recorded.items) i.itemId}, {'a', 'b', 'c'});
  });

  testWidgets('rileggere l\'armadio con la stessa proposta non la registra di nuovo', (tester) async {
    final wardrobe = closet();
    final proposals = MemoryProposals(wardrobe);
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), proposals: proposals));
    final state = tester.state<StylistScreenState>(find.byType(StylistScreen));

    await state.reload();
    await tester.pumpAndSettle();
    await state.reload();
    await tester.pumpAndSettle();

    expect(proposals.recordCalls, 1);
    expect(proposals.all.length, 1);
  });

  testWidgets('con il meteo reale registra anche i quattro numeri, non il luogo', (tester) async {
    final wardrobe = closet();
    final proposals = MemoryProposals(wardrobe);
    await pump(
      tester,
      wardrobe,
      fakeServices(
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
        location: FakeLocation(const LocationResult.ok(45, 9)),
        weather: FakeWeather(hotWeather),
        looks: MemoryLooks(wardrobe),
        proposals: proposals,
      ),
    );

    final recorded = proposals.all.first;
    expect(recorded.weatherKind, ProposalWeatherKind.reale);
    expect(recorded.weather, WearWeather.fromSummary(hotWeather));
  });

  testWidgets('con il meteo a mano registra il tipo «manuale» e i numeri', (tester) async {
    final wardrobe = closet();
    final proposals = MemoryProposals(wardrobe);
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), proposals: proposals));
    expect(proposals.all.single.weatherKind, ProposalWeatherKind.nessuno);

    await tester.tap(find.text('Imposta il meteo a mano'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('meteo-min')), '24');
    await tester.enterText(find.byKey(const ValueKey('meteo-max')), '30');
    await tester.tap(find.text('Usa per questa proposta'));
    await tester.pumpAndSettle();

    expect(proposals.all.first.weatherKind, ProposalWeatherKind.manuale);
    expect(proposals.all.first.weather, isNotNull);
    expect(proposals.all.first.weather!.minC, 24);
    expect(proposals.all.first.weather!.maxC, 30);
  });

  testWidgets('la pagina di un giorno pianificato non registra niente', (tester) async {
    final wardrobe = closet();
    final proposals = MemoryProposals(wardrobe);
    await pump(
      tester,
      wardrobe,
      fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), proposals: proposals),
      planDay: '2026-12-14',
    );

    expect(find.text('Pianifica per lun 14/12'), findsOneWidget);
    expect(proposals.recordCalls, 0);
    expect(proposals.all, isEmpty);
  });

  testWidgets('se la scrittura fallisce la schermata resta la stessa, senza errori', (tester) async {
    final wardrobe = closet();
    final proposals = MemoryProposals(wardrobe)..failWriting = true;
    await pump(tester, wardrobe,
        fakeServices(settings: MemorySettings(noWeather), looks: MemoryLooks(wardrobe), proposals: proposals));

    expect(tester.takeException(), isNull);
    expect(find.text('Salva come look'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(proposals.recordCalls, 1);
    expect(proposals.all, isEmpty);
  });
}
