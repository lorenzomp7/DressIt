// Apertura di LocalDatabase con chiamate concorrenti, aperture fallite e close durante l'apertura.
// Si usa una fabbrica finta che conta le aperture e le fa riuscire o fallire a comando.
import 'dart:async';

import 'package:dressit/storage/local_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database, DatabaseFactory, OpenDatabaseOptions;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, inMemoryDatabasePath, sqfliteFfiInit;

/// Ogni chiamata a openDatabase aspetta un Completer che il test completa a mano; i database aperti
/// sono quelli veri (ffi, in memoria) così si può anche interrogarli.
class _ManualFactory implements DatabaseFactory {
  final List<Completer<void>> gates = [];
  final List<Database> opened = [];
  int calls = 0;

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) async {
    calls++;
    final gate = Completer<void>();
    gates.add(gate);
    await gate.future; // lancia se il test completa con errore
    // Un nome diverso per ogni apertura: il database in memoria con lo stesso nome sarebbe condiviso.
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath, options: options);
    opened.add(db);
    return db;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

void main() {
  setUpAll(sqfliteFfiInit);

  LocalDatabase make(_ManualFactory f) => LocalDatabase(factory: f, databasePath: 'non_usato.db');

  test('apertura fallita: l\'errore arriva a tutti, la chiamata dopo riprova e riesce', () async {
    final factory = _ManualFactory();
    final database = make(factory);
    addTearDown(database.close);

    final a = database.instance;
    final b = database.instance;
    final errors = [expectLater(a, throwsA(isA<StateError>())), expectLater(b, throwsA(isA<StateError>()))];
    await Future<void>.delayed(Duration.zero);
    expect(factory.calls, 1, reason: 'due chiamate insieme: una sola apertura');
    factory.gates.single.completeError(StateError('disco pieno'));
    await Future.wait(errors);

    final retry = database.instance;
    await Future<void>.delayed(Duration.zero);
    expect(factory.calls, 2);
    factory.gates.last.complete();
    final db = await retry;
    expect(identical(await database.instance, db), isTrue);
    expect(factory.calls, 2, reason: 'riuscita: niente terza apertura');
    // Lo schema è stato creato dalla seconda apertura.
    expect(await db.query('items'), isEmpty);
  });

  test('close durante l\'apertura: il database aperto poi viene chiuso e instance ne apre uno nuovo', () async {
    final factory = _ManualFactory();
    final database = make(factory);

    final pending = database.instance;
    await Future<void>.delayed(Duration.zero);
    final closing = database.close();
    factory.gates.single.complete();
    await closing;
    final first = await pending;
    expect(first.isOpen, isFalse, reason: 'il close in corso chiude il database appena aperto');

    final next = database.instance;
    await Future<void>.delayed(Duration.zero);
    expect(factory.calls, 2);
    factory.gates.last.complete();
    final second = await next;
    expect(second.isOpen, isTrue);
    await database.close();
    expect(second.isOpen, isFalse);
  });

  test('close su un database mai aperto o con apertura fallita non lancia', () async {
    final factory = _ManualFactory();
    final database = make(factory);
    await database.close();

    final pending = database.instance;
    final failed = expectLater(pending, throwsA(isA<StateError>()));
    await Future<void>.delayed(Duration.zero);
    factory.gates.single.completeError(StateError('no'));
    await failed;
    await database.close();
  });

  // Se dopo close() parte una nuova apertura e la vecchia fallisce, la nuova non va dimenticata:
  // altrimenti la chiamata successiva aprirebbe una terza volta (due aperture contemporanee dello stesso file).
  test('un\'apertura vecchia che fallisce dopo close non cancella la nuova apertura in corso', () async {
    final factory = _ManualFactory();
    final database = make(factory);
    addTearDown(database.close);

    final old = database.instance;
    final oldFailed = expectLater(old, throwsA(isA<StateError>()));
    await Future<void>.delayed(Duration.zero);
    unawaited(database.close());

    final fresh = database.instance;
    await Future<void>.delayed(Duration.zero);
    expect(factory.calls, 2);

    // La vecchia apertura fallisce quando la nuova è ancora in corso.
    factory.gates.first.completeError(StateError('tardi'));
    await oldFailed;

    // Chi chiede instance adesso deve avere la stessa apertura in corso, non una terza.
    final again = database.instance;
    await Future<void>.delayed(Duration.zero);
    expect(factory.calls, 2, reason: 'serve la nuova apertura già in corso, non una terza');
    factory.gates.last.complete();
    expect(identical(await again, await fresh), isTrue);
  });

  test('vecchia e nuova apertura falliscono tutte e due: la chiamata dopo ne apre una nuova e riesce', () async {
    final factory = _ManualFactory();
    final database = make(factory);
    addTearDown(database.close);

    final old = database.instance;
    final oldFailed = expectLater(old, throwsA(isA<StateError>()));
    await Future<void>.delayed(Duration.zero);
    unawaited(database.close());
    final fresh = database.instance;
    final freshFailed = expectLater(fresh, throwsA(isA<StateError>()));
    await Future<void>.delayed(Duration.zero);

    factory.gates[0].completeError(StateError('vecchia'));
    await oldFailed;
    factory.gates[1].completeError(StateError('nuova'));
    await freshFailed;

    final third = database.instance;
    await Future<void>.delayed(Duration.zero);
    expect(factory.calls, 3, reason: 'dopo due fallimenti la memoria è vuota: si riprova');
    factory.gates[2].complete();
    expect((await third).isOpen, isTrue);
  });

  test('la nuova apertura riesce prima che la vecchia fallisca: la vecchia che fallisce non la scarta', () async {
    final factory = _ManualFactory();
    final database = make(factory);
    addTearDown(database.close);

    final old = database.instance;
    final oldFailed = expectLater(old, throwsA(isA<StateError>()));
    await Future<void>.delayed(Duration.zero);
    unawaited(database.close());
    final fresh = database.instance;
    await Future<void>.delayed(Duration.zero);

    factory.gates[1].complete();
    final db = await fresh;
    factory.gates[0].completeError(StateError('tardi'));
    await oldFailed;

    expect(identical(await database.instance, db), isTrue);
    expect(factory.calls, 2);
    expect(db.isOpen, isTrue);
  });
}
