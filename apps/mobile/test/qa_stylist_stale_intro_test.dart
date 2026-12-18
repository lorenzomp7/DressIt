// QA: la frase di Gemini Nano arrivata in ritardo per una proposta superata (proposta cambiata) non deve
// coprire quella nuova. Autore di frasi finto, nessun telefono.
import 'dart:async';
import 'dart:math';

import 'package:dressit/ai/stylist_writer.dart';
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/stylist.dart';
import 'package:dressit/storage/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

class _Writer implements StylistWriter {
  final List<Completer<String>> pending = [];
  @override
  Future<String> intro(ProposalTextInput input) {
    final c = Completer<String>();
    pending.add(c);
    return c.future;
  }
}

Item _g(String id, String category) => Item.fromJson({
      ...itemJson(id, category: category, name: 'Capo $id', warmth: 3),
      'colors': const <String>[],
    });

void main() {
  testWidgets('con il capo da abbinare cambiato, la risposta vecchia arrivata per ultima non sostituisce la nuova', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final items = [
      for (var i = 1; i <= 3; i++) _g('t$i', 'top'),
      for (var i = 1; i <= 3; i++) _g('b$i', 'bottom'),
      _g('s1', 'shoes'),
    ];
    final writer = _Writer();
    final wardrobe = MemoryWardrobe(items);
    final services = fakeServices(
      settings: MemorySettings({SettingsRepository.weatherSourceKey: 'nessuna'}),
      stylistWriter: writer,
    );
    Widget app(String? requiredId) => WardrobeScope.scope(
          wardrobe,
          child: ServicesScope(
            services: services,
            child: MaterialApp(
              home: Scaffold(body: StylistScreen(onAddItems: () {}, random: Random(7), requiredItemId: requiredId)),
            ),
          ),
        );
    await tester.pumpWidget(app(null));
    await tester.pumpAndSettle();
    final state = tester.state<StylistScreenState>(find.byType(StylistScreen));
    await state.reload();
    await tester.pumpAndSettle();
    final first = writer.pending.length;
    expect(first, greaterThan(0));

    // Cambia il capo da abbinare: la proposta è un'altra e la richiesta di prima è superata.
    await tester.pumpWidget(app('t1'));
    await state.reload();
    await tester.pumpAndSettle();
    expect(writer.pending.length, greaterThan(first), reason: 'una proposta diversa deve dare una nuova richiesta');

    writer.pending.last.complete('Frase nuova.');
    await tester.pumpAndSettle();
    expect(find.text('Frase nuova.'), findsOneWidget);
    for (final old in writer.pending.take(first)) {
      old.complete('Frase vecchia.');
    }
    await tester.pumpAndSettle();
    expect(find.text('Frase vecchia.'), findsNothing);
    expect(find.text('Frase nuova.'), findsOneWidget);
  });
}
