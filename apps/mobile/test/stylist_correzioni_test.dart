// Correzioni dopo la revisione di «Mescola»: testi del giorno, annuncio per il lettore di schermo,
// capo vincolato sparito e rimescolamento che si azzera con meteo o capsula diversi.
import 'dart:math';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_capsules.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item _g(String id, String category, {String? lastWornAt}) => Item.fromJson({
  ...itemJson(id, category: category, name: 'Capo $id', warmth: 3),
  'colors': const <String>[],
  'lastWornAt': lastWornAt,
});

List<Item> _wide() => [
  _g('t1', 'top', lastWornAt: '2026-11-01'),
  _g('t2', 'top', lastWornAt: '2026-11-02'),
  _g('t3', 'top', lastWornAt: '2026-11-03'),
  _g('b1', 'bottom', lastWornAt: '2026-11-01'),
  _g('b2', 'bottom', lastWornAt: '2026-11-02'),
  _g('b3', 'bottom', lastWornAt: '2026-11-03'),
  _g('s1', 'shoes', lastWornAt: '2026-11-01'),
  _g('s2', 'shoes', lastWornAt: '2026-11-02'),
];

const _none = {SettingsRepository.weatherSourceKey: 'nessuna'};
const _first = 'Ti propongo questi capi, tra quelli che metti da più tempo.';

Future<MemoryWardrobe> _pump(
  WidgetTester tester,
  List<Item> items, {
  Map<String, String> settings = _none,
  MemoryCapsules Function(MemoryWardrobe)? capsules,
  String? planDay,
  String? requiredItemId,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final wardrobe = MemoryWardrobe(items);
  await tester.pumpWidget(
    WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(
          settings: MemorySettings(settings),
          looks: MemoryLooks(wardrobe),
          capsules: capsules?.call(wardrobe),
        ),
        child: MaterialApp(
          home: Scaffold(
            body: StylistScreen(
              onAddItems: () {},
              random: Random(7),
              planDay: planDay,
              requiredItemId: requiredItemId,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (planDay == null && requiredItemId == null) {
    await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
    await tester.pumpAndSettle();
  }
  return wardrobe;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// L'annuncio (zona live) dopo «Mescola», come lo legge TalkBack.
String _announcement(WidgetTester tester) => tester
    .widgetList<Semantics>(find.byType(Semantics))
    .where(
      (s) =>
          s.properties.liveRegion == true &&
          (s.properties.label ?? '').startsWith('Ti propongo'),
    )
    .map((s) => s.properties.label!)
    .single;

void main() {
  testWidgets(
    'pagina di un altro giorno: «del giorno» e non «di oggi», nel testo e nell\'avviso',
    (tester) async {
      await _pump(tester, _wide(), planDay: '2099-01-02');
      await _tap(tester, find.text('Mescola'));
      expect(
        find.text(
          'Ti propongo un\'altra combinazione con i capi adatti del giorno.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('di oggi'), findsNothing);
    },
  );

  testWidgets(
    'pagina di un altro giorno con una sola combinazione: l\'avviso dice «del giorno»',
    (tester) async {
      await _pump(tester, [
        _g('t1', 'top'),
        _g('b1', 'bottom'),
        _g('s1', 'shoes'),
      ], planDay: '2099-01-02');
      await _tap(tester, find.text('Mescola'));
      expect(
        find.text(
          'Con i capi adatti del giorno non ci sono altre combinazioni.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('la scheda di oggi continua a dire «di oggi»', (tester) async {
    await _pump(tester, _wide());
    await _tap(tester, find.text('Mescola'));
    expect(
      find.text(
        'Ti propongo un\'altra combinazione con i capi adatti di oggi.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'l\'annuncio per il lettore di schermo cambia a ogni «Mescola» e dice i capi',
    (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _wide());
      final seen = <String>{};
      for (var i = 0; i < 3; i++) {
        await _tap(tester, find.text('Mescola'));
        final label = _announcement(tester);
        expect(label, contains('Capo '));
        expect(seen.add(label), isTrue, reason: 'annuncio ripetuto: $label');
      }
      handle.dispose();
    },
  );

  testWidgets(
    'capo vincolato sparito: solo la sua spiegazione, non anche «ti mancano»',
    (tester) async {
      await _pump(tester, [_g('t1', 'top')], requiredItemId: 'sparito');
      expect(find.textContaining('ti mancano'), findsNothing);
    },
  );

  testWidgets('il rimescolamento si azzera quando cambia il meteo', (
    tester,
  ) async {
    await _pump(tester, _wide());
    await _tap(tester, find.text('Mescola'));
    expect(find.textContaining('un\'altra combinazione'), findsOneWidget);
    await _tap(tester, find.text('Imposta il meteo a mano'));
    await tester.enterText(find.byKey(const ValueKey('meteo-min')), '2');
    await tester.enterText(find.byKey(const ValueKey('meteo-max')), '8');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Usa per questa proposta'));
    expect(find.textContaining('un\'altra combinazione'), findsNothing);
    expect(find.text(_first), findsOneWidget);
  });

  testWidgets('il rimescolamento si azzera quando cambia la capsula', (
    tester,
  ) async {
    await _pump(
      tester,
      _wide(),
      capsules: (w) => MemoryCapsules(w)
        ..createCapsule(
          name: 'Ufficio',
          itemIds: const ['t1', 't2', 'b1', 'b2', 's1', 's2'],
        ),
    );
    await _tap(tester, find.text('Mescola'));
    expect(find.textContaining('un\'altra combinazione'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('capsula-scelta')));
    await _tap(tester, find.text('Ufficio'));
    expect(find.text('Capsula: Ufficio'), findsOneWidget);
    expect(find.textContaining('un\'altra combinazione'), findsNothing);
    expect(find.text(_first), findsOneWidget);
  });
}
