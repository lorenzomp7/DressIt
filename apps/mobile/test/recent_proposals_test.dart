// Le regole pure delle ultime proposte: cosa si può segnare come indossato e il testo del meteo. Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/recent_proposals.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item garment(String id, String name, {String? status, bool paused = false}) =>
    Item.fromJson({...itemJson(id, name: name, status: status), 'pausedForStylist': paused});

StylistProposal proposal(List<ProposalItem> items,
        {ProposalWeatherKind kind = ProposalWeatherKind.nessuno, WearWeather? weather}) =>
    StylistProposal(
      id: 'p',
      proposedOn: '2026-12-12',
      createdAt: '2026-12-12T09:00:00Z',
      weatherKind: kind,
      weather: weather,
      items: items,
    );

void main() {
  final wardrobe = {
    'a': garment('a', 'Maglia A'),
    'b': garment('b', 'Jeans B'),
  };

  test('capi tutti nell\'armadio e disponibili: si può segnare, nessun problema', () {
    final p = proposal(const [ProposalItem(itemId: 'a', name: 'Maglia A'), ProposalItem(itemId: 'b', name: 'Jeans B')]);
    expect(proposalProblems(p, wardrobe), isEmpty);
    expect(canWear(p, wardrobe), isTrue);
  });

  test('un capo eliminato: non si può segnare, motivo «Capo eliminato: …»', () {
    final p = proposal(const [ProposalItem(itemId: null, name: 'Maglia A'), ProposalItem(itemId: 'b', name: 'Jeans B')]);
    expect(proposalProblems(p, wardrobe), ['Capo eliminato: Maglia A']);
    expect(canWear(p, wardrobe), isFalse);
    expect(hasDeletedItems(p), isTrue);
  });

  test('un id che non è più nell\'armadio conta come eliminato', () {
    final p = proposal(const [ProposalItem(itemId: 'zzz', name: 'Fantasma')]);
    expect(proposalProblems(p, wardrobe), ['Capo eliminato: Fantasma']);
  });

  test('lavanderia, prestato e archiviato: non si può segnare, con lo stato nel motivo', () {
    for (final (status, label) in [
      (itemStatusLavanderia, 'In lavanderia'),
      (itemStatusPrestato, 'Prestato'),
      (itemStatusArchiviato, 'Archiviato'),
    ]) {
      final closet = {'a': garment('a', 'Maglia A', status: status)};
      final p = proposal(const [ProposalItem(itemId: 'a', name: 'Maglia A')]);
      expect(proposalProblems(p, closet), ['Maglia A: $label'], reason: status);
      expect(canWear(p, closet), isFalse, reason: status);
    }
  });

  test('«Non propormelo per ora» non impedisce di segnare il capo', () {
    final closet = {'a': garment('a', 'Maglia A', paused: true)};
    final p = proposal(const [ProposalItem(itemId: 'a', name: 'Maglia A')]);
    expect(canWear(p, closet), isTrue);
  });

  test('senza capi non si può segnare', () {
    expect(canWear(proposal(const []), wardrobe), isFalse);
  });

  test('il testo del meteo: reale, a mano, nessuno', () {
    const w = WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true);
    expect(proposalWeatherText(proposal(const [], kind: ProposalWeatherKind.reale, weather: w)),
        'Meteo reale: percepiti 8 °C · min 5 / max 11 °C · pioggia');
    expect(proposalWeatherText(proposal(const [], kind: ProposalWeatherKind.manuale, weather: w)),
        'Meteo a mano: percepiti 8 °C · min 5 / max 11 °C · pioggia');
    expect(proposalWeatherText(proposal(const [])), 'Senza meteo');
  });

  test('i codici del tipo di meteo', () {
    expect(ProposalWeatherKind.fromCode('reale'), ProposalWeatherKind.reale);
    expect(ProposalWeatherKind.fromCode('manuale'), ProposalWeatherKind.manuale);
    expect(ProposalWeatherKind.fromCode('nessuno'), ProposalWeatherKind.nessuno);
    expect(ProposalWeatherKind.fromCode('altro'), isNull);
  });
}
