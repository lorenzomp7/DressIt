// QA del riordino e di «Quanto lo ami»: confini di calendario, schermi stretti con testo grande,
// ultima scheda. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/screens/wardrobe.dart';
import 'package:dressit/screens/wardrobe_review.dart';
import 'package:dressit/wardrobe_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item _i(String id, {String? lastWornAt, String? createdAt, String? storedUntil, int? love}) => Item.fromJson(
    itemJson(id, name: 'Capo $id', lastWornAt: lastWornAt, createdAt: createdAt, storedUntil: storedUntil, love: love));

void _size(WidgetTester tester, double w, double h) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _scaled(Widget home, double scale) => MaterialApp(
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: home,
    );

void main() {
  group('calendario', () {
    test('reviewCandidates: 90 giorni a cavallo dell\'anno bisesto', () {
      // 1 marzo 2028; 90 giorni prima = 2 dicembre 2027 (febbraio 2028 ha 29 giorni).
      final now = DateTime(2028, 3, 1, 8);
      final items = [_i('a', lastWornAt: '2027-12-03'), _i('b', lastWornAt: '2027-12-02')];
      expect(reviewCandidates(items, now).map((i) => i.id), ['b']);
    });

    test('reviewCandidates: mai indossato, aggiunto 89 o 90 giorni fa', () {
      final now = DateTime(2026, 12, 13, 10);
      final items = [
        _i('89', createdAt: DateTime(2026, 9, 15, 12).toUtc().toIso8601String()),
        _i('90', createdAt: DateTime(2026, 9, 14, 12).toUtc().toIso8601String()),
      ];
      expect(reviewCandidates(items, now).map((i) => i.id), ['90']);
    });

    test('reviewDue: 29 giorni no, 30 sì, anche attraverso febbraio e l\'anno', () {
      expect(reviewDue('2027-01-31', DateTime(2027, 3, 1)), isFalse); // +30 = 2 marzo
      expect(reviewDue('2027-01-31', DateTime(2027, 3, 2)), isTrue);
      expect(reviewDue('2028-01-31', DateTime(2028, 2, 29)), isFalse); // bisesto: +30 = 1 marzo
      expect(reviewDue('2028-01-31', DateTime(2028, 3, 1)), isTrue);
      expect(reviewDue('2026-12-15', DateTime(2027, 1, 13)), isFalse);
      expect(reviewDue('2026-12-15', DateTime(2027, 1, 14)), isTrue);
    });

    test('reviewDue: ora del giorno e valori strani', () {
      expect(reviewDue('2026-11-13', DateTime(2026, 12, 13, 0, 0, 1)), isTrue);
      expect(reviewDue('2026-11-13', DateTime(2026, 12, 12, 23, 59, 59)), isFalse);
      expect(reviewDue('', DateTime(2026, 12, 13)), isTrue);
      expect(reviewDue('2026-02-30', DateTime(2026, 12, 13)), isTrue);
      expect(reviewDue('2026-13-01', DateTime(2026, 12, 13)), isTrue);
      expect(reviewDue('2026-12-13x', DateTime(2026, 12, 13)), isTrue);
    });

    test('storageUntil: cambio d\'anno, bisestile, fine mese', () {
      expect(storageUntil(DateTime(2026, 12, 31), 1), '2027-01-31');
      expect(storageUntil(DateTime(2026, 11, 30), 3), '2027-02-28');
      expect(storageUntil(DateTime(2027, 8, 31), 6), '2028-02-29');
      expect(storageUntil(DateTime(2026, 8, 31), 6), '2027-02-28');
      expect(storageUntil(DateTime(2026, 12, 13, 23, 59), 6), '2027-06-13');
      expect(storageUntil(DateTime(2026, 8, 31), 1), '2026-09-30');
    });

    test('un capo messo in magazzino oggi per 1 mese resta fuori fino alla data e rientra il giorno dopo', () {
      final now = DateTime(2026, 12, 31, 22);
      final until = storageUntil(now, 1);
      final item = _i('a', lastWornAt: '2026-01-01').withStoredUntil(until);
      expect(item.storedOn(until), isTrue);
      expect(item.storedOn('2027-02-01'), isFalse);
      expect(reviewCandidates([item], DateTime(2027, 1, 31)), isEmpty);
      expect(reviewCandidates([item], DateTime(2027, 2, 1)).map((i) => i.id), ['a']);
    });
  });

  group('schermi stretti e testo grande', () {
    testWidgets('scheda del riordino in home a 320 px e testo 2x: nessun overflow, pulsanti raggiungibili',
        (tester) async {
      _size(tester, 320, 1200);
      final w = MemoryWardrobe([_i('1', lastWornAt: '2026-01-10')]);
      await tester.pumpWidget(WardrobeScope.scope(
        w,
        child: ServicesScope(
          services: fakeServices(settings: MemorySettings()),
          child: _scaled(Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => DateTime(2026, 12, 13, 10))), 2),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Inizia'), findsOneWidget);
      expect(find.text('Non ora'), findsOneWidget);
    });

    testWidgets('«Quanto lo ami» e la riga del magazzino a 320 px e testo 2x: nessun overflow', (tester) async {
      _size(tester, 320, 4000);
      final w = MemoryWardrobe([_i('1', storedUntil: '2026-12-20', love: 3)]);
      await tester.pumpWidget(WardrobeScope.scope(
        w,
        child: _scaled(ItemScreen(itemId: '1', now: () => DateTime(2026, 12, 11, 9)), 2),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('quanto-lo-ami')), findsOneWidget);
      expect(find.byKey(const ValueKey('in-magazzino')), findsOneWidget);
    });

    testWidgets('«Quanto lo ami»: ogni segmento è alto almeno 48 e ha una descrizione per TalkBack', (tester) async {
      _size(tester, 360, 3600);
      final w = MemoryWardrobe([_i('1')]);
      await tester.pumpWidget(
          WardrobeScope.scope(w, child: MaterialApp(home: ItemScreen(itemId: '1', now: () => DateTime(2026, 12, 11)))));
      await tester.pumpAndSettle();
      for (final label in ['—', '1', '2', '3']) {
        final seg = find.descendant(of: find.byKey(const ValueKey('quanto-lo-ami')), matching: find.text(label));
        expect(seg, findsOneWidget, reason: label);
      }
      expect(tester.getSize(find.byKey(const ValueKey('quanto-lo-ami'))).height, greaterThanOrEqualTo(48));
      expect(find.byTooltip('Lo amo molto'), findsOneWidget);
      expect(find.byTooltip('Nessun valore'), findsOneWidget);
    });
  });

  group('riordino: ultima scheda', () {
    testWidgets('«Tienilo» e «In magazzino» sull\'ultima scheda non vanno oltre e «Fatto» chiude', (tester) async {
      _size(tester, 360, 2400);
      final item = _i('1', lastWornAt: '2026-01-10');
      final w = MemoryWardrobe([item]);
      await tester.pumpWidget(WardrobeScope.scope(
        w,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
                    builder: (_) => WardrobeReviewScreen(items: [item], now: () => DateTime(2026, 12, 13, 10)))),
                child: const Text('apri'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();
      expect(find.text('Capo 1 di 1'), findsOneWidget);
      await tester.tap(find.text('Tienilo'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Lo tieni nell\'armadio'), findsOneWidget);
      expect(w.items['1']!.storedUntil, isNull);
      expect(w.items['1']!.status, itemStatusDisponibile);
      await tester.tap(find.text('Fatto'));
      await tester.pumpAndSettle();
      expect(find.text('apri'), findsOneWidget);
    });
  });
}
