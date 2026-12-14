// I look di un viaggio e la lista della valigia (funzioni pure). Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/storage/local_trips_repository.dart' show tripDays, tripLastDay;
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:dressit/stylist/trip_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'stylist_fakes.dart' show coldWeather, hotWeather;

Item garment(String id, String category,
        {String? name, int warmth = 4, String? lastWornAt, String? storedUntil, int? love}) =>
    Item.fromJson({
      ...itemJson(id, category: category, warmth: warmth, lastWornAt: lastWornAt, storedUntil: storedUntil, love: love),
      'name': name ?? id,
    });

void main() {
  final wardrobe = [
    garment('t1', 'top'),
    garment('t2', 'top'),
    garment('t3', 'top'),
    garment('b1', 'bottom'),
    garment('b2', 'bottom'),
    garment('b3', 'bottom'),
    garment('s1', 'shoes'),
  ];

  List<String> ids(TripDayOutfit d) => [for (final i in d.outfit) i.id];

  test('i giorni del viaggio seguono il calendario, anche a cavallo dell\'anno', () {
    expect(tripDays('2026-12-30', 4), ['2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02']);
    expect(tripLastDay('2026-12-30', 4), '2027-01-02');
    expect(tripLastDay('2026-12-14', 1), '2026-12-14');
  });

  test('i look ruotano: con più capi del bisogno i primi giorni non sono tutti uguali', () {
    final days = tripDays('2026-12-14', 3);
    final plan = planTripOutfits(items: wardrobe, days: days, weather: const {});
    final tops = [for (final d in plan) ids(d).firstWhere((id) => id.startsWith('t'))];
    final bottoms = [for (final d in plan) ids(d).firstWhere((id) => id.startsWith('b'))];
    expect(tops.toSet(), hasLength(3));
    expect(bottoms.toSet(), hasLength(3));
    expect(plan.every((d) => ids(d).contains('s1')), isTrue);
  });

  test('senza meteo valgono le regole senza meteo, uguali a quelle dello stylist', () {
    final plan = planTripOutfits(items: wardrobe, days: ['2026-12-14'], weather: const {});
    final cov = coverage(wardrobe, null, baseRules: layeringRules(null));
    final expected = composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds);
    expect(ids(plan.single), [for (final i in expected) i.id]);
    expect(plan.single.weather, isNull);
  });

  test('il meteo di ogni giorno conta: freddo con il cappotto, caldo senza', () {
    final withCoat = [...wardrobe, garment('cappotto', 'outerwear', warmth: 5)];
    final plan = planTripOutfits(
      items: withCoat,
      days: ['2026-12-14', '2026-12-15'],
      weather: {'2026-12-14': coldWeather, '2026-12-15': hotWeather},
    );
    expect(ids(plan[0]), contains('cappotto'));
    expect(ids(plan[1]), isNot(contains('cappotto')));
  });

  test('un giorno senza previsione si compone senza meteo, gli altri col loro meteo', () {
    final withCoat = [...wardrobe, garment('cappotto', 'outerwear', warmth: 5)];
    final plan = planTripOutfits(
      items: withCoat,
      days: ['2026-12-14', '2026-12-15'],
      weather: {'2026-12-14': coldWeather, '2026-12-15': null},
    );
    expect(plan[0].weather, isNotNull);
    expect(plan[1].weather, isNull);
    expect(ids(plan[1]), isNotEmpty);
  });

  test('i capi non disponibili quel giorno restano fuori; rientrano dal giorno dopo la fine del magazzino', () {
    final items = [
      garment('t1', 'top', storedUntil: '2026-12-15'),
      garment('t2', 'top'),
      garment('b1', 'bottom'),
      garment('b2', 'bottom'),
      garment('s1', 'shoes'),
      garment('paused', 'top', lastWornAt: '2020-01-01').copyWith(pausedForStylist: true),
    ];
    final plan = planTripOutfits(items: items, days: tripDays('2026-12-14', 3), weather: const {});
    expect(ids(plan[0]), isNot(contains('t1')));
    expect(ids(plan[1]), isNot(contains('t1')));
    expect(plan.expand(ids), isNot(contains('paused')));
    // t1 non è mai stato indossato, t2 sì (nei giorni prima): il 16 torna in gioco e vince.
    expect(ids(plan[2]), contains('t1'));
  });

  test('la capsula limita i giorni in cui vale; fuori dalle date si usa tutto l\'armadio e lo dice', () {
    final capsule = Capsule(id: 'c', name: 'Mare', startsOn: '2026-12-14', endsOn: '2026-12-14', itemIds: ['t1', 'b1', 's1']);
    final plan = planTripOutfits(items: wardrobe, days: ['2026-12-14', '2026-12-15'], weather: const {}, capsule: capsule);
    expect(ids(plan[0]), unorderedEquals(['t1', 'b1', 's1']));
    expect(plan[0].capsuleUsed, isTrue);
    expect(plan[1].capsuleUsed, isFalse);
    expect(ids(plan[1]), isNotEmpty);
  });

  test('i giorni già pianificati si saltano e non contano per la rotazione', () {
    final days = tripDays('2026-12-14', 3);
    final all = planTripOutfits(items: wardrobe, days: days, weather: const {});
    final skipped = planTripOutfits(items: wardrobe, days: days, weather: const {}, alreadyPlanned: {days[0]});
    expect(skipped.map((d) => d.day), [days[1], days[2]]);
    // Il primo giorno composto è come se fosse il primo del viaggio: stesso look di «all» per il giorno 0.
    expect(ids(skipped[0]), ids(all[0]));
  });

  test('senza capi adatti un giorno ha un look vuoto e gli altri no', () {
    final plan = planTripOutfits(items: [garment('t1', 'top')], days: ['2026-12-14'], weather: const {});
    expect(plan.single.outfit, isEmpty);
  });

  group('packingList', () {
    test('14 giorni con pochi capi: ogni capo una volta sola', () {
      final plan = planTripOutfits(
          items: [wardrobe[0], wardrobe[1], wardrobe[3], wardrobe[4], wardrobe[6]],
          days: tripDays('2026-12-14', 14),
          weather: const {});
      expect(plan.every((d) => d.outfit.isNotEmpty), isTrue);
      final list = packingList([for (final d in plan) d.outfit]);
      expect(list.map((i) => i.id).toSet(), hasLength(list.length));
      expect(list.map((i) => i.id), unorderedEquals(['t1', 't2', 'b1', 'b2', 's1']));
    });

    test('look identici in più giorni non raddoppiano i capi', () {
      final same = [wardrobe[0], wardrobe[3], wardrobe[6]];
      final list = packingList([same, same, same, same]);
      expect(list, hasLength(3));
    });

    test('un piano già esistente con capi in comune con i nuovi look: nessun doppione', () {
      final existing = [wardrobe[0], wardrobe[3]];
      final generated = [wardrobe[0], wardrobe[4], wardrobe[6]];
      final list = packingList([existing, generated]);
      expect(list.map((i) => i.id), unorderedEquals(['t1', 'b1', 'b2', 's1']));
    });

    test('ordinata per categoria (sopra, sotto, scarpe…) e poi per nome', () {
      final list = packingList([
        [garment('x1', 'shoes', name: 'Stivali'), garment('x2', 'top', name: 'Zip'), garment('x3', 'bottom', name: 'Jeans')],
        [garment('x4', 'top', name: 'Camicia'), garment('x5', 'outerwear', name: 'Giacca'), garment('x6', 'accessory', name: 'Sciarpa')],
      ]);
      expect([for (final i in list) i.name], ['Camicia', 'Zip', 'Jeans', 'Giacca', 'Stivali', 'Sciarpa']);
    });

    test('senza look la lista è vuota', () {
      expect(packingList(const []), isEmpty);
    });
  });
}
