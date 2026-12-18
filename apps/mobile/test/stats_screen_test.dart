// Schermata «Statistiche»: sezioni e numeri, vuoto, errore di lettura, voce nell'armadio, testo ingrandito.
import 'package:dressit/ai/ai_channel.dart';
import 'package:dressit/ai/garment_labeler.dart';
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stats.dart';
import 'package:dressit/storage/wardrobe_repository.dart' show AiFieldCorrection;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

Widget _screen(MemoryWardrobe w, {double? textScale}) => WardrobeScope.scope(
      w,
      child: MaterialApp(
        builder: textScale == null
            ? null
            : (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
        home: StatsScreen(now: () => _clock),
      ),
    );

MemoryWardrobe _wardrobe() => MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu', priceCents: 6000)),
      Item.fromJson({...itemJson('2', category: 'shoes', name: 'Sneaker'), 'colors': <String>[]}),
      Item.fromJson(itemJson('3', name: 'Felpa archiviata', status: itemStatusArchiviato)),
    ])
      ..wear['1'] = {'2026-12-10', '2026-12-01'}
      ..wear['3'] = {'2026-12-10'};

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  aiSectionTests();
  testWidgets('mostra le sezioni con i numeri e lascia fuori i capi archiviati', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(_wardrobe()));
    await tester.pumpAndSettle();

    expect(find.text('Statistiche'), findsOneWidget);
    expect(find.text('Usati negli ultimi 30 giorni: 1 di 2 (50%)'), findsOneWidget);
    expect(find.text('Più indossati'), findsOneWidget);
    expect(find.text('Meno indossati'), findsOneWidget);
    expect(find.text('Non indossati negli ultimi 90 giorni'), findsOneWidget);
    expect(find.text('Per categoria'), findsOneWidget);
    expect(find.text('Per colore'), findsOneWidget);
    expect(find.text('Costo per utilizzo'), findsOneWidget);

    expect(find.text('Indossato 2 volte'), findsNWidgets(2));
    expect(find.text('Mai indossato'), findsNWidgets(2));
    expect(find.text('Sopra: 1 (50%)'), findsOneWidget);
    expect(find.text('Scarpe: 1 (50%)'), findsOneWidget);
    expect(find.text('blu: 1 (50%)'), findsOneWidget);
    expect(find.text('Senza colore: 1 (50%)'), findsOneWidget);
    expect(find.textContaining('la somma può superare 100'), findsOneWidget);
    expect(find.text('Costo per utilizzo: 30,00 €'), findsOneWidget);
    expect(find.text('Felpa archiviata'), findsNothing);
    // Una barra per «usati di recente», due categorie e tre colori (blu, bianco, senza colore).
    expect(find.byType(LinearProgressIndicator), findsNWidgets(6));
  });

  testWidgets('«Non indossati» mostra l\'ultima volta di un capo fermo da tempo', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))])..wear['1'] = {'2026-03-05'};
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('Ultima volta 05/03/2026'), findsOneWidget);
    expect(find.text('Usati negli ultimi 30 giorni: 0 di 1 (0%)'), findsOneWidget);
  });

  testWidgets('senza capi attivi: una frase e nessuna sezione', (tester) async {
    await tester.pumpWidget(_screen(MemoryWardrobe()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Non ci sono ancora capi'), findsOneWidget);
    expect(find.text('Più indossati'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sezioni vuote: una frase al posto dell\'elenco', (tester) async {
    _tall(tester);
    final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('Nessun capo è stato ancora indossato.'), findsOneWidget);
    expect(find.textContaining('Serve almeno un capo con un prezzo'), findsOneWidget);
  });

  testWidgets('errore di lettura e «Riprova»', (tester) async {
    _tall(tester);
    final w = _wardrobe()..failList = true;
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('Non riesco a leggere l\'armadio.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    w.failList = false;
    await tester.tap(find.text('Riprova'));
    await tester.pump();
    expect(find.text('Non riesco a leggere l\'armadio.'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Usati negli ultimi 30 giorni: 1 di 2 (50%)'), findsOneWidget);
  });

  group('voce nell\'armadio', () {
    Future<void> openHome(WidgetTester tester, MemoryWardrobe w) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(DressItApp(wardrobe: w, services: fakeServices()));
      await tester.pumpAndSettle();
    }

    testWidgets('armadio vuoto o solo archiviati: nessun pulsante', (tester) async {
      await openHome(tester, MemoryWardrobe());
      expect(find.byTooltip('Statistiche'), findsNothing);
    });

    testWidgets('solo capi archiviati: nessun pulsante', (tester) async {
      await openHome(tester, MemoryWardrobe([Item.fromJson(itemJson('3', status: itemStatusArchiviato))]));
      expect(find.byTooltip('Statistiche'), findsNothing);
    });

    testWidgets('con capi attivi il pulsante apre la pagina', (tester) async {
      await openHome(tester, _wardrobe());
      expect(find.byTooltip('Statistiche'), findsOneWidget);
      await tester.tap(find.byTooltip('Statistiche'));
      await tester.pumpAndSettle();
      expect(find.byType(StatsScreen), findsOneWidget);
      expect(find.text('Più indossati'), findsOneWidget);
    });

    testWidgets('320 px con testo 2x: la home non va in overflow e il pulsante apre la pagina', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(DressItApp(wardrobe: _wardrobe(), services: fakeServices()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Statistiche'));
      await tester.pumpAndSettle();
      expect(find.byType(StatsScreen), findsOneWidget);
    });
  });

  testWidgets('320 px con testo 2x: nessun overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione di lana molto lungo con nome lunghissimo', priceCents: 6000)),
      Item.fromJson(itemJson('2', name: 'Sneaker', category: 'shoes')),
    ])
      ..wear['1'] = {'2026-12-10'};
    await tester.pumpWidget(_screen(w, textScale: 2.0));
    await tester.pumpAndSettle();
    expect(find.text('Statistiche'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

// Sezione «Proposte dalla foto»: sola lettura, nascosta senza proposte dell'AI.
void aiSectionTests() {
  Item jeans(String id, {String category = 'bottom'}) =>
      Item.fromJson({...itemJson(id, name: 'Jeans $id'), 'category': category, 'subcategory': 'jeans', 'colors': ['denim']});

  testWidgets('nascosta se nessun capo ha una proposta dalla foto', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(_wardrobe()));
    await tester.pumpAndSettle();
    expect(find.text('Proposte dalla foto'), findsNothing);
    expect(find.textContaining('corretta'), findsNothing);
  });

  testWidgets('con 4 proposte e una categoria corretta: «corretta 1 volta su 4 (25%)»', (tester) async {
    _tall(tester);
    final suggestion = suggestFromLabels(const [ImageLabel('Jeans', 0.9)], dominantColor: 0xFF4F6D8F);
    final w = MemoryWardrobe();
    for (final id in ['a', 'b', 'c', 'd']) {
      await w.saveItem(jeans(id), suggestion: suggestion);
    }
    await w.saveItem(jeans('b', category: 'top'));
    await tester.pumpWidget(_screen(w));
    await tester.pumpAndSettle();
    expect(find.text('Proposte dalla foto'), findsOneWidget);
    expect(find.text('Categoria: corretta 1 volta su 4 (25%)'), findsOneWidget);
    expect(find.text('Tipo: corretta 0 volte su 4 (0%)'), findsOneWidget);
    expect(find.text('Colore: corretta 0 volte su 4 (0%)'), findsOneWidget);
  });

  testWidgets('se le correzioni non si leggono le statistiche si vedono lo stesso', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_screen(_ThrowingAi(_wardrobe())));
    await tester.pumpAndSettle();
    expect(find.text('Più indossati'), findsOneWidget);
    expect(find.text('Proposte dalla foto'), findsNothing);
  });
}

class _ThrowingAi extends MemoryWardrobe {
  _ThrowingAi(MemoryWardrobe base) : super(base.items.values);
  @override
  Future<List<AiFieldCorrection>> aiCorrections() async => throw StateError('no');
}
