// Voti di stile su un file SQLite vero: motivi, rifiuti prima di scrivere, aggiornamento, look cancellato e
// ripristinato, storico dei capi indossati invariato. Dati sintetici.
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
  late String path;
  late LocalDatabase database;
  late LocalWardrobeRepository wardrobe;
  late LocalLooksRepository looks;
  late LocalStyleVotesRepository votes;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('voti_');
    path = p.join(dir.path, 'dressit.db');
    database = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    wardrobe = LocalWardrobeRepository(database, photosDirectory: () async => dir.path);
    looks = LocalLooksRepository(database);
    votes = LocalStyleVotesRepository(database, now: () => DateTime(2026, 12, 11, 9, 30));
    await wardrobe.saveItem(_item('a'));
    await wardrobe.saveItem(_item('b'));
  });

  tearDown(() async {
    await database.close();
    dir.deleteSync(recursive: true);
  });

  Future<int> count(String table) async =>
      (await (await database.instance).rawQuery('SELECT COUNT(*) AS n FROM $table')).single['n']! as int;

  test('3 motivi salvati, database chiuso e riaperto: il voto si rilegge uguale', () async {
    final saved = await votes.recordVote(
      itemIds: ['a', 'b'],
      liked: false,
      reasons: [StyleReason.colori, StyleReason.troppoCaldo, StyleReason.nonMioStile],
    );
    expect(saved.votedOn, '2026-12-11');
    expect(saved.lookId, isNull);

    await database.close();
    final reopened = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(reopened.close);
    final again = (await LocalStyleVotesRepository(reopened).getVote(saved.id))!;
    expect(again.itemIds, ['a', 'b']);
    expect(again.liked, isFalse);
    expect(again.reasons, {StyleReason.colori, StyleReason.troppoCaldo, StyleReason.nonMioStile});
    expect(again.votedOn, saved.votedOn);
    expect(again.createdAt, saved.createdAt);
  });

  test('un voto positivo senza motivi, legato a un look: latestVoteForLook lo trova', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    expect(await votes.latestVoteForLook(look.id), isNull);
    final vote = await votes.recordVote(lookId: look.id, itemIds: ['a'], liked: true);
    final latest = (await votes.latestVoteForLook(look.id))!;
    expect(latest.id, vote.id);
    expect(latest.liked, isTrue);
    expect(latest.reasons, isEmpty);
    expect(latest.lookId, look.id);
  });

  test('con più voti per lo stesso look vale l\'ultimo', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
    await votes.recordVote(lookId: look.id, itemIds: ['a'], liked: true);
    final second = await votes.recordVote(lookId: look.id, itemIds: ['a'], liked: false, reasons: [StyleReason.colori]);
    expect((await votes.latestVoteForLook(look.id))!.id, second.id);
  });

  test('i voti non validi si rifiutano prima di scrivere: niente righe', () async {
    Future<void> rejects(Future<Object?> Function() call) =>
        expectLater(call(), throwsA(isA<StyleVoteException>()));

    await rejects(() => votes.recordVote(itemIds: ['a'], liked: false, reasons: [
          StyleReason.colori,
          StyleReason.troppoCaldo,
          StyleReason.troppoFreddo,
          StyleReason.troppoFormale,
        ]));
    await rejects(() => votes.recordVote(itemIds: ['a'], liked: false, reasons: [StyleReason.colori, StyleReason.colori]));
    await rejects(() => votes.recordVote(itemIds: ['a'], liked: true, reasons: [StyleReason.colori]));
    await rejects(() => votes.recordVote(itemIds: [], liked: true));
    await rejects(() => votes.recordVote(itemIds: ['a', 'a'], liked: true));
    await rejects(() => votes.recordVote(lookId: 'non-esiste', itemIds: ['a'], liked: true));
    expect(await count('style_votes'), 0);
    expect(await count('style_vote_reasons'), 0);
  });

  test('updateVote sostituisce voto e motivi; i rifiuti non cambiano niente; voto inesistente: false', () async {
    final vote = await votes.recordVote(itemIds: ['a'], liked: false, reasons: [StyleReason.colori]);

    expect(await votes.updateVote(vote.id, liked: false, reasons: [StyleReason.troppoFreddo, StyleReason.nonMioStile]), isTrue);
    var now = (await votes.getVote(vote.id))!;
    expect(now.reasons, {StyleReason.troppoFreddo, StyleReason.nonMioStile});

    await expectLater(
        votes.updateVote(vote.id, liked: true, reasons: [StyleReason.colori]), throwsA(isA<StyleVoteException>()));
    await expectLater(
        votes.updateVote(vote.id, liked: false, reasons: [StyleReason.colori, StyleReason.colori]),
        throwsA(isA<StyleVoteException>()));
    now = (await votes.getVote(vote.id))!;
    expect(now.liked, isFalse);
    expect(now.reasons, {StyleReason.troppoFreddo, StyleReason.nonMioStile});

    expect(await votes.updateVote(vote.id, liked: true), isTrue);
    now = (await votes.getVote(vote.id))!;
    expect(now.liked, isTrue);
    expect(now.reasons, isEmpty);
    expect(await count('style_vote_reasons'), 0);

    expect(await votes.updateVote('non-esiste', liked: true), isFalse);
  });

  test('il look cancellato lascia il voto con look_id NULL; removeLook + restoreLook lo ricollegano', () async {
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'b']);
    final vote = await votes.recordVote(lookId: look.id, itemIds: ['a', 'b'], liked: false, reasons: [StyleReason.colori]);

    expect(await looks.deleteLook(look.id), isTrue);
    expect((await votes.getVote(vote.id))!.lookId, isNull);
    expect((await votes.getVote(vote.id))!.reasons, {StyleReason.colori});

    final other = await looks.createLook(title: 'Due', itemIds: ['a']);
    final otherVote = await votes.recordVote(lookId: other.id, itemIds: ['a'], liked: true);
    final deleted = await looks.removeLook(other.id);
    expect(deleted!.voteIds, [otherVote.id]);
    expect((await votes.getVote(otherVote.id))!.lookId, isNull);
    expect(await looks.restoreLook(deleted), isTrue);
    expect((await votes.getVote(otherVote.id))!.lookId, other.id);
    expect((await votes.latestVoteForLook(other.id))!.id, otherVote.id);
  });

  test('cancellare un capo non cancella il voto', () async {
    final vote = await votes.recordVote(itemIds: ['a', 'b'], liked: true);
    expect(await wardrobe.deleteItem('a'), isTrue);
    expect((await votes.getVote(vote.id))!.itemIds, ['a', 'b']);
  });

  test('votare non tocca lo storico dei capi indossati', () async {
    await wardrobe.markWorn('a', '2026-12-01');
    final before = await wardrobe.wearDays('a');
    final vote = await votes.recordVote(itemIds: ['a', 'b'], liked: false, reasons: [StyleReason.colori]);
    await votes.updateVote(vote.id, liked: true);
    expect(await wardrobe.wearDays('a'), before);
    expect(await wardrobe.wearDays('b'), isEmpty);
    expect(await count('wear_history'), 1);
  });

  test('«Non propormelo per ora» si salva e si rilegge, anche dopo la riapertura', () async {
    await wardrobe.saveItem(_item('a').copyWith(pausedForStylist: true));
    expect((await wardrobe.getItem('a'))!.pausedForStylist, isTrue);
    expect((await wardrobe.getItem('b'))!.pausedForStylist, isFalse);

    await database.close();
    final reopened = LocalDatabase(factory: databaseFactoryFfi, databasePath: path);
    addTearDown(reopened.close);
    final again = LocalWardrobeRepository(reopened, photosDirectory: () async => dir.path);
    expect((await again.getItem('a'))!.pausedForStylist, isTrue);

    await again.saveItem((await again.getItem('a'))!.copyWith(pausedForStylist: false));
    expect((await again.getItem('a'))!.pausedForStylist, isFalse);
  });
}
