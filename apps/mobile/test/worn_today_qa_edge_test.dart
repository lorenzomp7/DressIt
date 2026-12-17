// QA indipendente su «Oggi ho indossato» per giorni passati: doppio tocco, cambio giorno durante il
// salvataggio, schermata chiusa a metà, errore e nuovo tentativo, capi archiviati, schermo stretto,
// testo grande, semantica dei chip. Armadio in memoria, orologio fisso, dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

/// Armadio il cui salvataggio e la cui lettura del giorno si possono fermare e poi sbloccare.
class _GatedWardrobe extends MemoryWardrobe {
  _GatedWardrobe(super.items);
  Completer<void>? saveHold;
  Completer<void>? readHold;

  @override
  Future<Set<String>> wornOn(String day) async {
    final hold = readHold;
    if (hold != null) await hold.future;
    return super.wornOn(day);
  }

  @override
  Future<({int added, int removed})> setWornOn(String day,
      {required Set<String> add, required Set<String> remove, weather}) async {
    final hold = saveHold;
    if (hold != null) await hold.future;
    return super.setWornOn(day, add: add, remove: remove, weather: weather);
  }
}

_GatedWardrobe _wardrobe({bool archived = false}) => _GatedWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
      if (archived) Item.fromJson(itemJson('3', name: 'Cappotto vecchio', status: 'archiviato')),
    ]);

Future<void> _open(WidgetTester tester, MemoryWardrobe w, {DateTime? clock}) async {
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => WornTodayScreen(now: () => clock ?? _clock))),
            child: const Text('Apri'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Apri'));
  await tester.pumpAndSettle();
}

Finder _save() => find.widgetWithText(FilledButton, 'Salva');
Finder _chip(String label) => find.widgetWithText(ChoiceChip, label);
Finder _other() => find.widgetWithText(ActionChip, 'Altro giorno…');

bool _checked(WidgetTester tester, String name) =>
    tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, name)).value ?? false;

