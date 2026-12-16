// Il conteggio dei voti negativi della settimana su un file SQLite vero (voce 68). Dati sintetici.
import 'dart:io';

import 'package:dressit/models.dart';
import 'package:dressit/storage/local_database.dart';
import 'package:dressit/storage/local_looks_repository.dart';
import 'package:dressit/storage/local_style_votes_repository.dart';
import 'package:dressit/storage/local_wardrobe_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, sqfliteFfiInit;

import 'fixtures.dart';

Item _item(String id) => Item.fromJson(itemJson(id));

void main() {
  late Directory dir;
  late LocalDatabase database;
  late LocalWardrobeRepository wardrobe;
  late LocalLooksRepository looks;
  late LocalStyleVotesRepository votes;
  var clock = DateTime(2026, 12, 16, 9, 30);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    clock = DateTime(2026, 12, 16, 9, 30);
    dir = Directory.systemTemp.createTempSync('voti_sett_');
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: p.join(dir.path, 'dressit.db'));
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => dir.path);
    looks = LocalLooksRepository(database);
    votes = LocalStyleVotesRepository(database, now: () => clock);
    for (final id in ['a', 'b', 'c', 'd']) {
      await wardrobe.saveItem(_item(id));
    }
  });

  tearDown(() async {
    await database.close();
    dir.deleteSync(recursive: true);
  });

  Future<StyleVote> down(List<String> ids, DateTime day, {String? lookId}) async {
    clock = day;
    return votes.recordVote(itemIds: ids, liked: false, lookId: lookId);
  }

  test('nessun voto: 0', () async {
    expect(await votes.weeklyDislikeCount(), 0);
  });

  test('tre voti negativi su combinazioni diverse in 3 giorni: 3; poi un su li riduce a 2', () async {
    final first = await down(['a', 'b'], DateTime(2026, 12, 14, 10));
    await down(['a', 'c'], DateTime(2026, 12, 15, 10));
    await down(['b', 'c'], DateTime(2026, 12, 16, 9));
    clock = DateTime(2026, 12, 16, 9, 30);
    expect(await votes.weeklyDislikeCount(), 3);

    expect(await votes.updateVote(first.id, liked: true), isTrue);
    expect(await votes.weeklyDislikeCount(), 2);
  });

  test('stesso look giù in due giorni: conta 1', () async {
    await down(['a', 'b'], DateTime(2026, 12, 13, 10));
    await down(['b', 'a'], DateTime(2026, 12, 16, 9));
    clock = DateTime(2026, 12, 16, 9, 30);
    expect(await votes.weeklyDislikeCount(), 1);
  });

  test('un look cancellato non cambia il conteggio', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    await down(['a', 'b'], DateTime(2026, 12, 15, 10), lookId: look.id);
    await down(['a', 'c'], DateTime(2026, 12, 16, 9));
    clock = DateTime(2026, 12, 16, 9, 30);
    expect(await votes.weeklyDislikeCount(), 2);
    await looks.removeLook(look.id);
    expect(await votes.weeklyDislikeCount(), 2);
  });

  test('un voto di oggi meno 7 è escluso, di oggi meno 6 incluso', () async {
    await down(['a'], DateTime(2026, 12, 9, 12));
    clock = DateTime(2026, 12, 16, 9, 30);
    expect(await votes.weeklyDislikeCount(), 0);
    await down(['b'], DateTime(2026, 12, 10, 12));
    clock = DateTime(2026, 12, 16, 9, 30);
    expect(await votes.weeklyDislikeCount(), 1);
  });

  test('la lettura non cambia le righe', () async {
    await down(['a', 'b'], DateTime(2026, 12, 15, 10));
    clock = DateTime(2026, 12, 16, 9, 30);
    final db = await database.instance;
    Future<int> rows() async =>
        (await db.rawQuery('SELECT COUNT(*) AS n FROM style_votes')).single['n']! as int;
    final before = await rows();
    await votes.weeklyDislikeCount();
    await votes.weeklyDislikeCount();
    expect(await rows(), before);
  });
}
