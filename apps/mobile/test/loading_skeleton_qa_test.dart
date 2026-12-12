// QA del Punto 52: sagome su schermi stretti, ritorno alla sagoma dopo «Riprova», errore senza sagoma.
// Dati sintetici; la lettura lenta si simula con i gate dei repository in memoria.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stats.dart';
import 'package:dressit/screens/week_plan.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/widgets/loading_skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_wardrobe.dart';
import 'skeleton_list.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

const _all = allSkeletons;

/// Sagome che non scorrono da sole: nell'app stanno dentro una lista.
const _inList = {'Caricamento dei look', 'Caricamento proposta'};

void main() {
  for (final (label, skeleton) in _all) {
    for (final size in const [Size(240, 480), Size(320, 568)]) {
      testWidgets('$label: nessun overflow su ${size.width.toInt()}x${size.height.toInt()} con testo grande',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          // Le sagome «dentro una lista» stanno in uno scroll, le altre direttamente nel corpo.
          home: Scaffold(body: _inList.contains(label) ? SingleChildScrollView(child: skeleton) : skeleton),
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel(label), findsOneWidget);
      });
    }

    testWidgets('$label: tema scuro senza eccezioni e una sola etichetta', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(colorScheme: const ColorScheme.dark()),
        home: Scaffold(body: _inList.contains(label) ? SingleChildScrollView(child: skeleton) : skeleton),
      ));
      await tester.pump();
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('chiudere una sagoma che pulsa non lascia animazioni né eccezioni', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: StatsLoadingSkeleton())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  Widget scoped(MemoryWardrobe w, Widget screen, {MemoryLooks? looks, MemoryPlans? plans}) {
    final l = looks ?? MemoryLooks(w);
    return WardrobeScope.scope(
      w,
      child: ServicesScope(
        services: fakeServices(looks: l, plans: plans ?? MemoryPlans(l, now: () => _clock)),
        child: MaterialApp(home: screen),
      ),
    );
  }

  testWidgets('stats: dopo l\'errore e «Riprova» torna la sagoma, poi il contenuto', (tester) async {
    final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    final first = w.listGate = Completer<void>();
    w.failList = true;
    await tester.pumpWidget(scoped(w, StatsScreen(now: () => _clock)));
    await tester.pump();
    expect(find.bySemanticsLabel('Caricamento statistiche'), findsOneWidget);

    first.complete();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Caricamento statistiche'), findsNothing);
    expect(find.text('Non riesco a leggere l\'armadio.'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'nessuna sagoma che pulsa dietro l\'errore');

    final second = w.listGate = Completer<void>();
    w.failList = false;
    await tester.tap(find.text('Riprova'));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Caricamento statistiche'), findsOneWidget);
    expect(find.text('Non riesco a leggere l\'armadio.'), findsNothing);

    second.complete();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Caricamento statistiche'), findsNothing);
    expect(find.text('Più indossati'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settimana: lettura fallita -> errore senza sagoma; Riprova -> sagoma -> contenuto', (tester) async {
    final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    final looks = MemoryLooks(w);
    final plans = MemoryPlans(looks, now: () => _clock);
    final first = plans.gate = Completer<void>();
    plans.failReading = true;
    await tester.pumpWidget(scoped(w, WeekPlanScreen(now: () => _clock), looks: looks, plans: plans));
    await tester.pump();
    expect(find.bySemanticsLabel('Caricamento settimana'), findsOneWidget);

    first.complete();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Caricamento settimana'), findsNothing);
    expect(find.text('Impossibile leggere la pianificazione.'), findsOneWidget);

    final second = plans.gate = Completer<void>();
    plans.failReading = false;
    await tester.tap(find.text('Riprova'));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Caricamento settimana'), findsOneWidget);

    second.complete();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Caricamento settimana'), findsNothing);
    expect(find.text('Oggi, ven 11/12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('oggi ho indossato: lettura fallita -> nessuna sagoma ferma né rotellina a schermo intero',
      (tester) async {
    final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    final gate = w.listGate = Completer<void>();
    w.failList = true;
    await tester.pumpWidget(scoped(w, WornTodayScreen(now: () => _clock)));
    await tester.pump();
    expect(find.bySemanticsLabel('Caricamento capi'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Caricamento capi'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('schermo da 320 px: stats in caricamento non va in overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = MemoryWardrobe([Item.fromJson(itemJson('1'))]);
    w.listGate = Completer<void>();
    await tester.pumpWidget(scoped(w, StatsScreen(now: () => _clock)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('Caricamento statistiche'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
