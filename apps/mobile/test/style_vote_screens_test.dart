// «Non propormelo per ora» e voto di stile (pollice su e giù) nello stylist e nel look. Dati sintetici.
import 'dart:async';

import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/look.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_style_votes.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String category, String name, {String? lastWornAt, bool paused = false}) => Item.fromJson({
      ...itemJson(id, category: category, name: name),
      'warmth': 3,
      'lastWornAt': lastWornAt,
      'pausedForStylist': paused,
    });

const _noWeather = {SettingsRepository.weatherSourceKey: 'nessuna'};

Future<StylistScreenState> pumpStylist(WidgetTester tester, MemoryWardrobe wardrobe, AppServices services) async {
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

/// Tre capi con uno meno usato che lo stylist sceglierebbe per primo.
MemoryWardrobe closet({bool pauseOldest = false}) => MemoryWardrobe([
      garment('a', 'top', 'Maglia vecchia', lastWornAt: '2026-11-01', paused: pauseOldest),
      garment('b', 'top', 'Maglia recente', lastWornAt: '2026-12-01'),
      garment('c', 'bottom', 'Jeans C', lastWornAt: '2026-12-01'),
    ]);

Future<void> openReasons(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Non mi piace'));
  await tester.pumpAndSettle();
}

Future<void> pick(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(FilterChip, label));
  await tester.pump();
}

