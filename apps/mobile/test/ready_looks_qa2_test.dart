// «Pronti per oggi», seconda verifica QA: freddo e neve, soli accessori, intervallo che non contiene oggi,
// cache che non resta vecchia, nessuna eccezione di setState. Dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/ready_looks.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/today_weather.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name, {int warmth = 3, bool paused = false}) => Item.fromJson({
      ...itemJson(id, category: category, name: name, warmth: warmth),
      'pausedForStylist': paused,
    });

Look lookOf(String id, List<Item> items) => Look(
      id: id,
      title: 'Look $id',
      source: lookSourceManual,
      favourite: false,
      createdAt: '2026-12-01T10:00:00Z',
      updatedAt: '2026-12-01T10:00:00Z',
      items: [for (final i in items) LookItem(itemId: i.id, name: i.name)],
    );

List<String> ids(List<ReadyLook> ready) => [for (final r in ready) r.look.id];

WeatherSummary flat(int feels, {int rain = 0, int code = 0}) =>
    WeatherSummary(feelsLikeC: feels, minC: feels, maxC: feels, precipitationProbability: rain, weatherCode: code);

const mild = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 0);
const rainy = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 80);

/// Oggi 30 °C percepiti ma con una minima della giornata di 5 °C: il capospalla è obbligatorio (come lo
/// stylist), mentre l'intervallo «piatto» a 30 °C lo escluderebbe.
const swingDay = WeatherSummary(
  feelsLikeC: 30,
  minC: 5,
  maxC: 32,
  precipitationProbability: 0,
  event: WeatherEvent(
      source: 'selettore', label: 'oggi', minApparentC: 28, maxApparentC: 32, precipitationProbability: 0, weatherCode: 0),
  swing: WeatherSwing(minApparentC: 5, maxApparentC: 32, precipitationProbability: 0, weatherCode: 0),
);

class _GatedLooks extends MemoryLooks {
  _GatedLooks(super.wardrobe);
  bool gated = false;
  final List<Completer<void>> pending = [];

  @override
  Future<List<Look>> listLooks() async {
    final snapshot = await super.listLooks();
    if (!gated) return snapshot;
    final gate = Completer<void>();
    pending.add(gate);
    await gate.future;
    return snapshot;
  }
}

