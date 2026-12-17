// «Oggi ho indossato» su un giorno passato: Oggi, Ieri, «Altro giorno…», mai il futuro, fino a 1 anno indietro.
// Armadio in memoria, orologio fisso, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/stylist/weather.dart';
import 'package:dressit/today_weather.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

const _rainy = WeatherSummary(
  temperatureC: 9,
  feelsLikeC: 8,
  minC: 5,
  maxC: 11,
  precipitationProbability: 70,
);

MemoryWardrobe _wardrobe() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);

Future<void> _open(WidgetTester tester, MemoryWardrobe w,
    {DateTime Function()? now, TodayWeather? todayWeather}) async {
  await tester.pumpWidget(WardrobeScope.scope(
    w,
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => WornTodayScreen(now: now ?? () => _clock, todayWeather: todayWeather))),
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

Future<void> _tapChip(WidgetTester tester, String label) async {
  await tester.tap(_chip(label));
  await tester.pumpAndSettle();
}

/// Apre il selettore di «Altro giorno…» e sceglie il giorno [day] del mese mostrato.
Future<void> _pickDay(WidgetTester tester, String day) async {
  await tester.tap(_other());
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byType(CalendarDatePicker), matching: find.text(day)));
  await tester.pump();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Future<void> _selectAndSave(WidgetTester tester, String name) async {
  await tester.tap(find.text(name));
  await tester.pump();
  await tester.tap(_save());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('all\'apertura è scelto «Oggi»: titolo con la data di oggi e il salvataggio va su oggi', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    expect(find.text('Oggi, 11/12'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_chip('Oggi')).selected, isTrue);
    expect(tester.widget<ChoiceChip>(_chip('Ieri')).selected, isFalse);
    expect(find.text('Spunta i capi che hai indossato oggi.'), findsOneWidget);

    await _selectAndSave(tester, 'Maglione blu');
    expect(w.setWornOnCalls.single.$1, '2026-12-11');
    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
  });

  testWidgets('Ieri: titolo, capi già segnati spuntati, Salva registra ieri e lo dice', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10'};
    await _open(tester, w);
    expect(_checked(tester, 'Maglione blu'), isFalse);

    await _tapChip(tester, 'Ieri');
    expect(find.text('Ieri, 10/12'), findsOneWidget);
    expect(find.text('Spunta i capi che hai indossato ieri.'), findsOneWidget);
    expect(_checked(tester, 'Maglione blu'), isTrue);
    expect(_checked(tester, 'Sneaker'), isFalse);

    await _selectAndSave(tester, 'Sneaker');
    expect(w.setWornOnCalls.single.$1, '2026-12-10');
    expect(w.setWornOnCalls.single.$2, {'2'});
    expect(w.wear['2'], {'2026-12-10'});
    expect(find.text('Segnato 1 capo per ieri'), findsOneWidget);
  });

  testWidgets('«Altro giorno…»: il giorno scelto dà titolo, intestazione e salvataggio', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    await _pickDay(tester, '1');
    expect(find.text('mar 01/12'), findsOneWidget);
    expect(find.text('Spunta i capi che hai indossato il mar 01/12.'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_chip('Oggi')).selected, isFalse);
    expect(tester.widget<ChoiceChip>(_chip('Ieri')).selected, isFalse);

    await _selectAndSave(tester, 'Maglione blu');
    expect(w.setWornOnCalls.single.$1, '2026-12-01');
    expect(find.text('Segnato 1 capo per mar 01/12'), findsOneWidget);
  });

  testWidgets('il futuro non si sceglie: l\'ultimo giorno del selettore è quello di apertura', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    expect(find.text('Domani'), findsNothing);

    await tester.tap(_other());
    await tester.pumpAndSettle();
    final picker = tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
    expect(picker.lastDate, DateTime(2026, 12, 11));
    expect(picker.firstDate, DateTime(2025, 12, 11));

    // Il 12 è disattivato: toccarlo non cambia la scelta e OK riporta sul giorno già scelto.
    await tester.tap(find.descendant(of: find.byType(CalendarDatePicker), matching: find.text('12')),
        warnIfMissed: false);
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Oggi, 11/12'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_chip('Oggi')).selected, isTrue);
  });

  testWidgets('un giorno già segnato: capo spuntato, Salva spento; togliendo la spunta si aggiorna', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10'};
    await _open(tester, w);
    await _tapChip(tester, 'Ieri');
    expect(_checked(tester, 'Maglione blu'), isTrue);
    expect(tester.widget<FilledButton>(_save()).onPressed, isNull);

    await _selectAndSave(tester, 'Maglione blu');
    expect(w.setWornOnCalls.single.$1, '2026-12-10');
    expect(w.setWornOnCalls.single.$3, {'1'});
    expect(w.wear['1'], isEmpty);
    expect(find.text('Segnature di ieri aggiornate'), findsOneWidget);
  });

  testWidgets('cambiando giorno con spunte non salvate non si scrive nulla e si riparte dal salvato', (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10'};
    await _open(tester, w);
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    expect(_checked(tester, 'Sneaker'), isTrue);

    await _tapChip(tester, 'Ieri');
    expect(w.setWornOnCalls, isEmpty);
    expect(_checked(tester, 'Sneaker'), isFalse);
    expect(_checked(tester, 'Maglione blu'), isTrue);
    expect(tester.widget<FilledButton>(_save()).onPressed, isNull);

    await _tapChip(tester, 'Oggi');
    expect(_checked(tester, 'Sneaker'), isFalse);
    expect(_checked(tester, 'Maglione blu'), isFalse);
    expect(w.setWornOnCalls, isEmpty);
  });

  group('meteo', () {
    testWidgets('un giorno di 2 o più giorni fa non salva il meteo di oggi', (tester) async {
      final w = _wardrobe();
      final today = TodayWeather()..publish(_rainy, _clock);
      await _open(tester, w, todayWeather: today);
      await _pickDay(tester, '1');
      await _selectAndSave(tester, 'Maglione blu');
      expect(w.setWornOnWeather.single, isNull);
      expect(w.dayWeather, isEmpty);
    });

    testWidgets('ieri con il meteo letto ieri: si salva', (tester) async {
      final w = _wardrobe();
      final yesterday = TodayWeather()..publish(_rainy, DateTime(2026, 12, 10, 18));
      await _open(tester, w, todayWeather: yesterday);
      await _tapChip(tester, 'Ieri');
      await _selectAndSave(tester, 'Maglione blu');
      expect(w.setWornOnWeather.single, const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true));
      expect(w.dayWeather['2026-12-10'], const WearWeather(feelsLikeC: 8, minC: 5, maxC: 11, rain: true));
    });

    testWidgets('ieri con il meteo letto oggi: non si salva', (tester) async {
      final w = _wardrobe();
      final today = TodayWeather()..publish(_rainy, _clock);
      await _open(tester, w, todayWeather: today);
      await _tapChip(tester, 'Ieri');
      await _selectAndSave(tester, 'Maglione blu');
      expect(w.setWornOnWeather.single, isNull);
      expect(w.wear['1'], {'2026-12-10'});
    });
  });

  testWidgets('aperta alle 23:59 resta sul giorno di apertura anche dopo mezzanotte', (tester) async {
    var clock = DateTime(2026, 12, 11, 23, 59);
    final w = _wardrobe();
    await _open(tester, w, now: () => clock);
    clock = DateTime(2026, 12, 12, 0, 1);

    await _tapChip(tester, 'Ieri');
    expect(find.text('Ieri, 10/12'), findsOneWidget);
    await _tapChip(tester, 'Oggi');
    expect(find.text('Oggi, 11/12'), findsOneWidget);
    await _selectAndSave(tester, 'Maglione blu');
    expect(w.setWornOnCalls.single.$1, '2026-12-11');
  });

  testWidgets('a cavallo del cambio d\'ora «Ieri» è il giorno di calendario prima', (tester) async {
    final w = _wardrobe();
    await _open(tester, w, now: () => DateTime(2026, 3, 30, 0, 30));
    await _tapChip(tester, 'Ieri');
    expect(find.text('Ieri, 29/03'), findsOneWidget);
    await _selectAndSave(tester, 'Maglione blu');
    expect(w.setWornOnCalls.single.$1, '2026-03-29');
  });

  testWidgets('un capo eliminato nel frattempo: niente aggiunti, nessun messaggio, la schermata si chiude',
      (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    await _tapChip(tester, 'Ieri');
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    await w.deleteItem('1');
    await tester.tap(_save());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(WornTodayScreen), findsNothing);
    expect(w.wear.containsKey('1'), isFalse);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('lettura dello storico che fallisce al cambio giorno: messaggio e «Riprova» sul giorno scelto',
      (tester) async {
    final w = _wardrobe()..wear['1'] = {'2026-12-10'};
    await _open(tester, w);
    w.failWear = true;
    await tester.tap(_chip('Ieri'));
    await tester.pumpAndSettle();
    expect(find.text('Non riesco a leggere l\'armadio.'), findsOneWidget);
    expect(find.text('Riprova'), findsOneWidget);
    expect(w.setWornOnCalls, isEmpty);

    w.failWear = false;
    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(find.text('Non riesco a leggere l\'armadio.'), findsNothing);
    expect(find.text('Ieri, 10/12'), findsOneWidget);
    expect(_checked(tester, 'Maglione blu'), isTrue);
  });

  testWidgets('fino a 1 anno indietro: l\'ultimo giorno è scegliibile, uno prima non c\'è', (tester) async {
    final w = _wardrobe();
    await _open(tester, w);
    await tester.tap(_other());
    await tester.pumpAndSettle();
    final picker = tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
    expect(picker.firstDate, DateTime(2025, 12, 11));
    // Si torna di 12 mesi, fino a dicembre 2025: il 10 è disattivato, l'11 si può scegliere.
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.descendant(of: find.byType(CalendarDatePicker), matching: find.text('10')),
        warnIfMissed: false);
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(CalendarDatePicker), matching: find.text('11')));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('gio 11/12'), findsOneWidget);
    await _selectAndSave(tester, 'Maglione blu');
    expect(w.setWornOnCalls.single.$1, '2025-12-11');
  });
}