void main() {
  group('Non propormelo per ora', () {
    testWidgets('il capo in pausa non compare, anche se è il meno usato: al suo posto c\'è il successivo',
        (tester) async {
      await pumpStylist(tester, closet(), fakeServices(settings: MemorySettings(_noWeather)));
      expect(find.text('Maglia vecchia'), findsOneWidget);
      expect(find.text('Maglia recente'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await pumpStylist(tester, closet(pauseOldest: true), fakeServices(settings: MemorySettings(_noWeather)));
      expect(find.text('Maglia vecchia'), findsNothing);
      expect(find.text('Maglia recente'), findsOneWidget);
      expect(find.text('Jeans C'), findsOneWidget);
    });

    testWidgets('con tutti i capi in pausa il messaggio nomina «Non propormelo per ora»', (tester) async {
      await pumpStylist(
        tester,
        MemoryWardrobe([garment('a', 'top', 'Maglia A', paused: true), garment('b', 'bottom', 'Jeans B', paused: true)]),
        fakeServices(settings: MemorySettings(_noWeather)),
      );
      expect(find.textContaining('«Non propormelo per ora»'), findsOneWidget);
      expect(find.text('Salva come look'), findsNothing);
      expect(find.byTooltip('Mi piace'), findsNothing);
    });

    testWidgets('senza capi in pausa il messaggio «nessun capo disponibile» non lo nomina', (tester) async {
      await pumpStylist(
        tester,
        MemoryWardrobe([garment('a', 'top', 'Maglia A').copyWith(status: itemStatusLavanderia)]),
        fakeServices(settings: MemorySettings(_noWeather)),
      );
      expect(find.text('Oggi nessun capo è disponibile: cambia lo stato di qualche capo dalla sua scheda.'),
          findsOneWidget);
      expect(find.textContaining('Non propormelo'), findsNothing);
    });
  });

  group('voto della proposta', () {
    testWidgets('pollice giù: 3 motivi al massimo, il quarto è disattivato; «Salva» registra voto e capi', (tester) async {
      final wardrobe = closet();
      final votes = MemoryStyleVotes();
      await pumpStylist(tester, wardrobe, fakeServices(settings: MemorySettings(_noWeather), votes: votes));

      expect(find.byTooltip('Mi piace'), findsOneWidget);
      await openReasons(tester);
      expect(find.text('Al massimo 3'), findsOneWidget);
      for (final reason in StyleReason.values) {
        expect(find.widgetWithText(FilterChip, reason.label), findsOneWidget);
      }

      await pick(tester, 'Colori');
      await pick(tester, 'Troppo caldo');
      await pick(tester, 'Non è il mio stile');
      // Il quarto è disattivato e non si può scegliere; quelli scelti si possono togliere.
      expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Troppo freddo')).onSelected, isNull);
      await pick(tester, 'Troppo freddo');
      expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Colori')).onSelected, isNotNull);

      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();

      final vote = votes.votes.single;
      expect(vote.liked, isFalse);
      expect(vote.reasons, {StyleReason.colori, StyleReason.troppoCaldo, StyleReason.nonMioStile});
      expect(vote.itemIds.toSet(), {'a', 'c'});
      expect(vote.lookId, isNull);
      // Il voto è selezionato (icona piena) e votare non segna niente come indossato.
      expect(find.byIcon(Icons.thumb_down), findsOneWidget);
      expect(wardrobe.setWornOnCalls, isEmpty);
      expect(wardrobe.wear.keys.toSet(), isEmpty);
    });

    testWidgets('i motivi sono facoltativi; «Annulla» non salva niente', (tester) async {
      final votes = MemoryStyleVotes();
      await pumpStylist(tester, closet(), fakeServices(settings: MemorySettings(_noWeather), votes: votes));

      await openReasons(tester);
      await pick(tester, 'Colori');
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(votes.votes, isEmpty);
      expect(find.byIcon(Icons.thumb_down), findsNothing);

      await openReasons(tester);
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(votes.votes.single.liked, isFalse);
      expect(votes.votes.single.reasons, isEmpty);
    });

    testWidgets('pollice su, poi giù: lo stesso voto si aggiorna e il pollice giù ripropone i motivi scelti',
        (tester) async {
      final votes = MemoryStyleVotes();
      await pumpStylist(tester, closet(), fakeServices(settings: MemorySettings(_noWeather), votes: votes));

      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pumpAndSettle();
      expect(votes.votes.single.liked, isTrue);
      expect(find.byIcon(Icons.thumb_up), findsOneWidget);

      await openReasons(tester);
      await pick(tester, 'Colori');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(votes.votes, hasLength(1));
      expect(votes.votes.single.liked, isFalse);
      expect(votes.votes.single.reasons, {StyleReason.colori});
      expect(find.byIcon(Icons.thumb_up), findsNothing);

      await openReasons(tester);
      expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Colori')).selected, isTrue);
    });

    testWidgets('se la proposta cambia, il voto si azzera', (tester) async {
      final wardrobe = closet();
      final votes = MemoryStyleVotes();
      final state = await pumpStylist(tester, wardrobe, fakeServices(settings: MemorySettings(_noWeather), votes: votes));
      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.thumb_up), findsOneWidget);

      wardrobe.items['a'] = wardrobe.items['a']!.copyWith(pausedForStylist: true);
      await state.reload();
      await tester.pumpAndSettle();
      expect(find.text('Maglia recente'), findsOneWidget);
      expect(find.byIcon(Icons.thumb_up), findsNothing);
      expect(find.byIcon(Icons.thumb_up_outlined), findsOneWidget);
    });

    testWidgets('doppio tocco mentre il voto si salva: una sola registrazione, anche pollice su e subito giù',
        (tester) async {
      final votes = MemoryStyleVotes()..recordGate = Completer<void>();
      await pumpStylist(tester, closet(), fakeServices(settings: MemorySettings(_noWeather), votes: votes));

      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pump();
      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pump();
      await tester.tap(find.byTooltip('Non mi piace'));
      await tester.pumpAndSettle();
      // Il pollice giù, ignorato, non ha aperto la scheda dei motivi.
      expect(find.text('Al massimo 3'), findsNothing);
      expect(votes.recordCalls, hasLength(1));

      votes.recordGate!.complete();
      await tester.pumpAndSettle();
      expect(votes.recordCalls, hasLength(1));
      expect(votes.votes.single.liked, isTrue);

      // Finito il salvataggio i tocchi tornano a funzionare.
      await tester.tap(find.byTooltip('Non mi piace'));
      await tester.pumpAndSettle();
      expect(find.text('Al massimo 3'), findsOneWidget);
    });

    testWidgets('se il salvataggio fallisce: avviso e voto invariato', (tester) async {
      final votes = MemoryStyleVotes()..failing = true;
      await pumpStylist(tester, closet(), fakeServices(settings: MemorySettings(_noWeather), votes: votes));

      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pumpAndSettle();
      expect(find.text('Voto non salvato. Riprova.'), findsOneWidget);
      expect(find.byIcon(Icons.thumb_up), findsNothing);
      expect(votes.votes, isEmpty);
    });
  });

  group('voto del look', () {
    Future<MemoryStyleVotes> pumpLook(WidgetTester tester, MemoryLooks looks, MemoryWardrobe wardrobe, String lookId,
        {MemoryStyleVotes? votes}) async {
      final v = votes ?? MemoryStyleVotes();
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(WardrobeScope.scope(
        wardrobe,
        child: ServicesScope(
          services: fakeServices(looks: looks, votes: v),
          child: MaterialApp(home: LookScreen(lookId: lookId)),
        ),
      ));
      await tester.pumpAndSettle();
      return v;
    }

    testWidgets('si vota il look: il voto porta l\'id del look e i suoi capi', (tester) async {
      final wardrobe = closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
      final votes = await pumpLook(tester, looks, wardrobe, look.id);

      await openReasons(tester);
      await pick(tester, 'Troppo formale');
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();

      final vote = votes.votes.single;
      expect(vote.lookId, look.id);
      expect(vote.itemIds, ['a', 'c']);
      expect(vote.reasons, {StyleReason.troppoFormale});
      expect(wardrobe.setWornOnCalls, isEmpty);
    });

    testWidgets('riaprendo il look si vede l\'ultimo voto', (tester) async {
      final wardrobe = closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
      final votes = MemoryStyleVotes();
      await votes.recordVote(lookId: look.id, itemIds: ['a'], liked: true);
      await pumpLook(tester, looks, wardrobe, look.id, votes: votes);

      expect(find.byIcon(Icons.thumb_up), findsOneWidget);
      expect(find.byIcon(Icons.thumb_down), findsNothing);
    });

    testWidgets('cambiando i capi del look il voto vecchio non vale: il nuovo voto è un altro, il vecchio resta',
        (tester) async {
      final wardrobe = closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
      final votes = await pumpLook(tester, looks, wardrobe, look.id);

      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pumpAndSettle();
      expect(votes.votes.single.itemIds, ['a', 'c']);
      expect(find.byIcon(Icons.thumb_up), findsOneWidget);

      // I capi cambiano; una modifica qualsiasi della schermata (qui il preferito) rilegge il look.
      await looks.updateLook(look.id, itemIds: ['a', 'b']);
      await tester.tap(find.byTooltip('Aggiungi ai preferiti'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.thumb_up), findsNothing);

      await tester.tap(find.byTooltip('Non mi piace'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();

      expect(votes.votes, hasLength(2));
      expect(votes.votes[0].itemIds, ['a', 'c']);
      expect(votes.votes[0].liked, isTrue);
      expect(votes.votes[1].itemIds, ['a', 'b']);
      expect(votes.votes[1].liked, isFalse);
      expect(votes.votes[1].lookId, look.id);
    });

    testWidgets('stessi capi e stesso giorno: il voto si aggiorna senza crearne un altro', (tester) async {
      final wardrobe = closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a', 'c']);
      final votes = await pumpLook(tester, looks, wardrobe, look.id);

      await tester.tap(find.byTooltip('Mi piace'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Non mi piace'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(votes.votes, hasLength(1));
      expect(votes.votes.single.liked, isFalse);
    });

    testWidgets('un voto di un altro giorno non si modifica: ne nasce uno nuovo', (tester) async {
      final wardrobe = closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Uno', itemIds: ['a']);
      final old = MemoryStyleVotes();
      final past = await old.recordVote(lookId: look.id, itemIds: ['a'], liked: true);
      old.votes[0] = StyleVote(
        id: past.id,
        lookId: past.lookId,
        itemIds: past.itemIds,
        liked: true,
        reasons: const {},
        votedOn: '2020-01-01',
        createdAt: past.createdAt,
      );
      await pumpLook(tester, looks, wardrobe, look.id, votes: old);

      await tester.tap(find.byTooltip('Non mi piace'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salva'));
      await tester.pumpAndSettle();
      expect(old.votes, hasLength(2));
      expect(old.votes[0].liked, isTrue);
      expect(old.votes[0].votedOn, '2020-01-01');
      expect(old.votes[1].liked, isFalse);
    });

    testWidgets('un look senza capi nell\'armadio non si può votare', (tester) async {
      final wardrobe = closet();
      final looks = MemoryLooks(wardrobe);
      final look = await looks.createLook(title: 'Vuoto');
      await pumpLook(tester, looks, wardrobe, look.id);
      expect(find.byTooltip('Mi piace'), findsNothing);
    });
  });
}
