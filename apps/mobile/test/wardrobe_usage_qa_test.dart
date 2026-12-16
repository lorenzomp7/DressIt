// QA: casi combinati dei filtri colore/stile/«non indossati da» con ricerca, categoria e schermi stretti.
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

final _clock = DateTime(2026, 12, 11, 9, 30);

Item _capo(String id, String name, String color,
        {String category = 'top', String? last, int wears = 0, String? status}) =>
    Item.fromJson({
      ...itemJson(id, name: name, status: status, category: category),
      'colors': [color],
      'lastWornAt': last,
      'wearCount': wears,
    });

Future<void> _open(WidgetTester tester, MemoryWardrobe w, {Size size = const Size(800, 1600), double scale = 1}) async {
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
        home: Scaffold(body: WardrobeScreen(onAddFirst: () {}, now: () => _clock)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  final old = dayAfter(_clock, -100);

  test('colore + ricerca + categoria + non indossati da valgono insieme', () {
    final items = [
      _capo('1', 'Maglia blu', 'Blu', last: old, wears: 1),
      _capo('2', 'Maglia blu nuova', 'blu', last: dayAfter(_clock, -2), wears: 1),
      _capo('3', 'Gonna blu', 'BLU', category: 'bottom', last: old, wears: 1),
      _capo('4', 'Maglia rossa', 'rosso', last: old, wears: 1),
      _capo('5', 'Maglia blu mai', ' Blu ', wears: 0),
    ];
    final f = const WardrobeFilter()
        .copyWith(category: 'top', colors: {'blu'}, query: 'MAGLIA')
        .withIdleDays(90);
    expect([for (final i in filterWardrobe(items, f, now: _clock)) i.id], ['1', '5']);
    expect(f.activeCount, 2);
  });

  test('data impossibile ma nel formato (0000-00-00 / 2026-13-45): non manda in errore né sorting né badge', () {
    final items = [
      _capo('a', 'A', 'blu', last: '2026-13-45', wears: 1),
      _capo('b', 'B', 'blu', last: '0000-00-00', wears: 1),
      _capo('c', 'C', 'blu', last: old, wears: 1),
    ];
    expect(() => sortWardrobe(items, WardrobeSort.ultimoUtilizzo), returnsNormally);
    // Una data oltre il calendario conta come futura: mai «ferma».
    expect(wardrobeUsageBadge(items[0], _clock), isNull);
  });

  testWidgets('320 px, testo 200%: capo in lavanderia con etichetta «Non indossato da 60 giorni», nome lungo',
      (tester) async {
    final w = MemoryWardrobe([
      _capo('1', 'Maglione di cashmere blu notte con collo alto molto lungo', 'blu notte elegante',
          last: old, wears: 3, status: 'lavanderia'),
      _capo('2', 'Camicia bianca di lino con maniche lunghe molto lunga', 'bianco latte',
          last: old, wears: 3, status: 'prestato'),
    ]);
    await _open(tester, w, size: const Size(320, 640), scale: 2);
    expect(find.text('Non indossato da 60 giorni'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
