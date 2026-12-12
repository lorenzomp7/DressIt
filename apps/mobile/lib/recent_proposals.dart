import 'models.dart';
import 'wear_weather.dart';

/// Con quale meteo è stata composta una proposta dello stylist: quello reale (posizione o città), uno
/// impostato a mano, oppure nessuno. Il codice è quello salvato nel database.
enum ProposalWeatherKind {
  reale('reale'),
  manuale('manuale'),
  nessuno('nessuno');

  const ProposalWeatherKind(this.code);
  final String code;

  /// Il tipo con questo codice, null se non lo conosco.
  static ProposalWeatherKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Un capo di una proposta. [itemId] è null se il capo non esiste più nell'armadio: la proposta tiene il
/// nome che il capo aveva.
class ProposalItem {
  const ProposalItem({required this.itemId, required this.name});
  final String? itemId;
  final String name;

  bool get deleted => itemId == null;
}

/// Una proposta dello stylist tra le ultime 20: il giorno, il meteo usato (solo temperature e pioggia, mai
/// il luogo) e i capi in ordine.
class StylistProposal {
  const StylistProposal({
    required this.id,
    required this.proposedOn,
    required this.createdAt,
    required this.weatherKind,
    required this.weather,
    required this.items,
  });

  final String id;

  /// Il giorno della proposta (YYYY-MM-DD).
  final String proposedOn;
  final String createdAt;
  final ProposalWeatherKind weatherKind;

  /// I quattro numeri del meteo; null se la proposta era senza meteo.
  final WearWeather? weather;
  final List<ProposalItem> items;
}

/// Perché una proposta non si può segnare come indossata: un messaggio per ogni capo eliminato («Capo
/// eliminato: X») o non disponibile («X: In lavanderia»). «Non propormelo per ora» non conta: riguarda solo
/// lo stylist, il capo si può indossare. [wardrobe] è l'armadio attuale, per id.
List<String> proposalProblems(StylistProposal proposal, Map<String, Item> wardrobe) {
  final problems = <String>[];
  for (final item in proposal.items) {
    final garment = item.itemId == null ? null : wardrobe[item.itemId];
    if (garment == null) {
      problems.add('Capo eliminato: ${item.name}');
    } else if (garment.status != itemStatusDisponibile) {
      problems.add('${garment.name}: ${itemStatusLabels[garment.status] ?? garment.status}');
    }
  }
  return problems;
}

/// true se la proposta ha almeno un capo e nessun problema: si può segnare come indossata.
bool canWear(StylistProposal proposal, Map<String, Item> wardrobe) =>
    proposal.items.isNotEmpty && proposalProblems(proposal, wardrobe).isEmpty;

/// true se un capo della proposta è stato eliminato dall'armadio.
bool hasDeletedItems(StylistProposal proposal) => proposal.items.any((i) => i.deleted);

/// Il meteo usato dalla proposta in una riga: «Meteo reale: percepiti 8 °C · …», «Meteo a mano: …» o
/// «Senza meteo».
String proposalWeatherText(StylistProposal proposal) {
  final weather = proposal.weather;
  return switch (proposal.weatherKind) {
    ProposalWeatherKind.nessuno => 'Senza meteo',
    ProposalWeatherKind.reale => weather == null ? 'Meteo non salvato' : 'Meteo reale: ${weather.label}',
    ProposalWeatherKind.manuale => weather == null ? 'Meteo a mano' : 'Meteo a mano: ${weather.label}',
  };
}
