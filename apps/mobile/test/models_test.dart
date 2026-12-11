import 'package:dressit/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('Item.fromJson legge dominantColor come ARGB', () {
    final item = Item.fromJson({...itemJson('1'), 'dominantColor': 0xFF336699});
    expect(item.dominantColor, 0xFF336699);
  });

  test('Item.fromJson tollera dominantColor assente, nullo o non valido', () {
    expect(Item.fromJson(itemJson('1')).dominantColor, isNull);
    expect(Item.fromJson({...itemJson('1'), 'dominantColor': null}).dominantColor, isNull);
    expect(Item.fromJson({...itemJson('1'), 'dominantColor': '#336699'}).dominantColor, isNull);
    expect(Item.fromJson({...itemJson('1'), 'dominantColor': 1.5}).dominantColor, isNull);
  });

  test('Item.fromJson: stato assente, nullo o sconosciuto = disponibile; i valori validi si leggono', () {
    expect(Item.fromJson(itemJson('1')).status, itemStatusDisponibile);
    expect(Item.fromJson({...itemJson('1'), 'status': null}).status, itemStatusDisponibile);
    expect(Item.fromJson({...itemJson('1'), 'status': 'perso'}).status, itemStatusDisponibile);
    expect(Item.fromJson({...itemJson('1'), 'status': 3}).status, itemStatusDisponibile);
    for (final s in [itemStatusDisponibile, itemStatusLavanderia, itemStatusPrestato, itemStatusArchiviato]) {
      expect(Item.fromJson({...itemJson('1'), 'status': s}).status, s);
    }
    expect(itemStatusLabels.keys, ['disponibile', 'lavanderia', 'prestato', 'archiviato']);
    expect(itemStatusLabels.values, ['Disponibile', 'In lavanderia', 'Prestato', 'Archiviato']);
  });

  test('copyWith: lo stato si cambia e si conserva; uno sconosciuto non entra; editableJson non lo manda', () {
    final item = Item.fromJson({...itemJson('1'), 'status': 'prestato'});
    expect(item.copyWith(name: 'Altro').status, itemStatusPrestato);
    expect(item.copyWith(status: itemStatusLavanderia).status, itemStatusLavanderia);
    expect(item.copyWith(status: 'perso').status, itemStatusDisponibile);
    expect(item.editableJson().containsKey('status'), isFalse);
  });

  test('Item.fromJson legge wearCount; assente, nullo, negativo o non numerico = 0', () {
    expect(Item.fromJson(itemJson('1')).wearCount, 0);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': 4}).wearCount, 4);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': null}).wearCount, 0);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': '4'}).wearCount, 0);
    expect(Item.fromJson({...itemJson('1'), 'wearCount': -2}).wearCount, 0);
  });

  test('Item.fromJson legge prezzo, valuta e data; assenti o non validi = null, EUR, null', () {
    final bare = Item.fromJson(itemJson('1'));
    expect([bare.priceCents, bare.currency, bare.purchasedOn], [null, 'EUR', null]);
    final full = Item.fromJson(itemJson('1', priceCents: 5990, currency: 'USD', purchasedOn: '2026-03-01'));
    expect([full.priceCents, full.currency, full.purchasedOn], [5990, 'USD', '2026-03-01']);
    for (final bad in [-1, 100000001, 1.5, '60', true]) {
      expect(Item.fromJson({...itemJson('1'), 'priceCents': bad}).priceCents, isNull, reason: '$bad');
    }
    expect(Item.fromJson({...itemJson('1'), 'priceCents': 0}).priceCents, 0);
    for (final bad in ['eu', 'EURO', 'usd', 'E1R', 5, null]) {
      expect(Item.fromJson({...itemJson('1'), 'currency': bad}).currency, 'EUR', reason: '$bad');
    }
    for (final bad in ['2026-02-30', '2026/03/01', '1/3/2026', 5]) {
      expect(Item.fromJson({...itemJson('1'), 'purchasedOn': bad}).purchasedOn, isNull, reason: '$bad');
    }
  });

  test('withPurchase sostituisce i tre campi (anche con null); copyWith li conserva', () {
    final item = Item.fromJson(itemJson('1', priceCents: 5990, currency: 'USD', purchasedOn: '2026-03-01'));
    final kept = item.copyWith(name: 'Altro');
    expect([kept.priceCents, kept.currency, kept.purchasedOn], [5990, 'USD', '2026-03-01']);
    final cleared = item.withPurchase();
    expect([cleared.priceCents, cleared.currency, cleared.purchasedOn], [null, 'EUR', null]);
    final changed = item.withPurchase(priceCents: 100, currency: 'CHF', purchasedOn: '2026-04-02');
    expect([changed.priceCents, changed.currency, changed.purchasedOn], [100, 'CHF', '2026-04-02']);
    expect(changed.name, item.name);
    expect(item.editableJson().containsKey('priceCents'), isFalse);
  });

  test('copyWith conserva wearCount e lastWornAt; editableJson non li manda', () {
    final item = Item.fromJson({...itemJson('1'), 'wearCount': 3, 'lastWornAt': '2026-12-01'});
    final copy = item.copyWith(name: 'Altro', status: itemStatusPrestato);
    expect(copy.wearCount, 3);
    expect(copy.lastWornAt, '2026-12-01');
    expect(item.editableJson().containsKey('wearCount'), isFalse);
  });

  test('copyWith conserva il colore e lo imposta; editableJson non lo manda al server', () {
    final item = Item.fromJson(itemJson('1'));
    final colored = item.copyWith(dominantColor: 0xFFCC8844);
    expect(colored.dominantColor, 0xFFCC8844);
    expect(colored.copyWith(name: 'Altro').dominantColor, 0xFFCC8844);
    expect(colored.editableJson().containsKey('dominantColor'), isFalse);
  });

  test('pausedForStylist: falso se manca; fromJson, copyWith e withPurchase lo conservano', () {
    expect(Item.fromJson(itemJson('1')).pausedForStylist, isFalse);
    expect(Item.fromJson({...itemJson('1'), 'pausedForStylist': 'si'}).pausedForStylist, isFalse);
    final paused = Item.fromJson({...itemJson('1'), 'pausedForStylist': true});
    expect(paused.pausedForStylist, isTrue);
    expect(paused.copyWith(name: 'Altro', status: itemStatusPrestato).pausedForStylist, isTrue);
    expect(paused.copyWith(dominantColor: 0xFFCC8844).pausedForStylist, isTrue);
    expect(paused.copyWith(pausedForStylist: false).pausedForStylist, isFalse);
    // Regressione: il salvataggio della scheda passa da withPurchase e non deve perdere l'interruttore.
    expect(paused.withPurchase(priceCents: 100, currency: 'EUR').pausedForStylist, isTrue);
    expect(paused.copyWith(pausedForStylist: false).withPurchase(priceCents: 100).pausedForStylist, isFalse);
    expect(paused.editableJson().containsKey('pausedForStylist'), isFalse);
  });

  test('StyleReason: codici e testi italiani, fromCode', () {
    expect([for (final r in StyleReason.values) r.code],
        ['troppo_caldo', 'troppo_freddo', 'colori', 'troppo_formale', 'troppo_informale', 'non_mio_stile']);
    expect(StyleReason.troppoCaldo.label, 'Troppo caldo');
    expect(StyleReason.nonMioStile.label, 'Non è il mio stile');
    expect(StyleReason.fromCode('colori'), StyleReason.colori);
    expect(StyleReason.fromCode('brutto'), isNull);
    expect(StyleReason.fromCode(null), isNull);
    expect(StyleVote.maxReasons, 3);
  });
}
