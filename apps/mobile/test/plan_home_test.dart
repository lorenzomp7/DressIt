// Il look in programma oggi nella scheda Armadio e «Confermo». Armadio, look e piani in memoria, dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

class _Setup {
  _Setup() {
    wardrobe = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
      Item.fromJson(itemJson('3', category: 'bottom', name: 'Jeans')),
    ]);
    looks = MemoryLooks(wardrobe);
    plans = MemoryPlans(looks, now: () => clock);
  }

  /// Orologio fisso: venerdì 11/12/2026 alle 09:00 (si può spostare nei test).
  DateTime clock = DateTime(2026, 12, 11, 9);

  late final MemoryWardrobe wardrobe;
  late final MemoryLooks looks;
  late final MemoryPlans plans;

  String get today => localDay(clock);

  Future<Look> look({List<String> items = const ['1', '2'], String title = 'Look da ufficio'}) =>
      looks.createLook(title: title, itemIds: items);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: looks, plans: plans),
        child: MaterialApp(home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => clock))),
      ),
    ));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('piano di oggi: titolo, capi e «Confermo»', (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);

    expect(find.text('In programma oggi: «Look da ufficio»'), findsOneWidget);
    expect(find.text('Maglione blu, Sneaker'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Confermo'), findsOneWidget);
    expect(find.text('Look di oggi confermato'), findsNothing);
  });

  testWidgets('un tocco su «Confermo»: una sola chiamata a setWornOn con i capi del look e nessuna rimozione',
      (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);

    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();

    expect(s.wardrobe.setWornOnCalls, hasLength(1));
    final (day, add, remove) = s.wardrobe.setWornOnCalls.single;
    expect(day, s.today);
    expect(add, {'1', '2'});
    expect(remove, isEmpty);
    expect(s.wardrobe.wear['1'], {s.today});
    expect(s.wardrobe.wear['2'], {s.today});
    expect(s.wardrobe.wear['3'], isNull);
    expect(find.text('Segnati 2 capi per oggi'), findsOneWidget);
    expect(find.text('Look di oggi confermato'), findsOneWidget);
    expect(find.text('Confermo'), findsNothing);
    expect(s.plans.stored[s.today]!.confirmed, isTrue);
  });

  testWidgets('il piano di domani non compare in home', (tester) async {
    final s = _Setup();
    await s.plans.planLook(dayAfter(s.clock, 1), (await s.look()).id);
    await s.pump(tester);

    expect(find.textContaining('In programma oggi'), findsNothing);
    expect(find.text('Confermo'), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
  });

  testWidgets('lettura dei piani non riuscita: il riquadro non c\'è e l\'armadio funziona', (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look()).id);
    s.plans.failReading = true;
    await s.pump(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('In programma oggi'), findsNothing);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);
  });

  testWidgets('conferma fallita dopo lo storico: messaggio, «Confermo» di nuovo attivo e riprovando niente doppioni',
      (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);

    s.plans.failConfirm = true;
    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();
    expect(find.text('Conferma non riuscita. Riprova.'), findsOneWidget);
    expect(find.text('Look di oggi confermato'), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confermo')).onPressed, isNotNull);

    s.plans.failConfirm = false;
    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();
    expect(find.text('Look di oggi confermato'), findsOneWidget);
    expect(s.wardrobe.wear['1'], {s.today});
    expect(s.wardrobe.wear['2'], {s.today});
    expect(s.wardrobe.setWornOnCalls, hasLength(2));
  });

  testWidgets('il look ha capi già segnati: restano, non se ne toglie nessuno', (tester) async {
    final s = _Setup();
    s.wardrobe.wear['3'] = {s.today};
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);

    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();
    expect(s.wardrobe.setWornOnCalls.single.$3, isEmpty);
    expect(s.wardrobe.wear['3'], {s.today});
  });

  testWidgets('un capo archiviato non si segna: solo gli altri, e il messaggio conta quelli scritti', (tester) async {
    final s = _Setup();
    s.wardrobe.items['1'] = Item.fromJson(itemJson('1', name: 'Maglione blu', status: itemStatusArchiviato));
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);

    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();

    expect(s.wardrobe.setWornOnCalls.single.$2, {'2'});
    expect(s.wardrobe.wear['1'], isNull);
    expect(s.wardrobe.wear['2'], {s.today});
    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
    expect(find.text('Look di oggi confermato'), findsOneWidget);
  });

  testWidgets('look con soli capi archiviati: «Confermo» disattivato con la spiegazione', (tester) async {
    final s = _Setup();
    s.wardrobe.items['1'] = Item.fromJson(itemJson('1', name: 'Maglione blu', status: itemStatusArchiviato));
    await s.plans.planLook(s.today, (await s.look(items: const ['1'])).id);
    await s.pump(tester);

    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confermo')).onPressed, isNull);
    expect(find.textContaining('non ha più capi'), findsOneWidget);
    expect(s.wardrobe.setWornOnCalls, isEmpty);
  });

  testWidgets('un capo del look già segnato oggi: il messaggio dice 1 capo, non 2', (tester) async {
    final s = _Setup();
    s.wardrobe.wear['1'] = {s.today};
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);

    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();

    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
    expect(find.text('Segnati 2 capi per oggi'), findsNothing);
    expect(s.wardrobe.wear['2'], {s.today});
  });

  testWidgets('piano già confermato altrove e nessun capo nuovo: nessun messaggio di capi segnati', (tester) async {
    final s = _Setup();
    final look = await s.look();
    await s.plans.planLook(s.today, look.id);
    await s.pump(tester);
    s.wardrobe.wear['1'] = {s.today};
    s.wardrobe.wear['2'] = {s.today};
    s.plans.stored[s.today] = (lookId: look.id, confirmed: true);

    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();

    expect(find.text('Look già confermato'), findsOneWidget);
    expect(find.textContaining('Segnat'), findsNothing);
    expect(find.text('Look di oggi confermato'), findsOneWidget);
  });

  testWidgets('la data cambia tra lettura e conferma: niente scritto e la scheda si rilegge', (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);
    expect(find.text('In programma oggi: «Look da ufficio»'), findsOneWidget);

    final planned = s.today;
    s.clock = DateTime(2026, 12, 12, 12);
    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();

    expect(s.wardrobe.setWornOnCalls, isEmpty);
    expect(s.plans.confirmCalls, 0);
    expect(s.plans.stored[planned]!.confirmed, isFalse);
    // Riletta con il giorno nuovo: il piano di ieri non è più «oggi».
    expect(find.textContaining('In programma oggi'), findsNothing);
    expect(find.text('Confermo'), findsNothing);
  });

  testWidgets('look senza più capi: «Confermo» disattivato con la spiegazione', (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look(items: const [], title: 'Look vuoto')).id);
    await s.pump(tester);

    expect(find.text('In programma oggi: «Look vuoto»'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confermo')).onPressed, isNull);
    expect(find.textContaining('non ha più capi'), findsOneWidget);
    expect(s.wardrobe.setWornOnCalls, isEmpty);
  });

  testWidgets('dopo «Confermo» e riapertura della scheda: niente «Confermo», una sola scrittura, un giorno per capo',
      (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);
    await tester.tap(find.text('Confermo'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await s.pump(tester);

    expect(find.text('Look di oggi confermato'), findsOneWidget);
    expect(find.text('Confermo'), findsNothing);
    expect(s.wardrobe.setWornOnCalls, hasLength(1));
    expect(s.wardrobe.wear['1'], {s.today});
    expect(s.wardrobe.wear['2'], {s.today});
  });

  Future<void> backToApp(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('ritorno nell\'app lo stesso giorno: l\'armadio non si rilegge; il giorno dopo sparisce il riquadro',
      (tester) async {
    final s = _Setup();
    await s.plans.planLook(s.today, (await s.look()).id);
    await s.pump(tester);
    final reads = s.wardrobe.listCalls;

    await backToApp(tester);
    expect(s.wardrobe.listCalls, reads);
    expect(find.text('In programma oggi: «Look da ufficio»'), findsOneWidget);

    s.clock = DateTime(2026, 12, 12, 8);
    await backToApp(tester);
    expect(s.wardrobe.listCalls, reads);
    expect(find.textContaining('In programma oggi'), findsNothing);
    expect(find.text('Confermo'), findsNothing);
  });
}
