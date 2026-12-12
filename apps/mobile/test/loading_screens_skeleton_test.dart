// Le schermate che leggono dal telefono mostrano una sagoma (non una rotellina) finché la lettura è in corso.
// Dati sintetici; la lettura lenta si simula con i gate dei repository in memoria.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/looks.dart';
import 'package:dressit/screens/stats.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/screens/week_plan.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_plans.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

typedef _Built = ({Widget screen, Completer<void> gate, Finder content});

class _Case {
  const _Case(this.name, this.label, this.build);

  final String name;
  final String label;
  final Future<_Built> Function(MemoryWardrobe wardrobe, MemoryLooks looks, MemoryPlans plans) build;
}

final _cases = <_Case>[
  _Case('stats', 'Caricamento statistiche', (w, looks, plans) async {
    final gate = w.listGate = Completer<void>();
    return (screen: StatsScreen(now: () => _clock), gate: gate, content: find.text('Più indossati'));
  }),
  _Case('worn_today', 'Caricamento capi', (w, looks, plans) async {
    final gate = w.listGate = Completer<void>();
    return (screen: WornTodayScreen(now: () => _clock), gate: gate, content: find.text('Maglione blu'));
  }),
  _Case('item', 'Caricamento capo', (w, looks, plans) async {
    final gate = w.getGate = Completer<void>();
    return (screen: const ItemScreen(itemId: '1'), gate: gate, content: find.text('Elimina'));
  }),
  _Case('week_plan', 'Caricamento settimana', (w, looks, plans) async {
    final gate = plans.gate = Completer<void>();
    return (screen: WeekPlanScreen(now: () => _clock), gate: gate, content: find.text('Oggi, ven 11/12'));
  }),
  _Case('looks', 'Caricamento dei look', (w, looks, plans) async {
    await looks.createLook(title: 'Look da ufficio', itemIds: ['1']);
    final gate = looks.listGate = Completer<void>();
    return (screen: const Scaffold(body: LooksScreen()), gate: gate, content: find.text('Look da ufficio'));
  }),
  _Case('look', 'Caricamento del look', (w, looks, plans) async {
    final look = await looks.createLook(title: 'Look da ufficio', itemIds: ['1']);
    final gate = looks.getGate = Completer<void>();
    return (screen: LookScreen(lookId: look.id), gate: gate, content: find.text('Look da ufficio'));
  }),
  _Case('stylist', 'Caricamento proposta', (w, looks, plans) async {
    final gate = w.listGate = Completer<void>();
    return (screen: Scaffold(body: StylistScreen(onAddItems: () {})), gate: gate, content: find.text('Meteo'));
  }),
];

Future<_Built> _pump(WidgetTester tester, _Case c, {bool reduceMotion = false}) async {
  tester.view.physicalSize = const Size(800, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final wardrobe = MemoryWardrobe([
    Item.fromJson(itemJson('1', name: 'Maglione blu')),
    Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
  ]);
  final looks = MemoryLooks(wardrobe);
  final plans = MemoryPlans(looks, now: () => _clock);
  final built = await c.build(wardrobe, looks, plans);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(
        looks: looks,
        plans: plans,
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'nessuna'}),
      ),
      child: MaterialApp(
        builder: reduceMotion
            ? (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(disableAnimations: true),
                  child: child!,
                )
            : null,
        home: built.screen,
      ),
    ),
  ));
  await tester.pump();
  await tester.pump();
  return built;
}

void main() {
  for (final c in _cases) {
    group(c.name, () {
      testWidgets('durante la lettura: sagoma annunciata una volta, nessuna rotellina; poi il contenuto',
          (tester) async {
        final built = await _pump(tester, c);

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.bySemanticsLabel(c.label), findsOneWidget);
        expect(built.content, findsNothing);
        expect(tester.binding.hasScheduledFrame, isTrue, reason: 'la sagoma pulsa');

        built.gate.complete();
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel(c.label), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(built.content, findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('con «riduci animazioni» la sagoma resta ferma', (tester) async {
        final built = await _pump(tester, c, reduceMotion: true);

        expect(find.bySemanticsLabel(c.label), findsOneWidget);
        expect(tester.binding.hasScheduledFrame, isFalse);
        // Con il gate ancora chiuso non c'è niente da aspettare: nessuna animazione in corso.
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(c.label), findsOneWidget);

        built.gate.complete();
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(c.label), findsNothing);
        expect(built.content, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
