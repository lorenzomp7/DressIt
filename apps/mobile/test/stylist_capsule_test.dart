// Le capsule nello stylist: quando valgono, il filtro dei capi e il requisito che con meteo freddo una capsula
// senza capospalla non riporti capi dell'armadio che non ne fanno parte (nemmeno con il ripescaggio).
// Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/stylist/availability.dart';
import 'package:dressit/stylist/capsule.dart';
import 'package:dressit/stylist/coverage.dart';
import 'package:dressit/stylist/outfit_rules.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'stylist_fakes.dart' show coldWeather;

Item garment(String id, String category, {String? name, int warmth = 4}) =>
    Item.fromJson({...itemJson(id, category: category, warmth: warmth), 'name': name ?? id});

Capsule capsule(List<String> ids, {String? from, String? to}) =>
    Capsule(id: 'c', name: 'Ufficio', startsOn: from, endsOn: to, itemIds: ids);

void main() {
  group('capsuleApplies', () {
    test('senza date vale sempre', () {
      expect(capsuleApplies(capsule([]), '2026-12-14'), isTrue);
    });

    test('con le date vale dal primo all\'ultimo giorno, estremi inclusi', () {
      final c = capsule([], from: '2026-12-10', to: '2026-12-20');
      expect(capsuleApplies(c, '2026-12-09'), isFalse);
      expect(capsuleApplies(c, '2026-12-10'), isTrue);
      expect(capsuleApplies(c, '2026-12-20'), isTrue);
      expect(capsuleApplies(c, '2026-12-21'), isFalse);
    });

    test('con una sola data l\'altro estremo è libero', () {
      expect(capsuleApplies(capsule([], from: '2026-12-10'), '2027-06-01'), isTrue);
      expect(capsuleApplies(capsule([], from: '2026-12-10'), '2026-12-09'), isFalse);
      expect(capsuleApplies(capsule([], to: '2026-12-10'), '2020-01-01'), isTrue);
      expect(capsuleApplies(capsule([], to: '2026-12-10'), '2026-12-11'), isFalse);
    });
  });

  test('capsuleDatesText dice le date in italiano, vuoto senza date', () {
    expect(capsuleDatesText(capsule([], from: '2026-12-01', to: '2026-12-31')), 'dal 01/12/2026 al 31/12/2026');
    expect(capsuleDatesText(capsule([], from: '2026-12-01')), 'dal 01/12/2026');
    expect(capsuleDatesText(capsule([], to: '2026-12-31')), 'fino al 31/12/2026');
    expect(capsuleDatesText(capsule([])), '');
  });

  test('onlyCapsule tiene solo i capi della capsula, nello stesso ordine', () {
    final items = [garment('z', 'top'), garment('b', 'bottom'), garment('a', 'top'), garment('s', 'shoes')];
    expect([for (final i in onlyCapsule(items, capsule(['s', 'z', 'a']))) i.id], ['z', 'a', 's']);
    expect(onlyCapsule(items, capsule([])), isEmpty);
    expect(onlyCapsule(items, capsule(['non-esiste'])), isEmpty);
  });

  group('con meteo freddo e una capsula senza capospalla', () {
    // La capsula ha sopra, sotto e scarpe; il cappotto è nell'armadio ma non nella capsula.
    final wardrobe = [
      garment('t1', 'top'),
      garment('t2', 'top'),
      garment('b1', 'bottom'),
      garment('b2', 'bottom'),
      garment('s1', 'shoes'),
      garment('cappotto', 'outerwear', name: 'Cappotto', warmth: 5),
    ];
    final inCapsule = capsule(['t1', 't2', 'b1', 'b2', 's1']);

    test('senza capsula il cappotto entra nella proposta (il controllo ha senso)', () {
      final cov = coverage(wardrobe, coldWeather, baseRules: layeringRules(coldWeather));
      final outfit = composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds);
      expect(outfit.map((i) => i.id), contains('cappotto'));
    });

    test('con la capsula nessun capo esterno nelle proposte, nemmeno ripescato', () {
      final available = onlyCapsule(availableForStylist(wardrobe, today: '2026-12-14'), inCapsule);
      final cov = coverage(available, coldWeather, baseRules: layeringRules(coldWeather));
      expect(cov.eligible.map((i) => i.id), isNot(contains('cappotto')));
      expect(cov.rescuedIds, isNot(contains('cappotto')));
      final outfit = composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds);
      expect(outfit, isNotEmpty);
      expect(outfit.map((i) => i.id), isNot(contains('cappotto')));
      expect(outfit.every((i) => inCapsule.itemIds.contains(i.id)), isTrue);
    });

    test('anche a ogni giorno diverso e con il capo meno recente cambiato: mai capi esterni', () {
      for (final lastWorn in [null, '2026-12-01', '2026-12-13']) {
        final worn = [for (final i in wardrobe) lastWorn == null ? i : i.withLastWornAt(lastWorn)];
        final available = onlyCapsule(worn, inCapsule);
        final cov = coverage(available, coldWeather, baseRules: layeringRules(coldWeather));
        final outfit = composeOutfit(cov.eligible, cov.rules, rescuedIds: cov.rescuedIds);
        expect(outfit.map((i) => i.id), isNot(contains('cappotto')));
      }
    });
  });

  test('una capsula vuota non dà nessuna proposta', () {
    final wardrobe = [garment('t1', 'top'), garment('b1', 'bottom')];
    final available = onlyCapsule(wardrobe, capsule([]));
    final cov = coverage(available, null);
    expect(cov.possible, isFalse);
    expect(composeOutfit(cov.eligible, cov.rules), isEmpty);
  });

  test('una capsula con un solo sopra e un solo sotto propone l\'unico outfit possibile', () {
    final wardrobe = [garment('t1', 'top'), garment('t2', 'top'), garment('b1', 'bottom'), garment('b2', 'bottom')];
    final available = onlyCapsule(wardrobe, capsule(['t2', 'b2']));
    final cov = coverage(available, null);
    expect(cov.possible, isTrue);
    expect(composeOutfit(cov.eligible, cov.rules).map((i) => i.id), unorderedEquals(['t2', 'b2']));
  });
}
