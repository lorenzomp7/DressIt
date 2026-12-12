// «Pronti per oggi», casi limite (QA): soglie del meteo, coerenza dei gradi mostrati, capi tolti, look eliminato
// con «Annulla», meteo che cambia, pagina di un altro giorno, schermo stretto con testo grande. Dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/ready_looks.dart';
import 'package:dressit/screens/stylist.dart';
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

Item garment(String id, String category, String name, {String? lastWornAt, int warmth = 3, bool paused = false}) =>
    Item.fromJson({
      ...itemJson(id, category: category, name: name, warmth: warmth),
      'lastWornAt': lastWornAt,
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

/// I look in memoria con la lettura che si può far arrivare in ritardo: ogni `listLooks` fotografa i look
/// al momento della chiamata e risponde solo quando il test completa il suo `Completer`.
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

List<String> ids(List<ReadyLook> ready) => [for (final r in ready) r.look.id];

WeatherSummary now(int feels, {int rain = 0, int code = 0}) =>
    WeatherSummary(feelsLikeC: feels, minC: feels, maxC: feels, precipitationProbability: rain, weatherCode: code);

const mild = WeatherSummary(feelsLikeC: 16, minC: 14, maxC: 18, precipitationProbability: 0);

void main() {
  group('regole (logica pura)', () {
    final top = garment('t', 'top', 'Maglia');
    final bottom = garment('b', 'bottom', 'Jeans');

    test('elenchi vuoti: nessun look e nessuna eccezione', () {
      expect(readyLooks(looks: const [], items: [top, bottom], weather: mild), isEmpty);
      expect(readyLooks(looks: [lookOf('a', [top, bottom])], items: const [], weather: mild), isEmpty);
    });

    test('codice meteo di pioggia (61+) o neve senza probabilità: serve il capospalla', () {
      final coat = garment('c', 'outerwear', 'Giacca');
      final looks = [lookOf('senza', [top, bottom]), lookOf('con', [top, bottom, coat])];
      final all = [top, bottom, coat];
      for (final code in [61, 71, 95]) {
        final ready = readyLooks(looks: looks, items: all, weather: now(16, code: code));
        expect(ids(ready), ['con'], reason: 'codice $code');
      }
      // Codice 3 (nuvoloso) e probabilità 49%: non è pioggia.
      expect(ids(readyLooks(looks: looks, items: all, weather: now(16, rain: 49, code: 3))), ['senza', 'con']);
      // 50%: è pioggia.
      expect(ids(readyLooks(looks: looks, items: all, weather: now(16, rain: 50))), ['con']);
    });

    test('soglia del caldo: a 24 °C il capospalla leggero va bene, a 25 °C no', () {
      final light = garment('l', 'outerwear', 'Giubbino', warmth: 1);
      final l = lookOf('x', [top, bottom, light]);
      expect(ids(readyLooks(looks: [l], items: [top, bottom, light], weather: now(24))), ['x']);
      expect(readyLooks(looks: [l], items: [top, bottom, light], weather: now(25)), isEmpty);
    });

    test('a 28 °C con pioggia il look con un capospalla leggero compare, quello con il cappotto no', () {
      final light = garment('l', 'outerwear', 'Giubbino', warmth: 1);
      final coat = garment('c', 'outerwear', 'Cappotto', warmth: 5);
      final ready = readyLooks(
        looks: [lookOf('leggero', [top, bottom, light]), lookOf('cappotto', [top, bottom, coat])],
        items: [top, bottom, light, coat],
        weather: now(28, rain: 90),
      );
      expect(ids(ready), ['leggero']);
    });

    test('i gradi mostrati comprendono sempre i gradi di oggi quando il look è proposto', () {
      // Se il look compare oggi, l'intervallo «Va bene da X a Y» non deve escludere la temperatura di oggi.
      final samples = <List<Item>>[
        [garment('a', 'top', 'a', warmth: 1), garment('b', 'bottom', 'b', warmth: 1)],
        [garment('a', 'top', 'a', warmth: 3), garment('b', 'bottom', 'b', warmth: 3), garment('c', 'outerwear', 'c', warmth: 1)],
        [garment('a', 'dress', 'a', warmth: 2), garment('c', 'outerwear', 'c', warmth: 4)],
        [garment('a', 'top', 'a', warmth: 5), garment('b', 'bottom', 'b', warmth: 5), garment('c', 'outerwear', 'c', warmth: 5)],
      ];
      for (final items in samples) {
        for (final (rain, code) in [(0, 0), (80, 0), (0, 61), (0, 71)]) {
          for (var t = -20; t <= 40; t++) {
            final ready = readyLooks(looks: [lookOf('x', items)], items: items, weather: now(t, rain: rain, code: code));
            for (final r in ready) {
              expect(r.range, isNotNull, reason: '$t °C, pioggia $rain, codice $code');
              expect(t >= r.range!.minC && t <= r.range!.maxC, isTrue,
                  reason: '$t °C fuori da ${r.range!.minC}..${r.range!.maxC}');
            }
          }
        }
      }
    });

    test('28 °C, codice 61, probabilità 0, giubbino leggero: l\'intervallo contiene 28', () {
      final light = garment('l', 'outerwear', 'Giubbino', warmth: 1);
      final ready = readyLooks(
        looks: [lookOf('x', [top, bottom, light])],
        items: [top, bottom, light],
        weather: now(28, rain: 0, code: 61),
      );
      expect(ids(ready), ['x']);
      expect(28, inInclusiveRange(ready.single.range!.minC, ready.single.range!.maxC));
    });

    test('senza capospalla quando serve l\'intervallo non è mai «da -30 a 45»', () {
      final plain = garment('p', 'top', 'Maglia', warmth: 1);
      final shorts = garment('s', 'bottom', 'Short', warmth: 1);
      final range = lookTemperatureRange([plain, shorts], precipitationProbability: 80);
      expect(range, isNull);
      final dry = lookTemperatureRange([plain, shorts]);
      expect(dry!.minC, greaterThan(-30));
    });

    test('stessa verdetto di fitsWeather dello stylist per ogni grado (nessuna regola duplicata)', () {
      final coat = garment('c', 'outerwear', 'Cappotto', warmth: 4);
      final items = [top, bottom, coat];
      for (var t = -30; t <= 45; t++) {
        final w = now(t, rain: 80);
        final rules = layeringRules(w);
        final expected = items.every((i) => fitsWeather(i, rules));
        final ready = readyLooks(looks: [lookOf('x', items)], items: items, weather: w);
        expect(ready.isNotEmpty, expected, reason: '$t °C');
      }
    });

    test('capo ripetuto nello stesso look e capi con data di ultimo uso illeggibile non fanno cadere nulla', () {
      final odd = garment('o', 'top', 'Strana', lastWornAt: 'ieri');
      final l = Look(
        id: 'dup',
        title: 'Doppio',
        source: lookSourceManual,
        favourite: false,
        createdAt: '',
        updatedAt: '',
        items: [LookItem(itemId: 'o', name: 'Strana'), LookItem(itemId: 'o', name: 'Strana'), LookItem(itemId: 'b', name: 'Jeans')],
      );
      final ready = readyLooks(looks: [l], items: [odd, bottom], weather: mild);
      expect(ids(ready), ['dup']);
      expect(ready.single.items, hasLength(3));
    });

    test('le liste passate non vengono modificate', () {
      final looks = [lookOf('b', [top, bottom]), lookOf('a', [top, bottom])];
      final items = [bottom, top];
      readyLooks(looks: looks, items: items, weather: mild);
      expect([for (final l in looks) l.id], ['b', 'a']);
      expect([for (final i in items) i.id], ['b', 't']);
    });
  });

  group('TodayWeather', () {
    test('un meteo pubblicato ieri non vale oggi, e clear avvisa una sola volta', () {
      final today = TodayWeather();
      var calls = 0;
      today.addListener(() => calls++);
      today.publish(mild, DateTime(2026, 12, 10, 23, 59));
      expect(today.forDay('2026-12-10'), isNotNull);
      expect(today.forDay('2026-12-11'), isNull);
      today.clear();
      today.clear();
      expect(calls, 2);
      expect(today.forDay('2026-12-10'), isNull);
    });
  });

  group('schermata Armadio', () {
    Future<void> pump(
      WidgetTester tester, {
      required MemoryWardrobe wardrobe,
      required MemoryLooks looks,
      required TodayWeather today,
      Size size = const Size(1200, 3000),
      double ratio = 3,
      double textScale = 1,
      VoidCallback? onOpenStylist,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(WardrobeScope.scope(
        wardrobe,
        child: ServicesScope(
          services: fakeServices(looks: looks, todayWeather: today),
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Scaffold(
              body: WardrobeScreen(
                onAddFirst: () {},
                onOpenStylist: onOpenStylist ?? () {},
                now: () => DateTime(2026, 12, 11, 9),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final clock = DateTime(2026, 12, 11, 9);

    testWidgets('capo eliminato dopo il salvataggio: il look sparisce alla rilettura', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe: wardrobe, looks: looks, today: today);
      expect(find.text('Look uno'), findsOneWidget);

      wardrobe.items.remove('2');
      await tester.state<WardrobeScreenState>(find.byType(WardrobeScreen)).reload();
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsNothing);
      expect(find.text('Nessun look salvato va bene per il meteo di oggi'), findsOneWidget);
    });

    testWidgets('capo messo in pausa («Non propormelo») o in lavanderia: il look esce alla rilettura', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe: wardrobe, looks: looks, today: today);
      expect(find.text('Look uno'), findsOneWidget);

      wardrobe.items['1'] = garment('1', 'top', 'Maglia', paused: true);
      await tester.state<WardrobeScreenState>(find.byType(WardrobeScreen)).reload();
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsNothing);
      expect(find.text('Chiedi allo stylist'), findsOneWidget);
    });

    testWidgets('look eliminato dalla sua pagina: sparisce, «Annulla» lo rimette', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe: wardrobe, looks: looks, today: today);

      await tester.tap(find.text('Look uno'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Elimina il look'));
      await tester.pumpAndSettle();

      expect(find.text('Look eliminato'), findsOneWidget);
      expect(find.text('Look uno'), findsNothing);
      expect(find.text('Chiedi allo stylist'), findsOneWidget);

      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsOneWidget);
      expect(find.text('Chiedi allo stylist'), findsNothing);
      expect(looks.all, hasLength(1));
    });

    testWidgets('lettura dei look non riuscita: niente sezione e niente errori', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final looks = MemoryLooks(wardrobe)..failing = true;
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe: wardrobe, looks: looks, today: today);

      expect(find.text('Pronti per oggi'), findsNothing);
      expect(find.text('Maglia'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('più di 3 look adatti: se ne vedono 3', (tester) async {
      final wardrobe = MemoryWardrobe([
        garment('1', 'top', 'Maglia'),
        garment('2', 'bottom', 'Jeans'),
      ]);
      final looks = MemoryLooks(wardrobe);
      for (var i = 1; i <= 5; i++) {
        await looks.createLook(title: 'Look n$i', itemIds: const ['1', '2']);
      }
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe: wardrobe, looks: looks, today: today);

      expect(find.textContaining('Look n'), findsNWidgets(3));
    });

    testWidgets('data di ultimo utilizzo illeggibile: non si mostra la stringa grezza', (tester) async {
      final wardrobe = MemoryWardrobe([
        garment('1', 'top', 'Maglia', lastWornAt: 'ieri sera'),
        garment('2', 'bottom', 'Jeans'),
      ]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe: wardrobe, looks: looks, today: today);

      expect(find.text('Look uno'), findsOneWidget);
      expect(find.text('Ultimo utilizzo sconosciuto'), findsOneWidget);
      expect(find.textContaining('ieri sera'), findsNothing);
    });

    testWidgets('due riletture ravvicinate: la lettura più vecchia non sovrascrive la nuova', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final looks = _GatedLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester, wardrobe: wardrobe, looks: looks, today: today);
      expect(find.text('Look uno'), findsOneWidget);

      looks.gated = true;
      final state = tester.state<WardrobeScreenState>(find.byType(WardrobeScreen));
      unawaited(state.reload()); // vede solo «Look uno»
      await looks.createLook(title: 'Look due', itemIds: const ['1', '2']);
      unawaited(state.reload()); // vede entrambi
      await tester.pump();
      expect(looks.pending, hasLength(2));

      // Arriva prima la lettura nuova, poi quella vecchia.
      looks.pending[1].complete();
      await tester.pump();
      looks.pending[0].complete();
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsOneWidget);
      expect(find.text('Look due'), findsOneWidget);
    });

    testWidgets('schermo stretto (320 px) e testo grande (2x): nessun overflow, pulsante raggiungibile', (tester) async {
      final longName = 'Camicia di lino a righe sottili con colletto alla coreana e bottoni di madreperla';
      final wardrobe = MemoryWardrobe([
        garment('1', 'top', longName, lastWornAt: '2026-11-01'),
        garment('2', 'bottom', 'Pantaloni a gamba larga color sabbia molto lunghi'),
      ]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Un titolo di look davvero molto lungo per una colazione in giardino', itemIds: const ['1', '2']);
      final today = TodayWeather()..publish(mild, clock);
      await pump(tester,
          wardrobe: wardrobe, looks: looks, today: today, size: const Size(320, 640), ratio: 1, textScale: 2);

      expect(tester.takeException(), isNull);
      expect(find.text('Pronti per oggi'), findsOneWidget);
    });

    testWidgets('schermo stretto, testo grande e nessun look adatto: il pulsante resta largo e toccabile', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia')]);
      final looks = MemoryLooks(wardrobe);
      final today = TodayWeather()..publish(mild, clock);
      var opened = 0;
      await pump(tester,
          wardrobe: wardrobe,
          looks: looks,
          today: today,
          size: const Size(320, 640),
          ratio: 1,
          textScale: 2,
          onOpenStylist: () => opened++);

      expect(tester.takeException(), isNull);
      final button = find.widgetWithText(OutlinedButton, 'Chiedi allo stylist');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(button);
      expect(opened, 1);
    });

    testWidgets('lo stesso TodayWeather sostituito da un altro: la schermata ascolta quello nuovo', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
      final first = TodayWeather();
      await pump(tester, wardrobe: wardrobe, looks: looks, today: first);
      final second = TodayWeather();
      await pump(tester, wardrobe: wardrobe, looks: looks, today: second);

      first.publish(mild, clock);
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsNothing);
      second.publish(mild, clock);
      await tester.pumpAndSettle();
      expect(find.text('Look uno'), findsOneWidget);
    });
  });

  group('con lo Stylist', () {
    testWidgets('«Cambia» e poi «Senza meteo»: la sezione sparisce dall\'Armadio', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final looks = MemoryLooks(wardrobe);
      await looks.createLook(title: 'Look uno', itemIds: const ['1', '2']);
      final today = TodayWeather();
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(DressItApp(
        wardrobe: wardrobe,
        services: fakeServices(
          settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'posizione'}),
          location: FakeLocation(const LocationResult.ok(41.9, 12.5)),
          weather: FakeWeather(mild),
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
      expect(today.summary, isNotNull);
      await tab('Armadio');
      expect(find.text('Look uno'), findsOneWidget);

      await tab('Stylist');
      await tester.tap(find.text('Cambia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Senza meteo'));
      await tester.pumpAndSettle();
      expect(today.summary, isNull);
      await tab('Armadio');
      expect(find.text('Pronti per oggi'), findsNothing);
    });

    testWidgets('la pagina di un altro giorno non cancella il meteo di oggi già letto', (tester) async {
      final wardrobe = MemoryWardrobe([garment('1', 'top', 'Maglia'), garment('2', 'bottom', 'Jeans')]);
      final today = TodayWeather()..publish(mild, DateTime.now());
      // Posizione negata: nella pagina del giorno il meteo resta null.
      await tester.pumpWidget(WardrobeScope.scope(
        wardrobe,
        child: ServicesScope(
          services: fakeServices(
            settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'posizione'}),
            location: FakeLocation(LocationResult.negato),
            todayWeather: today,
          ),
          child: MaterialApp(home: StylistScreen(onAddItems: () {}, planDay: '2026-12-14')),
        ),
      ));
      await tester.pumpAndSettle();

      expect(today.summary, isNotNull);
    });
  });
}
