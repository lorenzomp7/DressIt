// Etichetta di utilizzo sulla card dell'armadio (funzione pura). Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/wardrobe_filter.dart';
import 'package:dressit/wear_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final _now = DateTime(2026, 12, 11, 9, 30);

Item _item({String? last, int wears = 1, String? status}) =>
    Item.fromJson({...itemJson('1', status: status), 'lastWornAt': last, 'wearCount': wears});

void main() {
  test('mai indossato: wearCount 0, anche con lastWornAt valorizzato', () {
    expect(wardrobeUsageBadge(_item(wears: 0), _now), 'Mai indossato');
    expect(wardrobeUsageBadge(_item(last: '2026-12-10', wears: 0), _now), 'Mai indossato');
  });

  test('«Non indossato da 60 giorni» a oggi−60, nulla a oggi−59', () {
    expect(wardrobeUsageBadge(_item(last: dayAfter(_now, -60)), _now), 'Non indossato da 60 giorni');
    expect(wardrobeUsageBadge(_item(last: dayAfter(_now, -59)), _now), isNull);
  });

  test('letterale anche oltre i 60 giorni', () {
    expect(wardrobeUsageBadge(_item(last: dayAfter(_now, -300)), _now), 'Non indossato da 60 giorni');
  });

  test('archiviato: nessuna etichetta', () {
    expect(wardrobeUsageBadge(_item(wears: 0, status: itemStatusArchiviato), _now), isNull);
    expect(wardrobeUsageBadge(_item(last: '2026-01-01', status: itemStatusArchiviato), _now), isNull);
  });

  test('malformato o futuro: nessuna etichetta', () {
    expect(wardrobeUsageBadge(_item(last: 'ieri'), _now), isNull);
    expect(wardrobeUsageBadge(_item(last: '2027-01-01'), _now), isNull);
  });

  group('card della griglia', () {
    const label = ValueKey('utilizzo-griglia');

    MemoryWardrobe wardrobe() => MemoryWardrobe([
          Item.fromJson({...itemJson('1', name: 'Mai messo'), 'wearCount': 0}),
          Item.fromJson({
            ...itemJson('2', name: 'Fermo da tempo'),
            'lastWornAt': dayAfter(_now, -70),
            'wearCount': 2,
          }),
          Item.fromJson({...itemJson('3', name: 'Messo ieri'), 'lastWornAt': dayAfter(_now, -1), 'wearCount': 1}),
        ]);

    Future<void> open(WidgetTester tester, MemoryWardrobe w, {Size size = const Size(800, 1600), double scale = 1}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(WardrobeScope.scope(
        w,
        child: ServicesScope(
          services: fakeServices(),
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => _now)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    String? noteOf(WidgetTester tester, String name) {
      final card = find.ancestor(of: find.text(name), matching: find.byType(Card)).first;
      final texts = find.descendant(of: card, matching: find.byKey(label));
      return texts.evaluate().isEmpty ? null : tester.widget<Text>(texts).data;
    }

    testWidgets('etichette giuste su tre capi', (tester) async {
      await open(tester, wardrobe());
      expect(noteOf(tester, 'Mai messo'), 'Mai indossato');
      expect(noteOf(tester, 'Fermo da tempo'), 'Non indossato da 60 giorni');
      expect(noteOf(tester, 'Messo ieri'), isNull);
    });

    testWidgets('320 px con testo al 200%: nessun overflow', (tester) async {
      await open(tester, wardrobe(), size: const Size(320, 640), scale: 2);
      expect(tester.takeException(), isNull);
      expect(find.byKey(label), findsWidgets);
    });

    testWidgets('l\'etichetta è letta da TalkBack insieme alla card', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, wardrobe());
      final card = find.ancestor(of: find.text('Fermo da tempo'), matching: find.byType(Card)).first;
      final node = tester.getSemantics(find.descendant(of: card, matching: find.byKey(label)));
      expect(node.label, contains('Non indossato da 60 giorni'));
      expect(node.label, contains('Fermo da tempo'));
      handle.dispose();
    });
  });
}
