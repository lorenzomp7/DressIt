import 'package:dressit/models.dart';
import 'package:dressit/photo_color.dart';
import 'package:dressit/stylist/colour_harmony.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Item _item(String id, {List<String> colors = const [], int? dominant}) =>
    Item.fromJson({...itemJson(id), 'colors': colors}).copyWith(dominantColor: dominant);

Item _of(String id, ColourFamily f) => _item(id, colors: [f.label]);

void main() {
  group('palette', () {
    test('20 famiglie con etichette ed esadecimali unici e temperature 6 neutre, 8 calde, 6 fredde', () {
      const all = ColourFamily.values;
      expect(all.length, 20);
      expect({for (final f in all) f.label}.length, 20);
      expect({for (final f in all) f.argb}.length, 20);
      expect(all.where((f) => f.temperature == ColourTemperature.neutra).length, 6);
      expect(all.where((f) => f.temperature == ColourTemperature.calda).length, 8);
      expect(all.where((f) => f.temperature == ColourTemperature.fredda).length, 6);
      for (final f in all) {
        expect(f.label, f.label.toLowerCase());
        expect(f.argb >> 24, 0xFF);
      }
    });

    test('18 coppie armoniche: nessun neutro, nessun doppione, arancione-viola assente, isHarmonic simmetrica', () {
      expect(harmonicPairs.length, 18);
      final keys = <String>{};
      for (final (a, b) in harmonicPairs) {
        expect(a.neutral || b.neutral, isFalse, reason: '$a-$b');
        expect(a == b, isFalse);
        keys.add(([a.label, b.label]..sort()).join('|'));
      }
      expect(keys.length, 18);
      expect(isHarmonic(ColourFamily.arancione, ColourFamily.viola), isFalse);
      for (final (a, b) in harmonicPairs) {
        expect(isHarmonic(a, b), isTrue);
        expect(isHarmonic(b, a), isTrue);
      }
    });
  });

  group('punteggio di coppia', () {
    test('casi del Piano: nero + rosso alto, arancione + viola basso', () {
      expect(pairScore(ColourFamily.nero, ColourFamily.rosso), 9);
      expect(colourScore([_of('a', ColourFamily.nero), _of('b', ColourFamily.rosso)])!, greaterThanOrEqualTo(8));
      expect(pairScore(ColourFamily.arancione, ColourFamily.viola), 3);
      expect(colourScore([_of('a', ColourFamily.arancione), _of('b', ColourFamily.viola)])!, lessThanOrEqualTo(4));
    });

    test('regole: stesso colore 7, armonica 10, stessa temperatura 6, caldo+freddo 3', () {
      expect(pairScore(ColourFamily.rosso, ColourFamily.rosso), 7);
      expect(pairScore(ColourFamily.nero, ColourFamily.nero), 7);
      expect(pairScore(ColourFamily.blu, ColourFamily.arancione), 10);
      expect(pairScore(ColourFamily.rosso, ColourFamily.arancione), 6);
      expect(pairScore(ColourFamily.azzurro, ColourFamily.rosso), 3);
      expect(sameColourScore, 7);
      expect(neutralScore, 9);
      expect(harmonicScore, 10);
      expect(sameTemperatureScore, 6);
      expect(warmCoolScore, 3);
    });

    test('simmetria su tutte le 400 coppie', () {
      for (final a in ColourFamily.values) {
        for (final b in ColourFamily.values) {
          expect(pairScore(a, b), pairScore(b, a), reason: '$a-$b');
        }
      }
    });

    test('colourScore è la media delle coppie, ignora i capi senza famiglia, null con meno di 2 famiglie', () {
      expect(colourScore([_of('a', ColourFamily.nero), _of('b', ColourFamily.rosso), _of('c', ColourFamily.viola)]),
          closeTo(7.0, 1e-9));
      expect(
          colourScore([_of('a', ColourFamily.nero), _item('x', colors: ['fantasia']), _of('b', ColourFamily.rosso)]),
          9.0);
      expect(colourScore([_of('a', ColourFamily.nero), _item('x')]), isNull);
      expect(colourScore([_item('x')]), isNull);
      expect(colourScore(const []), isNull);
    });

    test('weakestColourPair: la coppia peggiore solo se debole', () {
      final weak = weakestColourPair([
        _of('a', ColourFamily.arancione),
        _of('b', ColourFamily.viola),
        _of('c', ColourFamily.nero),
      ]);
      expect(weak, isNotNull);
      expect(weak!.a.id, 'a');
      expect(weak.b.id, 'b');
      expect(weak.score, 3);
      expect(weakestColourPair([_of('a', ColourFamily.nero), _of('b', ColourFamily.rosso), _of('c', ColourFamily.bianco)]),
          isNull);
    });

    test('weakestColourPair: nessun avviso se entrambi i colori vengono solo dalla foto', () {
      // panna (#F5F0DC) dalla foto cade nel giallo, cioccolato (#3E2723) nel bordeaux: famiglie sbagliate.
      final panna = _item('maglione', dominant: 0xFFF5F0DC);
      final blu = _item('pantaloni', dominant: 0xFF2255CC);
      final cioccolato = _item('scarpe', dominant: 0xFF3E2723);
      final azzurro = _item('camicia', dominant: 0xFF87CEEB);
      expect(weakestColourPair([panna, blu]), isNull);
      expect(weakestColourPair([cioccolato, azzurro]), isNull);
    });

    test('weakestColourPair: con un colore scritto l\'avviso resta; vale solo la coppia con un colore scritto', () {
      final arancione = _item('a', colors: ['arancione'], dominant: 0xFFF5F0DC);
      final viola = _item('b', colors: ['viola']);
      final weak = weakestColourPair([arancione, viola]);
      expect(weak, isNotNull);
      expect(weak!.score, 3);
      // Una coppia debole solo-foto non nasconde quella debole con un colore scritto.
      final fotoCalda = _item('c', dominant: 0xFFE0A030);
      final fotoFredda = _item('d', dominant: 0xFF2255CC);
      final scritto = _item('e', colors: ['viola']);
      final w2 = weakestColourPair([fotoCalda, fotoFredda, scritto]);
      expect(w2, isNotNull);
      expect([w2!.a.id, w2.b.id], contains('e'));
    });
  });

  group('famiglia dal nome', () {
    test('sinonimi italiani', () {
      expect(colourFamilyFromName('Blu Navy'), ColourFamily.bluNavy);
      expect(colourFamilyFromName('bordò'), ColourFamily.bordeaux);
      expect(colourFamilyFromName('jeans'), ColourFamily.denim);
      expect(colourFamilyFromName('rosso fuoco'), ColourFamily.rosso);
      expect(colourFamilyFromName('blu navy scuro'), ColourFamily.bluNavy);
      expect(colourFamilyFromName('fantasia floreale'), isNull);
      expect(colourFamilyFromName(''), isNull);
      for (final f in ColourFamily.values) {
        expect(colourFamilyFromName(f.label), f, reason: f.label);
      }
    });

    test('nessun sinonimo appartiene a due famiglie', () {
      final seen = <String, ColourFamily>{};
      for (final entry in colourSynonyms.entries) {
        for (final word in entry.value) {
          final key = word.toLowerCase();
          expect(seen.containsKey(key), isFalse, reason: 'doppione: $key');
          seen[key] = entry.key;
        }
      }
    });
  });

  group('famiglia dalla foto', () {
    test('andata e ritorno: l\'esadecimale di ogni famiglia, passato dal segnaposto, torna alla sua famiglia', () {
      for (final f in ColourFamily.values) {
        final r = ((f.argb >> 16) & 0xFF).toDouble();
        final g = ((f.argb >> 8) & 0xFF).toDouble();
        final b = (f.argb & 0xFF).toDouble();
        final placeholder = placeholderColorFromRgb(r, g, b);
        expect(colourFamilyFromArgb(placeholder), f, reason: f.label);
      }
    });
  });

  group('colourFamilyOf', () {
    test('il testo vince sulla foto', () {
      final r = colourFamilyOf(_item('a', colors: ['rosso'], dominant: ColourFamily.blu.argb));
      expect(r?.family, ColourFamily.rosso);
      expect(r?.source, ColourSource.testo);
    });

    test('testo non riconosciuto: la foto', () {
      final r = colourFamilyOf(_item('a', colors: ['fantasia'], dominant: placeholderColorFromRgb(30, 91, 184)));
      expect(r?.family, ColourFamily.blu);
      expect(r?.source, ColourSource.foto);
    });

    test('né testo né foto: null', () {
      expect(colourFamilyOf(_item('a')), isNull);
    });
  });

  group('withMainColour', () {
    test('mette il colore principale per primo', () {
      expect(withMainColour([], ColourFamily.blu), ['blu']);
      expect(withMainColour(['rosso', 'bianco'], ColourFamily.blu), ['blu', 'bianco']);
      expect(withMainColour(['fantasia', 'bianco'], ColourFamily.blu), ['blu', 'fantasia', 'bianco']);
      expect(withMainColour(['bianco', 'blu'], ColourFamily.blu), ['blu', 'bianco']);
    });
  });
}