void main() {
  group('funzioni sui giorni, casi limite', () {
    test('earliestWearDay: 29 febbraio, fine mese, cambio anno', () {
      expect(earliestWearDay(DateTime(2028, 2, 29)), '2027-02-28');
      expect(earliestWearDay(DateTime(2026, 3, 1)), '2025-03-01');
      expect(earliestWearDay(DateTime(2026, 1, 1)), '2025-01-01');
      expect(earliestWearDay(DateTime(2026, 12, 31, 23, 59)), '2025-12-31');
      expect(earliestWearDay(DateTime(2029, 2, 28)), '2028-02-28');
    });

    test('earliestWearDay è sempre prima di oggi e a meno di 13 mesi', () {
      for (var d = DateTime(2027, 1, 1); d.year < 2029; d = DateTime(d.year, d.month, d.day + 1)) {
        final earliest = earliestWearDay(d);
        expect(earliest.compareTo(localDay(d)) < 0, isTrue, reason: '$d');
        final span = d.difference(DateTime.parse(earliest)).inDays;
        expect(span, inInclusiveRange(364, 366), reason: '$d');
      }
    });

    test('isLoggableWearDay: oggi sì, domani no, formati sbagliati no', () {
      final now = DateTime(2026, 12, 11, 0, 0, 1);
      expect(isLoggableWearDay('2026-12-11', now), isTrue);
      expect(isLoggableWearDay('2026-12-12', now), isFalse);
      expect(isLoggableWearDay('2027-01-01', now), isFalse);
      expect(isLoggableWearDay('2026-12-1', now), isFalse);
      expect(isLoggableWearDay('', now), isFalse);
      expect(isLoggableWearDay('11/12/2026', now), isFalse);
      expect(isLoggableWearDay('2026-12-11T10:00', now), isFalse);
    });

    test('relativeDayLabel: ieri a cavallo del cambio d\'ora e dell\'anno', () {
      expect(relativeDayLabel('2026-10-25', DateTime(2026, 10, 26, 0, 30)), 'ieri');
      expect(relativeDayLabel('2026-03-28', DateTime(2026, 3, 29, 23, 30)), 'ieri');
      expect(relativeDayLabel('2026-12-31', DateTime(2027, 1, 1, 8)), 'ieri');
      expect(relativeDayLabel('2026-12-30', DateTime(2027, 1, 1, 8)), 'mer 30/12');
    });
  });

  testWidgets('doppio tocco su Salva: setWornOn una sola volta', (tester) async {
    final w = _wardrobe()..saveHold = Completer<void>();
    await _open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pump();
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    await tester.pump();
    w.saveHold!.complete();
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls, hasLength(1));
  });

  testWidgets('durante il salvataggio i chip dei giorni e il selettore sono spenti', (tester) async {
    final w = _wardrobe()..saveHold = Completer<void>();
    await _open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pump();
    expect(tester.widget<ChoiceChip>(_chip('Ieri')).onSelected, isNull);
    expect(tester.widget<ChoiceChip>(_chip('Oggi')).onSelected, isNull);
    expect(tester.widget<ActionChip>(_other()).onPressed, isNull);
    expect(tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, 'Sneaker')).onChanged, isNull);
    await tester.tap(_chip('Ieri'), warnIfMissed: false);
    await tester.pump();
    w.saveHold!.complete();
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls.single.$1, '2026-12-11');
    expect(w.wear['1'], {'2026-12-11'});
  });

  testWidgets('durante la lettura del giorno scelto non si può cambiare di nuovo né salvare', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    w.readHold = Completer<void>();
    await tester.tap(_chip('Ieri'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(_chip('Oggi')).onSelected, isNull);
    expect(tester.widget<FilledButton>(_save()).onPressed, isNull);
    w.readHold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ieri, 10/12'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_chip('Oggi')).onSelected, isNotNull);
  });

  testWidgets('schermata chiusa mentre il salvataggio è in corso: nessuna eccezione', (tester) async {
    final w = _wardrobe()..saveHold = Completer<void>();
    await _open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pump();
    // Si toglie l'intero albero: il salvataggio finisce dopo il dispose.
    await tester.pumpWidget(const SizedBox());
    w.saveHold!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('schermata chiusa mentre si rilegge il giorno: nessuna eccezione', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    w.readHold = Completer<void>();
    await tester.tap(_chip('Ieri'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    w.readHold!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('giorno scelto dal selettore, poi chip Oggi: si salva su oggi', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    await tester.tap(_other());
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(CalendarDatePicker), matching: find.text('3')));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('gio 03/12'), findsOneWidget);
    await tester.tap(_chip('Oggi'));
    await tester.pumpAndSettle();
    expect(find.text('Oggi, 11/12'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_chip('Oggi')).selected, isTrue);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls.single.$1, '2026-12-11');
  });

  testWidgets('annullare il selettore lascia il giorno com\'è', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    await tester.tap(_other());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Ieri, 10/12'), findsOneWidget);
    expect(w.setWornOnCalls, isEmpty);
  });

  testWidgets('un capo archiviato non compare e non viene toccato salvando un giorno passato', (tester) async {
    final w = _wardrobe(archived: true)..wear['3'] = {'2026-12-10'};
    await _open(tester, w);
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    expect(find.text('Cappotto vecchio'), findsNothing);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls.single.$3, isEmpty);
    expect(w.wear['3'], {'2026-12-10'});
  });

  testWidgets('errore di salvataggio su un giorno passato: resta il giorno, il retry riesce, l\'errore sparisce',
      (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    w.failWear = true;
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(find.text('Ieri, 10/12'), findsOneWidget);
    expect(_checked(tester, 'Sneaker'), isTrue);
    w.failWear = false;
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(w.wear['2'], {'2026-12-10'});
    expect(w.setWornOnCalls.map((c) => c.$1), ['2026-12-10', '2026-12-10']);
    expect(find.text('Segnato 1 capo per ieri'), findsOneWidget);
  });

  testWidgets('dopo un errore di salvataggio, cambiare giorno toglie il messaggio', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    w.failWear = true;
    await tester.tap(_save());
    await tester.pumpAndSettle();
    w.failWear = false;
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsNothing);
    expect(_checked(tester, 'Sneaker'), isFalse);
  });

  testWidgets('lettura del giorno fallita: si può tornare su Oggi senza Riprova', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    w.failWear = true;
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    expect(find.text('Riprova'), findsOneWidget);
    expect(tester.widget<FilledButton>(_save()).onPressed, isNull);
    w.failWear = false;
    await tester.tap(_chip('Oggi'));
    await tester.pumpAndSettle();
    expect(find.text('Riprova'), findsNothing);
    expect(find.text('Oggi, 11/12'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
  });

  testWidgets('29 febbraio: Ieri è il 28 e il limite di un anno è il 28 febbraio dell\'anno prima', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2028-02-28'};
    await _open(tester, w, clock: DateTime(2028, 2, 29, 8));
    expect(find.text('Oggi, 29/02'), findsOneWidget);
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    expect(find.text('Ieri, 28/02'), findsOneWidget);
    expect(_checked(tester, 'Maglione blu'), isTrue);
    await tester.tap(_other());
    await tester.pumpAndSettle();
    expect(tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker)).firstDate, DateTime(2027, 2, 28));
  });

  testWidgets('1 gennaio: Ieri è il 31 dicembre dell\'anno prima', (tester) async {
    final w = _wardrobe();
    await _open(tester, w, clock: DateTime(2027, 1, 1, 0, 5));
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    expect(find.text('Ieri, 31/12'), findsOneWidget);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls.single.$1, '2026-12-31');
  });

  testWidgets('semantica dei chip: Oggi risulta selezionato, Ieri no', (tester) async {
    final handle = tester.ensureSemantics();
    final w = _wardrobe();
    await _open(tester, w);
    expect(tester.getSemantics(_chip('Oggi')), containsSemantics(label: 'Oggi', isSelected: true, isButton: true));
    expect(tester.getSemantics(_chip('Ieri')), containsSemantics(label: 'Ieri', isSelected: false, isButton: true));
    expect(find.bySemanticsLabel('Altro giorno…'), findsOneWidget);
    handle.dispose();
  });

  for (final size in const [Size(320, 640), Size(320, 480)]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('schermo ${size.width.toInt()}x${size.height.toInt()}, testo ${(scale * 100).toInt()}%: niente overflow',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final w = _wardrobe();
        await _open(tester, w);
        await tester.tap(_chip('Ieri'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Salva'), findsOneWidget);
        expect(find.widgetWithText(ActionChip, 'Altro giorno…'), findsOneWidget);
      });
    }
  }
}