void main() {
  final top = garment('t', 'top', 'Maglia');
  final bottom = garment('b', 'bottom', 'Jeans');
  final coat = garment('c', 'outerwear', 'Giacca');

  group('freddo e neve', () {
    test('3, 4 e 5 °C senza pioggia: serve il capospalla, ed è obbligatorio anche per lo stylist', () {
      for (final t in [3, 4, 5]) {
        final w = flat(t);
        expect(layeringRules(w).outerwear, 'obbligatorio', reason: '$t °C');
        final ready = readyLooks(
          looks: [lookOf('senza', [top, bottom]), lookOf('con', [top, bottom, coat])],
          items: [top, bottom, coat],
          weather: w,
        );
        expect(ids(ready), ['con'], reason: '$t °C');
        expect(t, inInclusiveRange(ready.single.range!.minC, ready.single.range!.maxC), reason: '$t °C');
      }
    });

    test('9 °C ancora obbligatorio, 10 °C facoltativo: il look senza capospalla torna', () {
      final look = lookOf('senza', [top, bottom]);
      expect(readyLooks(looks: [look], items: [top, bottom], weather: flat(9)), isEmpty);
      expect(ids(readyLooks(looks: [look], items: [top, bottom], weather: flat(10))), ['senza']);
    });

    test('neve (codice 71, 73, 75, 77, 85, 86) a 16 °C con probabilità 0: solo il look con capospalla', () {
      for (final code in [71, 73, 75, 77, 85, 86]) {
        final ready = readyLooks(
          looks: [lookOf('senza', [top, bottom]), lookOf('con', [top, bottom, coat])],
          items: [top, bottom, coat],
          weather: flat(16, code: code),
        );
        expect(ids(ready), ['con'], reason: 'codice $code');
        expect(16, inInclusiveRange(ready.single.range!.minC, ready.single.range!.maxC), reason: 'codice $code');
      }
    });

    test('28 °C, codice 61, probabilità 0: look con giubbino leggero sì (range con 28), con cappotto no, senza no', () {
      final light = garment('l', 'outerwear', 'Giubbino', warmth: 1);
      final heavy = garment('h', 'outerwear', 'Cappotto', warmth: 5);
      final lightTop = garment('t1', 'top', 'Maglia leggera', warmth: 1);
      final lightBottom = garment('b1', 'bottom', 'Short', warmth: 1);
      final ready = readyLooks(
        looks: [
          lookOf('leggero', [lightTop, lightBottom, light]),
          lookOf('cappotto', [lightTop, lightBottom, heavy]),
          lookOf('senza', [lightTop, lightBottom]),
        ],
        items: [lightTop, lightBottom, light, heavy],
        weather: flat(28, code: 61),
      );
      expect(ids(ready), ['leggero']);
      expect(28, inInclusiveRange(ready.single.range!.minC, ready.single.range!.maxC));
    });
  });

  group('look particolari', () {
    test('soli accessori: da 10 a 45 °C senza pioggia, mai con pioggia o sotto i 10 °C', () {
      final scarf = garment('a', 'accessory', 'Sciarpa');
      final bag = garment('g', 'bag', 'Borsa');
      final look = lookOf('acc', [scarf, bag]);
      expect(ids(readyLooks(looks: [look], items: [scarf, bag], weather: flat(20))), ['acc']);
      expect(readyLooks(looks: [look], items: [scarf, bag], weather: flat(5)), isEmpty);
      expect(readyLooks(looks: [look], items: [scarf, bag], weather: flat(20, rain: 90)), isEmpty);
      expect(readyLooks(looks: [look], items: [scarf, bag], weather: flat(20, code: 71)), isEmpty);
      final range = lookTemperatureRange([scarf, bag]);
      expect((range!.minC, range.maxC), (10, 45));
    });

    test('look vuoto: lookFitsWeather non lo accetta con il capospalla obbligatorio, readyLooks lo salta', () {
      expect(lookFitsWeather(const [], layeringRules(flat(4))), isFalse);
      expect(readyLooks(looks: [lookOf('v', const [])], items: [top, bottom], weather: mild), isEmpty);
      expect(lookTemperatureRange(const [], precipitationProbability: 0), isNotNull); // 10..45: vale solo per la logica pura
    });

    test('intervallo che non contiene oggi: il look resta proposto, la riga dei gradi no (range null)', () {
      final light = garment('l', 'outerwear', 'Giubbino', warmth: 1);
      final lightTop = garment('t1', 'top', 'Maglia leggera', warmth: 1);
      final lightBottom = garment('b1', 'bottom', 'Short', warmth: 1);
      final items = [lightTop, lightBottom, light];
      final ready = readyLooks(looks: [lookOf('x', items)], items: items, weather: swingDay);
      expect(ids(ready), ['x']);
      expect(ready.single.range, isNull);
      // L'intervallo piatto esiste ma non comprende i 28 °C di oggi.
      final flatRange = lookTemperatureRange(items)!;
      expect(layeringRules(swingDay).temperatureC, 30);
      expect(30, greaterThan(flatRange.maxC));
    });

    test('intervallo con la sola pioggia o senza capospalla possibile: nessuna eccezione', () {
      final accessoryOnly = [garment('a', 'accessory', 'Sciarpa')];
      expect(lookTemperatureRange(accessoryOnly, precipitationProbability: 100), isNull);
      expect(lookTemperatureRange(accessoryOnly, weatherCode: 99), isNull);
    });
  });

  group('schermata Armadio', () {
    final clock = DateTime(2026, 12, 11, 9);

    Future<void> pump(WidgetTester tester, MemoryWardrobe wardrobe, MemoryLooks looks, TodayWeather today) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(WardrobeScope.scope(
        wardrobe,
        child: ServicesScope(
          services: fakeServices(looks: looks, todayWeather: today),
          child: MaterialApp(
            home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, onOpenStylist: () {}, now: () => clock)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    WardrobeScreenState stateOf(WidgetTester tester) => tester.state<WardrobeScreenState>(find.byType(WardrobeScreen));

    testWidgets('cache: il meteo cambia (sereno, pioggia, sereno) e la lista segue ogni volta', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe, looks, today);
      expect(find.text('Look uno'), findsOneWidget);

      today.publish(rainy, clock);
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsNothing);
      expect(find.text('Nessun look salvato va bene per il meteo di oggi'), findsOneWidget);

      today.publish(mild, clock);
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsOneWidget);
    });

    testWidgets('cache: stesso meteo, un look nuovo salvato compare alla rilettura', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe, looks, today);
      expect(find.text('Look due'), findsNothing);

      await looks.createLook(title: 'Look due', itemIds: const ['t', 'b']);
      await stateOf(tester).reload();
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsOneWidget);
      expect(find.text('Look due'), findsOneWidget);
    });

    testWidgets('cache: look eliminato e poi capo cambiato, la rilettura aggiorna la sezione', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      await looks.createLook(title: 'Look due', itemIds: const ['t', 'b']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe, looks, today);
      expect(find.textContaining('Look '), findsWidgets);

      await looks.deleteLook(looks.all.firstWhere((l) => l.title == 'Look due').id);
      await stateOf(tester).reload();
      await tester.pumpAndSettle();
      expect(find.text('Look due'), findsNothing);
      expect(find.text('Look uno'), findsOneWidget);

      // Il capo diventa troppo caldo per il meteo (calore 5 con 28 °C): il look esce.
      wardrobe.items['t'] = garment('t', 'top', 'Maglia', warmth: 5);
      today.publish(const WeatherSummary(feelsLikeC: 28, minC: 28, maxC: 28, precipitationProbability: 0), clock);
      await stateOf(tester).reload();
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsNothing);
    });

    testWidgets('meteo pubblicato mentre la schermata è nascosta e poi tolta: nessuna eccezione', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      final today = TodayWeather();
      await pump(tester, wardrobe, looks, today);

      // Notifiche a raffica, poi la schermata viene smontata: il listener va tolto, nessun setState dopo dispose.
      today.publish(mild, clock);
      today.publish(rainy, clock);
      today.clear();
      today.publish(mild, clock);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      today.publish(rainy, clock);
      today.clear();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('rilettura dei look che finisce dopo che la schermata è stata smontata: nessuna eccezione', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = _GatedLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe, looks, today);

      looks.gated = true;
      unawaited(stateOf(tester).reload());
      await tester.pump();
      expect(looks.pending, hasLength(1));
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      looks.pending.single.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('tre riletture fuori ordine (la prima arriva per ultima): vale l\'ultima partita', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = _GatedLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe, looks, today);

      looks.gated = true;
      final state = stateOf(tester);
      unawaited(state.reload()); // vede solo uno
      await looks.createLook(title: 'Look due', itemIds: const ['t', 'b']);
      unawaited(state.reload()); // vede uno e due
      await looks.createLook(title: 'Look tre', itemIds: const ['t', 'b']);
      unawaited(state.reload()); // vede tutti e tre
      await tester.pump();
      expect(looks.pending, hasLength(3));

      looks.pending[2].complete();
      await tester.pump();
      looks.pending[1].complete();
      await tester.pump();
      looks.pending[0].complete();
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsOneWidget);
      expect(find.text('Look due'), findsOneWidget);
      expect(find.text('Look tre'), findsOneWidget);
    });

    testWidgets('meteo con intervallo che non contiene oggi: il look c\'è, senza riga «Va bene da»', (tester) async {
      final light = garment('l', 'outerwear', 'Giubbino', warmth: 1);
      final wardrobe = MemoryWardrobe([
        garment('t1', 'top', 'Maglia leggera', warmth: 1),
        garment('b1', 'bottom', 'Short', warmth: 1),
        light,
      ]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t1', 'b1', 'l']);
      final today = TodayWeather()..publish(swingDay, clock);
      await pump(tester, wardrobe, looks, today);

      expect(find.text('Look uno'), findsOneWidget);
      expect(find.textContaining('Va bene da'), findsNothing);
      // Solo la riga del look: le card dei capi in griglia hanno la loro etichetta («utilizzo-griglia»).
      expect(find.byWidgetPredicate((w) => w is Text && w.data == 'Mai indossato' && w.key == null), findsOneWidget);
    });
  });

  group('con lo Stylist', () {
    testWidgets('cambi di scheda e di meteo con le due schermate vive: nessuna eccezione di setState', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      final today = TodayWeather();
      final weather = FakeWeather(mild);
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(DressItApp(
        wardrobe: wardrobe,
        services: fakeServices(
          settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'posizione'}),
          location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
          weather: weather,
          looks: looks,
          todayWeather: today,
        ),
      ));
      await tester.pumpAndSettle();

      Future<void> tab(String label) async {
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
        await tester.pumpAndSettle();
      }

      await tab('Stylist');
      expect(today.summary, same(mild));
      await tab('Armadio');
      expect(tester.takeException(), isNull);
      await tab('Stylist');
      await tester.tap(find.text('Cambia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Senza meteo'));
      await tester.pumpAndSettle();
      expect(today.summary, isNull);
      await tab('Armadio');
      expect(find.text('Pronti per oggi'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('meteo non disponibile (rete assente): lo Stylist toglie il meteo di oggi e la sezione sparisce', (tester) async {
      final wardrobe = MemoryWardrobe([top, bottom]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['t', 'b']);
      final today = TodayWeather()..publish(mild, DateTime.now());
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(DressItApp(
        wardrobe: wardrobe,
        services: fakeServices(
          settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'posizione'}),
          location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
          weather: FakeWeather(null),
          looks: looks,
          todayWeather: today,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Stylist')));
      await tester.pumpAndSettle();

      expect(today.summary, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
