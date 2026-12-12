// «Ultime proposte» nella scheda Look e la schermata di una proposta. Armadio, look e proposte in memoria,
// dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/recent_proposals.dart';
import 'package:dressit/screens/looks.dart';
import 'package:dressit/screens/proposal.dart';
import 'package:dressit/today_weather.dart';
import 'package:dressit/wear_day.dart';
import 'package:dressit/wear_weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_proposals.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item garment(String id, String name, {String category = 'top'}) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': 3});

MemoryWardrobe closet() => MemoryWardrobe([
      garment('a', 'Maglia A'),
      garment('b', 'Jeans B', category: 'bottom'),
    ]);

const manualWeather = WearWeather(feelsLikeC: 12, minC: 10, maxC: 14, rain: false);

class Setup {
  Setup() {
    looks = MemoryLooks(wardrobe);
    proposals = MemoryProposals(wardrobe);
  }

  final wardrobe = closet();
  late final MemoryLooks looks;
  late final MemoryProposals proposals;
  final weather = FakeWeather(coldWeather);
  final todayWeather = TodayWeather();

  AppServices get services =>
      fakeServices(looks: looks, proposals: proposals, weather: weather, todayWeather: todayWeather);
}

Future<void> pumpLooks(WidgetTester tester, Setup s) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(WardrobeScope.scope(
    s.wardrobe,
    child: ServicesScope(
      services: s.services,
      child: const MaterialApp(home: Scaffold(body: LooksScreen())),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> openFirstProposal(WidgetTester tester) async {
  await tester.tap(find.byType(ListTile).first);
  await tester.pumpAndSettle();
}

ButtonStyleButton button(WidgetTester tester, String label) => tester.widget<ButtonStyleButton>(
    find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>()));

void main() {
  testWidgets('la sezione «Ultime proposte» c\'è anche senza look salvati, con giorno, meteo e capi', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b'], kind: ProposalWeatherKind.manuale, weather: manualWeather, day: '2026-12-10');
    await pumpLooks(tester, s);

    expect(find.text('Non hai ancora look'), findsOneWidget);
    expect(find.text('Ultime proposte'), findsOneWidget);
    expect(find.text('gio 10/12'), findsOneWidget);
    expect(find.text('Meteo a mano: ${manualWeather.label}'), findsOneWidget);
    expect(find.text('Maglia A, Jeans B'), findsOneWidget);
    expect(find.text('Contiene capi eliminati o non disponibili'), findsNothing);
  });

  testWidgets('senza proposte la sezione non compare; se la lettura fallisce nemmeno', (tester) async {
    final s = Setup();
    await pumpLooks(tester, s);
    expect(find.text('Ultime proposte'), findsNothing);

    final broken = Setup();
    broken.proposals.seed(itemIds: ['a']);
    broken.proposals.failReading = true;
    await pumpLooks(tester, broken);
    expect(find.text('Ultime proposte'), findsNothing);
    expect(find.text('Non hai ancora look'), findsOneWidget);
  });

  testWidgets('una proposta con un capo eliminato ha la nota, e il pulsante «L\'ho indossata oggi» è disattivato',
      (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b']);
    await s.wardrobe.removeItem('a');
    await pumpLooks(tester, s);
    expect(find.text('Contiene capi eliminati o non disponibili'), findsOneWidget);

    await openFirstProposal(tester);
    expect(find.text('Capo eliminato: Maglia A'), findsWidgets);
    expect(button(tester, 'L\'ho indossata oggi').onPressed, isNull);
    expect(button(tester, 'Salva come look').onPressed, isNull);
    expect(s.wardrobe.setWornOnCalls, isEmpty);
    expect(s.looks.all, isEmpty);
  });

  testWidgets('un capo in lavanderia: non si segna, ma si può salvare come look', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b']);
    s.wardrobe.items['a'] = s.wardrobe.items['a']!.copyWith(status: itemStatusLavanderia);
    await pumpLooks(tester, s);
    expect(find.text('Contiene capi eliminati o non disponibili'), findsOneWidget);

    await openFirstProposal(tester);
    expect(find.textContaining('Maglia A: In lavanderia'), findsOneWidget);
    expect(button(tester, 'L\'ho indossata oggi').onPressed, isNull);
    expect(button(tester, 'Salva come look').onPressed, isNotNull);
  });

  testWidgets('aprire una proposta mostra i capi salvati e non chiede il meteo', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b'], kind: ProposalWeatherKind.reale, weather: manualWeather, day: '2026-12-10');
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    expect(find.text('Proposta dello stylist'), findsOneWidget);
    expect(find.text('gio 10/12'), findsOneWidget);
    expect(find.text('Meteo reale: ${manualWeather.label}'), findsOneWidget);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Jeans B'), findsOneWidget);
    expect(button(tester, 'L\'ho indossata oggi').onPressed, isNotNull);
    expect(s.weather.calls, isEmpty);
    expect(s.weather.dayCalls, isEmpty);
  });

  testWidgets('«L\'ho indossata oggi» segna i capi con il meteo di oggi letto dallo Stylist; la seconda volta «Già segnata»',
      (tester) async {
    final s = Setup();
    s.todayWeather.publish(coldWeather, DateTime.now());
    s.proposals.seed(itemIds: ['a', 'b']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    await tester.tap(find.text('L\'ho indossata oggi'));
    await tester.pumpAndSettle();

    final today = localDay(DateTime.now());
    expect(s.wardrobe.setWornOnCalls.length, 1);
    expect(s.wardrobe.setWornOnCalls.single.$1, today);
    expect(s.wardrobe.setWornOnCalls.single.$2, {'a', 'b'});
    expect(s.wardrobe.setWornOnCalls.single.$3, isEmpty);
    expect(s.wardrobe.setWornOnWeather.single, WearWeather.fromSummary(coldWeather));
    expect(find.text('Segnati 2 capi per oggi'), findsOneWidget);
    expect(s.weather.calls, isEmpty);

    // Il primo messaggio sparisce prima che compaia il secondo.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('L\'ho indossata oggi'));
    await tester.pumpAndSettle();
    expect(find.text('Già segnata per oggi'), findsOneWidget);
  });

  testWidgets('senza il meteo di oggi i capi si segnano senza meteo', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    await tester.tap(find.text('L\'ho indossata oggi'));
    await tester.pumpAndSettle();

    expect(s.wardrobe.setWornOnWeather.single, isNull);
    expect(find.text('Segnato 1 capo per oggi'), findsOneWidget);
  });

  testWidgets('se un capo è sparito dopo l\'apertura, il controllo prima di scrivere ferma tutto', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a', 'b']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);
    expect(button(tester, 'L\'ho indossata oggi').onPressed, isNotNull);

    await s.wardrobe.removeItem('b');
    await tester.tap(find.text('L\'ho indossata oggi'));
    await tester.pumpAndSettle();

    expect(s.wardrobe.setWornOnCalls, isEmpty);
    expect(find.text('Questa proposta non si può più segnare: controlla i capi.'), findsOneWidget);
    expect(button(tester, 'L\'ho indossata oggi').onPressed, isNull);
  });

  testWidgets('un errore di scrittura mostra «Salvataggio non riuscito. Riprova.» e il pulsante torna attivo',
      (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    s.wardrobe.failWear = true;
    await tester.tap(find.text('L\'ho indossata oggi'));
    await tester.pumpAndSettle();

    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(button(tester, 'L\'ho indossata oggi').onPressed, isNotNull);
  });

  testWidgets('«Salva come look» crea un look con origine «stylist» e poi mostra «Look salvato»', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['b', 'a']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();

    final look = s.looks.all.single;
    expect(look.source, lookSourceStylist);
    expect([for (final i in look.items) i.itemId], ['b', 'a']);
    final now = DateTime.now();
    final day = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    expect(look.title, 'Look dello stylist del $day');
    expect(find.text('Look salvato'), findsOneWidget);
    expect(button(tester, 'Look salvato').onPressed, isNull);
  });

  testWidgets('un errore nel salvare il look mostra il messaggio e non lo salva', (tester) async {
    final s = Setup();
    s.proposals.seed(itemIds: ['a']);
    await pumpLooks(tester, s);
    await openFirstProposal(tester);

    s.looks.failing = true;
    await tester.tap(find.text('Salva come look'));
    await tester.pumpAndSettle();

    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(button(tester, 'Salva come look').onPressed, isNotNull);
  });

  testWidgets('una proposta che non c\'è più: «Proposta non trovata.»; lettura fallita: messaggio di errore', (tester) async {
    final s = Setup();
    Future<void> open(String id) => tester.pumpWidget(WardrobeScope.scope(
          s.wardrobe,
          child: ServicesScope(services: s.services, child: MaterialApp(home: ProposalScreen(key: ValueKey(id), proposalId: id))),
        ));
    await open('non-esiste');
    await tester.pumpAndSettle();
    expect(find.text('Proposta non trovata.'), findsOneWidget);

    s.proposals.failReading = true;
    await open('altra');
    await tester.pumpAndSettle();
    expect(find.text('Impossibile leggere la proposta.'), findsOneWidget);
  });
}
