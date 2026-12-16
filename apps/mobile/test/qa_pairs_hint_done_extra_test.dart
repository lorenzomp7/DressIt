// QA voce 68 e riga di «Fatto!»: casi che mancavano. Dati sintetici.
//  - un pollice SU non mostra mai l'invito delle coppie, anche con 3 voti negativi già presenti su altre combinazioni
//  - la schermata «Aggiungi» smontata mentre la rilettura del capo è ancora in corso: nessuna eccezione
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'add_flow_test.dart' show PhotoStore;
import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_style_votes.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'undo_delete_add_test.dart' show addOneItem, addScreen, pumpToggle;

final _hint = find.byKey(const ValueKey('invito-coppie-vietate'));

Item _garment(String id, String category, String name, {String? lastWornAt}) => Item.fromJson({
      ...itemJson(id, category: category, name: name),
      'warmth': 3,
      'lastWornAt': lastWornAt,
    });

MemoryWardrobe _closet() => MemoryWardrobe([
      _garment('a', 'top', 'Maglia vecchia', lastWornAt: '2026-11-01'),
      _garment('b', 'top', 'Maglia recente', lastWornAt: '2026-12-01'),
      _garment('c', 'bottom', 'Jeans C', lastWornAt: '2026-12-01'),
    ]);

Future<MemoryStyleVotes> _threeDislikes() async {
  final votes = MemoryStyleVotes();
  for (final ids in [
    ['b', 'c'],
    ['a', 'b'],
    ['b'],
  ]) {
    await votes.recordVote(itemIds: ids, liked: false);
  }
  return votes;
}

/// getItem aspetta [gate] quando è impostato.
class GatedWardrobe extends MemoryWardrobe {
  Completer<void>? gate;

  @override
  Future<Item?> getItem(String id) async {
    final g = gate;
    if (g != null) await g.future;
    return super.getItem(id);
  }
}

void main() {
  testWidgets('stilista: 3 voti negativi già presenti + pollice SU: nessun invito', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final votes = await _threeDislikes();
    await tester.pumpWidget(WardrobeScope.scope(
      _closet(),
      child: ServicesScope(
        services: fakeServices(
            settings: MemorySettings(const {SettingsRepository.weatherSourceKey: 'nessuna'}), votes: votes),
        child: MaterialApp(home: Scaffold(body: StylistScreen(onAddItems: () {}))),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mi piace'));
    await tester.pumpAndSettle();
    expect(votes.votes.last.liked, isTrue);
    expect(_hint, findsNothing);
  });

  testWidgets('look: 3 voti negativi già presenti + pollice SU: nessun invito', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final wardrobe = _closet();
    final looks = MemoryLooks(wardrobe);
    final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
    final votes = await _threeDislikes();
    await tester.pumpWidget(WardrobeScope.scope(
      wardrobe,
      child: ServicesScope(
        services: fakeServices(looks: looks, votes: votes),
        child: MaterialApp(home: LookScreen(lookId: look.id)),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mi piace'));
    await tester.pumpAndSettle();
    expect(votes.votes.last.liked, isTrue);
    expect(_hint, findsNothing);
  });

  testWidgets('«Fatto»: schermata smontata mentre la rilettura è in corso: nessuna eccezione', (tester) async {
    final wardrobe = GatedWardrobe();
    final visible = ValueNotifier(true);
    await pumpToggle(tester, wardrobe, visible, addScreen(PhotoStore()));
    await addOneItem(tester, 'Maglione rosso');
    final id = wardrobe.items.keys.single;
    await tester.tap(find.text('Maglione rosso'));
    await tester.pumpAndSettle();

    wardrobe.items[id] = wardrobe.items[id]!.copyWith(name: 'Maglione blu');
    wardrobe.gate = Completer<void>();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // La rilettura è ferma su getItem: si smonta «Aggiungi», poi la lettura finisce.
    visible.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(AddScreen), findsNothing);
    wardrobe.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
