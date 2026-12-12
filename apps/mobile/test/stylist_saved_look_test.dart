// Il pulsante «Salva come look» dello stylist e il look salvato: cancellazione, rinomina, errori, chiusura.
// Dati sintetici.
import 'dart:async';

import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:dressit/weather/location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';
import 'stylist_screen_test.dart' show pumpStylist;

Item garment(String id, String category, String name, {int warmth = 1, String? lastWornAt}) =>
    Item.fromJson({...itemJson(id, category: category, name: name), 'warmth': warmth, 'lastWornAt': lastWornAt});

MemoryWardrobe closet() => MemoryWardrobe([
      garment('a', 'top', 'Maglia A'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
    ]);

const noWeather = {SettingsRepository.weatherSourceKey: 'nessuna'};

/// Look in memoria con una lettura singola lenta, decisa dal test.
class _SlowGetLooks extends MemoryLooks {
  _SlowGetLooks(super.wardrobe);
  Completer<void>? gate;
  int gets = 0;

  @override
  Future<Look?> getLook(String id) async {
    gets++;
    final g = gate;
    if (g != null) await g.future;
    return super.getLook(id);
  }
}

StylistScreenState stateOf(WidgetTester tester) => tester.state<StylistScreenState>(find.byType(StylistScreen));

/// Il pulsante del salvataggio (con il testo «Salva come look» o «Look salvato»), non gli altri pulsanti.
bool saveEnabled(WidgetTester tester) {
  final label = find.byWidgetPredicate((w) => w is Text && (w.data == 'Salva come look' || w.data == 'Look salvato'));
  return tester.widget<OutlinedButton>(find.ancestor(of: label, matching: find.byType(OutlinedButton))).onPressed != null;
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.text('Salva come look'));
  await tester.pumpAndSettle();
}

