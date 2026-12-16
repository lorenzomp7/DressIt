// Il conteggio dei voti negativi della settimana (voce 68): per combinazione di capi, ultimo voto della
// finestra, oggi e i 6 giorni prima. Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/weekly_dislikes.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _V = ({List<String> itemIds, bool liked, String votedOn});

_V _v(List<String> ids, bool liked, String day) => (itemIds: ids, liked: liked, votedOn: day);

void main() {
  final now = DateTime(2026, 12, 16, 0, 0, 30);

  test('la soglia è 3', () => expect(weeklyDislikeThreshold, 3));

  test('nessun voto: 0', () => expect(weeklyDislikes(const [], now), 0));

  test('due voti negativi su combinazioni diverse: 2, quindi niente invito', () {
    expect(weeklyDislikes([_v(['a', 'b'], false, '2026-12-16'), _v(['a', 'c'], false, '2026-12-15')], now), 2);
  });

  test('esattamente tre combinazioni diverse: 3', () {
    expect(
        weeklyDislikes([
          _v(['a', 'b'], false, '2026-12-16'),
          _v(['a', 'c'], false, '2026-12-15'),
          _v(['b', 'c'], false, '2026-12-14'),
        ], now),
        3);
  });

  test('[a,b] e [b,a] sono la stessa combinazione', () {
    expect(weeklyDislikes([_v(['a', 'b'], false, '2026-12-15'), _v(['b', 'a'], false, '2026-12-16')], now), 1);
  });

  test('stesso look giù in due giorni conta 1', () {
    expect(weeklyDislikes([_v(['a', 'b'], false, '2026-12-12'), _v(['a', 'b'], false, '2026-12-16')], now), 1);
  });

  test('giù poi su sulla stessa combinazione: 0; su poi giù: 1', () {
    expect(weeklyDislikes([_v(['a', 'b'], false, '2026-12-14'), _v(['a', 'b'], true, '2026-12-16')], now), 0);
    expect(weeklyDislikes([_v(['a', 'b'], true, '2026-12-14'), _v(['a', 'b'], false, '2026-12-16')], now), 1);
  });

  test('i voti positivi non contano', () {
    expect(weeklyDislikes([_v(['a'], true, '2026-12-16'), _v(['b'], true, '2026-12-16')], now), 0);
  });

  test('oggi meno 6 conta; oggi meno 7 e meno 8 no', () {
    expect(weeklyDislikes([_v(['a'], false, '2026-12-10')], now), 1);
    expect(weeklyDislikes([_v(['a'], false, '2026-12-09')], now), 0);
    expect(weeklyDislikes([_v(['a'], false, '2026-12-08')], now), 0);
  });

  test('una data futura è esclusa', () {
    expect(weeklyDislikes([_v(['a'], false, '2026-12-17')], now), 0);
  });

  test('un voto con lista di capi vuota (item_ids valido ma non una lista) si ignora', () {
    expect(weeklyDislikes([_v(const [], false, '2026-12-16'), _v(['a'], false, '2026-12-16')], now), 1);
  });

  test('mezzanotte e trenta secondi: oggi è il 16', () {
    expect(weeklyDislikes([_v(['a'], false, '2026-12-16'), _v(['b'], false, '2026-12-10')], now), 2);
  });

  test('capodanno: il 3 gennaio la finestra va dal 28 dicembre', () {
    final ny = DateTime(2027, 1, 3);
    expect(weeklyDislikes([_v(['a'], false, '2026-12-28'), _v(['b'], false, '2026-12-27')], ny), 1);
    expect(weeklyDislikes([_v(['a'], false, '2027-01-03'), _v(['b'], false, '2026-12-31')], ny), 2);
  });

  // I test sul cambio d'ora girano nel fuso della macchina (qui UTC, dove l'ora non cambia): la logica conta
  // sul calendario con dayAfter, non sulle ore, quindi il risultato non dipende dal fuso.
  test('cambio d\'ora di primavera (29/03): la finestra resta di 7 giorni di calendario', () {
    final spring = DateTime(2026, 3, 29, 12);
    expect(weeklyDislikes([_v(['a'], false, '2026-03-23'), _v(['b'], false, '2026-03-22')], spring), 1);
  });

  test('cambio d\'ora d\'autunno (25/10, 23:59): la finestra resta di 7 giorni di calendario', () {
    final autumn = DateTime(2026, 10, 25, 23, 59);
    expect(weeklyDislikes([_v(['a'], false, '2026-10-19'), _v(['b'], false, '2026-10-18')], autumn), 1);
  });

  test('il voto fuori finestra non cancella quello dentro: decide l\'ultimo della finestra', () {
    // Su fuori finestra (oggi-8), giù dentro: conta 1.
    expect(weeklyDislikes([_v(['a'], true, '2026-12-08'), _v(['a'], false, '2026-12-15')], now), 1);
    // Giù fuori finestra, su dentro: 0.
    expect(weeklyDislikes([_v(['a'], false, '2026-12-08'), _v(['a'], true, '2026-12-15')], now), 0);
    // Giù dentro, su fuori finestra (futuro): il futuro non conta, resta il giù.
    expect(weeklyDislikes([_v(['a'], false, '2026-12-15'), _v(['a'], true, '2026-12-20')], now), 1);
  });

  group('pairsHintDue', () {
    StyleVote vote({required bool liked}) => StyleVote(
        id: 'v',
        lookId: null,
        itemIds: const ['a'],
        liked: liked,
        reasons: const {},
        votedOn: '2026-12-16',
        createdAt: '2026-12-16T09:00:00Z');

    test('voto positivo: false, senza nemmeno leggere il conteggio', () async {
      var calls = 0;
      expect(await pairsHintDue(() async => ++calls, vote(liked: true)), isFalse);
      expect(calls, 0);
    });

    test('voto negativo: false sotto la soglia, true dalla soglia in su', () async {
      expect(await pairsHintDue(() async => 2, vote(liked: false)), isFalse);
      expect(await pairsHintDue(() async => 3, vote(liked: false)), isTrue);
      expect(await pairsHintDue(() async => 5, vote(liked: false)), isTrue);
    });

    test('se il conteggio lancia: false, senza propagare l\'errore', () async {
      expect(await pairsHintDue(() async => throw StateError('lettura'), vote(liked: false)), isFalse);
    });
  });
}
