// Casi limite di «Oggi ho indossato»: doppio tap su Salva, capo eliminato mentre la schermata è aperta,
// molti capi, Salva senza modifiche e dati di una versione precedente dello schema.
import 'dart:async';
import 'dart:io';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/worn_today.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fixtures.dart';
import 'local_database_migration_test.dart' show createV1;
import 'memory_wardrobe.dart';

final _clock = DateTime(2026, 12, 11, 9, 30);

/// Un armadio il cui setWornOn resta in attesa finché il test non lo sblocca.
class _SlowWardrobe extends MemoryWardrobe {
  _SlowWardrobe(super.items);

  final gate = Completer<void>();

  @override
  Future<({int added, int removed})> setWornOn(String day,
      {required Set<String> add, required Set<String> remove, WearWeather? weather}) async {
    final result = await super.setWornOn(day, add: add, remove: remove, weather: weather);
    await gate.future;
    return result;
  }
}

Widget _app(MemoryWardrobe w) => WardrobeScope.scope(
      w,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => WornTodayScreen(now: () => _clock))),
              child: const Text('Apri'),
            ),
          ),
        ),
      ),
    );

Future<void> _open(WidgetTester tester, MemoryWardrobe w) async {
  await tester.pumpWidget(_app(w));
  await tester.tap(find.text('Apri'));
  await tester.pumpAndSettle();
}

Finder _save() => find.widgetWithText(FilledButton, 'Salva');

void main() {
  testWidgets('doppio tap su Salva: una sola scrittura e il pulsante è disattivato mentre salva', (tester) async {
    final w = _SlowWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    await _open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();

    await tester.tap(_save());
    await tester.pump();
    // Mentre salva il testo «Salva» lascia il posto allo spinner.
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    await tester.pump();
    // Anche la spunta è bloccata mentre si salva.
    await tester.tap(find.text('Maglione blu'), warnIfMissed: false);
    await tester.pump();

    w.gate.complete();
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls, hasLength(1));
    expect(w.wear['1'], {'2026-12-11'});
    expect(find.byType(WornTodayScreen), findsNothing);
  });

  testWidgets('indietro durante il salvataggio è bloccato: la schermata sotto (armadio) resta e si chiude una volta sola',
      (tester) async {
    final w = _SlowWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    await _open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.pump();
    await tester.tap(_save());
    await tester.pump();

    await tester.pageBack();
    await tester.pump();
    final popped = await tester.binding.handlePopRoute();
    await tester.pump();
    expect(popped, isTrue);
    expect(find.byType(WornTodayScreen), findsOneWidget);

    w.gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(WornTodayScreen), findsNothing);
    expect(find.text('Apri'), findsOneWidget);
    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
  });

  testWidgets('capo eliminato mentre la schermata è aperta: nessun crash, niente storico orfano', (tester) async {
    final w = MemoryWardrobe([
      Item.fromJson(itemJson('1', name: 'Maglione blu')),
      Item.fromJson(itemJson('2', category: 'shoes', name: 'Sneaker')),
    ]);
    await _open(tester, w);
    await tester.tap(find.text('Maglione blu'));
    await tester.tap(find.text('Sneaker'));
    await tester.pump();
    await w.deleteItem('1');

    await tester.tap(_save());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(w.wear.containsKey('1'), isFalse);
    expect(w.wear['2'], {'2026-12-11'});
    expect(find.byType(WornTodayScreen), findsNothing);
  });

  testWidgets('Salva senza modifiche non scrive: il pulsante resta disattivato anche toccandolo', (tester) async {
    final w = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))])..wear['1'] = {'2026-12-11'};
    await _open(tester, w);
    await tester.tap(_save(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(w.setWornOnCalls, isEmpty);
    expect(find.byType(WornTodayScreen), findsOneWidget);
  });

  testWidgets('molti capi: la lista scorre, l\'ultimo si spunta e Salva resta raggiungibile', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = MemoryWardrobe([
      for (var i = 1; i <= 80; i++) Item.fromJson(itemJson('$i', name: 'Capo numero $i')),
    ]);
    await _open(tester, w);

    await tester.scrollUntilVisible(find.text('Capo numero 80'), 400, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Capo numero 80'));
    await tester.pump();
    expect(_save(), findsOneWidget);
    await tester.tap(_save());
    await tester.pumpAndSettle();

    expect(w.setWornOnCalls.single.$2, {'80'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('un capo in lavanderia compare e si può segnare (solo gli archiviati sono esclusi)', (tester) async {
    final w = MemoryWardrobe([Item.fromJson({...itemJson('1', name: 'Giacca'), 'status': 'lavanderia'})]);
    await _open(tester, w);
    expect(find.text('Giacca'), findsOneWidget);
  });

  group('su un file SQLite della versione 1', () {
    late Directory dir;

    setUpAll(sqfliteFfiInit);
    setUp(() => dir = Directory.systemTemp.createTempSync('oggi_v1_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('la migrazione conserva lo storico e wornOn/setWornOn lavorano sopra i dati vecchi', () async {
      final path = p.join(dir.path, 'dressit.db');
      final old = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: createV1));
      await old.insert('items', {
        'id': 'capo-1',
        'image_path': 'capo-1.jpg',
        'name': 'Maglione di prova',
        'category': 'top',
        'subcategory': 'maglione',
        'colors': '["blu"]',
        'pattern': '',
        'material': 'lana',
        'seasons': '["winter"]',
        'formality': 'casual',
        'warmth': 4,
        'tags': '[]',
        'description': '',
        'created_at': '2026-11-01T10:00:00Z',
        'updated_at': '2026-11-02T10:00:00Z',
        'dominant_color': null,
      });
      await old.insert('wear_history', {'item_id': 'capo-1', 'worn_on': '2026-12-11'});
      await old.insert('wear_history', {'item_id': 'capo-1', 'worn_on': '2026-11-20'});
      await old.close();

      final database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
      addTearDown(database.close);
      final repository = LocalWardrobeRepository(database, photosDirectory: () async => dir.path);

      expect(await repository.wornOn('2026-12-11'), {'capo-1'});
      // Già segnato: nessun duplicato né errore sulla chiave primaria.
      expect(await repository.setWornOn('2026-12-11', add: {'capo-1'}, remove: {}), (added: 0, removed: 0));
      expect(await repository.wearDays('capo-1'), ['2026-12-11', '2026-11-20']);

      expect(await repository.setWornOn('2026-12-11', add: {}, remove: {'capo-1'}), (added: 0, removed: 1));
      expect((await repository.getItem('capo-1'))!.lastWornAt, '2026-11-20');
      expect(await repository.wearDays('capo-1'), ['2026-11-20']);
    });
  });
}