Future<void> reload(WidgetTester tester) async {
  await stateOf(tester).reload();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('salva, cancella il look, torna alla scheda: si può salvare di nuovo e il nuovo id è seguito',
      (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await save(tester);
    expect(find.text('Look salvato'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);

    await looks.deleteLook(looks.all.single.id);
    await reload(tester);
    expect(find.text('Salva come look'), findsOneWidget);
    expect(saveEnabled(tester), isTrue);

    await save(tester);
    expect(looks.all, hasLength(1));
    expect(find.text('Look salvato'), findsOneWidget);

    // Il secondo look si può cancellare a sua volta: l'id nuovo è quello controllato.
    await looks.deleteLook(looks.all.single.id);
    await reload(tester);
    expect(find.text('Salva come look'), findsOneWidget);
  });

  testWidgets('finché il look esiste il doppio salvataggio è impedito, anche dopo più reload', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await save(tester);
    await reload(tester);
    await reload(tester);
    expect(find.text('Look salvato'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
    // Un tocco sul pulsante disattivato non crea niente.
    await tester.tap(find.text('Look salvato'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(looks.all, hasLength(1));
  });

  testWidgets('salvataggio fallito: nessun look, il pulsante resta attivo e riprovando funziona', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    looks.failing = true;
    await save(tester);
    expect(find.text('Salvataggio non riuscito. Riprova.'), findsOneWidget);
    expect(find.text('Salva come look'), findsOneWidget);
    expect(saveEnabled(tester), isTrue);

    // Un reload dopo il fallimento non cambia niente (non c'è nessun look da controllare).
    await reload(tester);
    expect(saveEnabled(tester), isTrue);

    looks.failing = false;
    await save(tester);
    expect(looks.all, hasLength(1));
    expect(find.text('Look salvato'), findsOneWidget);
  });

  testWidgets('proposta diversa: il pulsante torna «Salva come look» e il nuovo salvataggio crea un secondo look',
      (tester) async {
    final wardrobe = MemoryWardrobe([
      garment('a', 'top', 'Maglia A', lastWornAt: '2026-11-01'),
      garment('a2', 'top', 'Maglia A2'),
      garment('b', 'bottom', 'Jeans B'),
      garment('c', 'shoes', 'Scarpe C'),
    ]);
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    // La proposta preferisce la maglia mai messa.
    expect(find.text('Maglia A2'), findsOneWidget);
    await save(tester);
    expect(find.text('Look salvato'), findsOneWidget);

    // Ora la maglia A2 è stata messa: la proposta cambia e il primo look esiste ancora.
    wardrobe.items['a2'] = garment('a2', 'top', 'Maglia A2', lastWornAt: '2026-12-09');
    await reload(tester);
    expect(find.text('Maglia A'), findsOneWidget);
    expect(find.text('Salva come look'), findsOneWidget);
    expect(saveEnabled(tester), isTrue);

    await save(tester);
    expect(looks.all, hasLength(2));
    expect(find.text('Look salvato'), findsOneWidget);
  });

  testWidgets('reload con il meteo ancora fresco: nessuna chiamata in più a meteo e posizione', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    final weather = FakeWeather(hotWeather);
    final location = FakeLocation(const LocationResult.ok(41.9, 12.5));
    await pumpStylist(
      tester,
      wardrobe,
      fakeServices(
        looks: looks,
        weather: weather,
        location: location,
        settings: MemorySettings({SettingsRepository.weatherSourceKey: 'posizione'}),
      ),
    );
    await save(tester);
    expect(weather.calls, hasLength(1));
    expect(location.asked, [false]);

    await looks.deleteLook(looks.all.single.id);
    await reload(tester);
    await reload(tester);
    expect(find.text('Salva come look'), findsOneWidget);
    expect(weather.calls, hasLength(1));
    expect(location.asked, [false]);
  });

  testWidgets('senza look salvato il reload non legge i look', (tester) async {
    final wardrobe = closet();
    final looks = _SlowGetLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await reload(tester);
    expect(looks.gets, 0);
    await save(tester);
    await reload(tester);
    expect(looks.gets, 1);
  });

  testWidgets('lettura del look che fallisce: il pulsante non cambia, nessuna eccezione; poi si riprende', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await save(tester);
    final id = looks.all.single.id;

    looks.failing = true;
    await reload(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Look salvato'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);

    // Cancellato mentre il database non rispondeva: appena risponde il pulsante si riattiva.
    looks.failing = false;
    await looks.deleteLook(id);
    await reload(tester);
    expect(find.text('Salva come look'), findsOneWidget);
  });

  testWidgets('look rinominato o messo tra i preferiti: resta «Look salvato»', (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await save(tester);
    final id = looks.all.single.id;
    expect(await looks.updateLook(id, title: 'Un altro nome', favourite: true), isTrue);
    await reload(tester);
    expect(find.text('Look salvato'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
    expect(looks.all, hasLength(1));
  });

  testWidgets('schermata chiusa durante il controllo del look: nessun setState dopo dispose', (tester) async {
    final wardrobe = closet();
    final looks = _SlowGetLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await save(tester);
    await looks.deleteLook(looks.all.single.id);

    looks.gate = Completer<void>();
    final pending = stateOf(tester).reload();
    await tester.pump();
    await tester.pump();
    expect(looks.gets, 1, reason: 'il reload è fermo dentro getLook');

    await tester.pumpWidget(const SizedBox());
    looks.gate!.complete();
    await pending;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('schermata chiusa mentre la lettura del look sta per fallire: nessuna eccezione', (tester) async {
    final wardrobe = closet();
    final looks = _SlowGetLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await save(tester);

    looks.gate = Completer<void>();
    final pending = stateOf(tester).reload();
    await tester.pump();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    looks.failing = true;
    looks.gate!.complete();
    await pending;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('due reload ravvicinati dopo la cancellazione: stato coerente, un solo salvataggio possibile',
      (tester) async {
    final wardrobe = closet();
    final looks = MemoryLooks(wardrobe);
    await pumpStylist(tester, wardrobe, fakeServices(looks: looks, settings: MemorySettings(noWeather)));
    await save(tester);
    await looks.deleteLook(looks.all.single.id);

    final first = stateOf(tester).reload();
    final second = stateOf(tester).reload();
    await Future.wait([first, second]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Salva come look'), findsOneWidget);
    await save(tester);
    expect(looks.all, hasLength(1));
  });
}
