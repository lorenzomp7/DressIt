// L'invito a controllare le coppie vietate dopo 3 voti negativi in 7 giorni (voce 68): solo testo, senza
// link né pulsanti, e solo subito dopo un voto. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/widgets/style_vote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_style_votes.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'package:dressit/models.dart';

const _noWeather = {SettingsRepository.weatherSourceKey: 'nessuna'};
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

/// [n] voti negativi di oggi su combinazioni che non sono quella proposta (a + c).
Future<MemoryStyleVotes> _votesWith(int n) async {
  final votes = MemoryStyleVotes();
  final others = [
    ['b', 'c'],
    ['a', 'b'],
    ['b'],
  ];
  for (var i = 0; i < n; i++) {
    await votes.recordVote(itemIds: others[i], liked: false);
  }
  return votes;
}

Future<StylistScreenState> _pumpStylist(WidgetTester tester, MemoryWardrobe wardrobe, AppServices services) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: services,
      child: MaterialApp(home: Scaffold(body: StylistScreen(onAddItems: () {}))),
    ),
  ));
  await tester.pumpAndSettle();
  final state = tester.state<StylistScreenState>(find.byType(StylistScreen));
  await state.reload();
  await tester.pumpAndSettle();
  return state;
}

Future<void> _pumpLook(WidgetTester tester, MemoryLooks looks, MemoryWardrobe wardrobe, String lookId,
    MemoryStyleVotes votes) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    wardrobe,
    child: ServicesScope(
      services: fakeServices(looks: looks, votes: votes),
      child: MaterialApp(home: LookScreen(lookId: lookId)),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Con l'invito visibile la barra del voto contiene solo i due pollici: nessun altro pulsante o link.
void _expectOnlyThumbs() {
  final bar = find.byType(StyleVoteBar);
  expect(find.descendant(of: bar, matching: find.byType(IconButton)), findsNWidgets(2));
  expect(find.descendant(of: bar, matching: find.bySubtype<ButtonStyleButton>()), findsNWidgets(2));
  expect(find.descendant(of: bar, matching: find.byType(TextButton)), findsNothing);
}

Future<void> _thumbDownAndSave(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Non mi piace'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Salva'));
  await tester.pumpAndSettle();
}

void main() {
  group('stylist', () {
    testWidgets('due voti negativi già presenti + pollice giù: invito; poi pollice su: sparisce', (tester) async {
      final votes = await _votesWith(2);
      await _pumpStylist(tester, _closet(), fakeServices(settings: MemorySettings(_noWeather), votes: votes));
      expect(_hint, findsNothing);

      await _thumbDownAndSave(tester);
      expect(_hint, findsOneWidget);
      expect(find.textContaining('coppie di capi che non vuoi mai insieme'), findsOneWidget);
      _expectOnlyThumbs();

      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pumpAndSettle();
      expect(_hint, findsNothing);
    });

    testWidgets('con un solo voto negativo già presente: nessun invito', (tester) async {
      final votes = await _votesWith(1);
      await _pumpStylist(tester, _closet(), fakeServices(settings: MemorySettings(_noWeather), votes: votes));
      await _thumbDownAndSave(tester);
      expect(votes.votes.last.liked, isFalse);
      expect(_hint, findsNothing);
    });

    testWidgets('se la proposta cambia l\'invito sparisce', (tester) async {
      final wardrobe = _closet();
      final votes = await _votesWith(2);
      final state =
          await _pumpStylist(tester, wardrobe, fakeServices(settings: MemorySettings(_noWeather), votes: votes));
      await _thumbDownAndSave(tester);
      expect(_hint, findsOneWidget);

      wardrobe.items['a'] = wardrobe.items['a']!.copyWith(pausedForStylist: true);
      await state.reload();
      await tester.pumpAndSettle();
      expect(_hint, findsNothing);
    });

    testWidgets('lettura del conteggio che fallisce: voto salvato, nessun errore, nessun invito', (tester) async {
      final votes = await _votesWith(2)
        ..countFailing = true;
      await _pumpStylist(tester, _closet(), fakeServices(settings: MemorySettings(_noWeather), votes: votes));
      await _thumbDownAndSave(tester);
      expect(votes.votes.last.liked, isFalse);
      expect(votes.votes, hasLength(3));
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byIcon(Icons.thumb_down), findsOneWidget);
      expect(_hint, findsNothing);
    });
  });

  group('look', () {
    testWidgets('due voti negativi già presenti + pollice giù: invito; poi pollice su: sparisce', (tester) async {
      final wardrobe = _closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
      final votes = await _votesWith(2);
      await _pumpLook(tester, looks, wardrobe, look.id, votes);
      expect(_hint, findsNothing);

      await _thumbDownAndSave(tester);
      expect(_hint, findsOneWidget);
      _expectOnlyThumbs();

      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pumpAndSettle();
      expect(_hint, findsNothing);
    });

    testWidgets('con un solo voto negativo già presente: nessun invito', (tester) async {
      final wardrobe = _closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
      final votes = await _votesWith(1);
      await _pumpLook(tester, looks, wardrobe, look.id, votes);
      await _thumbDownAndSave(tester);
      expect(_hint, findsNothing);
    });

    testWidgets('riaprendo il look con un voto negativo già dato l\'invito non c\'è (solo dopo un voto)', (tester) async {
      final wardrobe = _closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
      final votes = await _votesWith(2);
      await votes.recordVote(lookId: look.id, itemIds: ['a', 'c'], liked: false);
      await _pumpLook(tester, looks, wardrobe, look.id, votes);
      expect(find.byIcon(Icons.thumb_down), findsOneWidget);
      expect(_hint, findsNothing);
    });

    testWidgets('lettura del conteggio che fallisce: voto salvato, nessun errore, nessun invito', (tester) async {
      final wardrobe = _closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
      final votes = await _votesWith(2)
        ..countFailing = true;
      await _pumpLook(tester, looks, wardrobe, look.id, votes);
      await _thumbDownAndSave(tester);
      expect(votes.votes, hasLength(3));
      expect(find.byType(SnackBar), findsNothing);
      expect(_hint, findsNothing);
    });
  });
}
