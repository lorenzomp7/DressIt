import 'models.dart';
import 'wear_day.dart';

/// Da quanti voti negativi (combinazioni diverse, in 7 giorni) l'app invita a controllare le coppie vietate.
const weeklyDislikeThreshold = 3;

/// Quante combinazioni di capi hanno oggi un voto negativo negli ultimi 7 giorni (oggi e i 6 prima, sul
/// calendario). [votes] arriva in ordine cronologico: per ogni combinazione (i capi, in qualsiasi ordine)
/// decide l'ultimo voto della finestra, e si conta se è negativo. Date fuori finestra o future non contano;
/// un voto senza capi si ignora. Unico punto della logica: le schermate non la ripetono.
///
/// «Ultimo» vuol dire per `created_at` e `rowid` (l'ordine in cui arrivano i voti): `updateVote` non
/// aggiorna `created_at`, quindi un voto cambiato dopo che ne è nato uno più recente sulla stessa
/// combinazione conta come il più vecchio (caso raro, accettato).
int weeklyDislikes(Iterable<({List<String> itemIds, bool liked, String votedOn})> votes, DateTime now) {
  final from = dayAfter(now, -6);
  final to = localDay(now);
  final last = <String, bool>{};
  for (final vote in votes) {
    if (vote.itemIds.isEmpty) continue;
    if (vote.votedOn.compareTo(from) < 0 || vote.votedOn.compareTo(to) > 0) continue;
    final key = (List<String>.of(vote.itemIds)..sort()).join('\u0000');
    last[key] = vote.liked;
  }
  return last.values.where((liked) => !liked).length;
}

/// true se, dopo aver salvato [saved], va mostrato l'invito: il voto è negativo e le combinazioni con un
/// voto negativo questa settimana sono almeno [weeklyDislikeThreshold]. Un errore di lettura non deve far
/// sembrare fallito un voto già salvato: in quel caso niente invito.
Future<bool> pairsHintDue(Future<int> Function() count, StyleVote saved) async {
  if (saved.liked) return false;
  try {
    return await count() >= weeklyDislikeThreshold;
  } catch (_) {
    return false;
  }
}
