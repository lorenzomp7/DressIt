// Lo stylist con un autore di frasi finto (Gemini Nano): testo e didascalia, ripiego, risposta superata.
import 'dart:async';
import 'dart:convert';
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
  final List<ProposalTextInput> inputs = [];
  final List<Completer<String>> pending = [];
  @override
  Future<String> intro(ProposalTextInput input) {
    inputs.add(input);
    final c = Completer<String>();
    pending.add(c);
    return c.future;
  }
}

Item _g(String id, String category) => Item.fromJson({
      ...itemJson(id, category: category, name: 'Capo $id', warmth: 3),
      'colors': const <String>[],
    });

const _fixed = 'Ti propongo questi capi, tra quelli che metti da più tempo.';
const _nanoText = 'Una proposta comoda e ordinata per oggi.';
const _caption = 'Scritto da Gemini Nano sul telefono';

Future<void> _pump(WidgetTester tester, StylistWriter writer, {Map<String, String>? settings, FakeWeather? weather}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final items = [
    for (var i = 1; i <= 3; i++) _g('t$i', 'top'),
    for (var i = 1; i <= 3; i++) _g('b$i', 'bottom'),
    _g('s1', 'shoes'),
    _g('s2', 'shoes'),
  ];
  await tester.pumpWidget(WardrobeScope.scope(
    MemoryWardrobe(items),
    child: ServicesScope(
      services: fakeServices(
        settings: MemorySettings(settings ?? {SettingsRepository.weatherSourceKey: 'nessuna'}),
        weather: weather,
        stylistWriter: writer,
      ),
      child: MaterialApp(home: Scaffold(body: StylistScreen(onAddItems: () {}, random: Random(7)))),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.state<StylistScreenState>(find.byType(StylistScreen)).reload();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('con Nano: prima il testo fisso, poi il testo di Nano con la didascalia', (tester) async {
    final writer = _Writer();
    await _pump(tester, writer);
    expect(find.text(_fixed), findsOneWidget);
    expect(find.text(_caption), findsNothing);
    writer.pending.last.complete(_nanoText);
    await tester.pumpAndSettle();
    expect(find.text(_nanoText), findsOneWidget);
    expect(find.text(_fixed), findsNothing);
    expect(find.text(_caption), findsOneWidget);
  });

  testWidgets('se l\'autore restituisce il testo fisso non c\'è didascalia', (tester) async {
    final writer = _Writer();
    await _pump(tester, writer);
    writer.pending.last.complete(_fixed);
    await tester.pumpAndSettle();
    expect(find.text(_fixed), findsOneWidget);
    expect(find.text(_caption), findsNothing);
  });

  testWidgets('una risposta arrivata dopo «Mescola» si ignora', (tester) async {
    final writer = _Writer();
    await _pump(tester, writer);
    final button = find.text('Mescola');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Ti propongo un\'altra combinazione con i capi adatti di oggi.'), findsOneWidget);
    // La risposta della proposta di prima arriva ora: non si vede.
    writer.pending.first.complete(_nanoText);
    await tester.pumpAndSettle();
    expect(find.text(_nanoText), findsNothing);
    expect(find.text(_caption), findsNothing);
    expect(find.text('Ti propongo un\'altra combinazione con i capi adatti di oggi.'), findsOneWidget);
  });

  testWidgets('il testo non include luogo né coordinate; con meteo ci sono i numeri', (tester) async {
    final writer = _Writer();
    await _pump(
      tester,
      writer,
      settings: {
        SettingsRepository.weatherSourceKey: 'citta',
        SettingsRepository.weatherCityKey: jsonEncode({'name': 'Milano', 'lat': 45.46, 'lon': 9.19}),
      },
      weather: FakeWeather(coldWeather),
    );
    expect(writer.inputs, isNotEmpty);
    final input = writer.inputs.last;
    expect(input.feelsC, 6);
    expect(input.minC, 3);
    expect(input.maxC, 9);
    final prompt = nanoPrompt(input);
    expect(prompt, isNot(contains('Milano')));
    expect(prompt, isNot(contains('45.46')));
    expect(prompt, isNot(contains('9.19')));
  });

  testWidgets('con le sole regole (default) non c\'è nessuna didascalia e il testo è quello di sempre', (tester) async {
    await _pump(tester, const RuleStylist());
    expect(find.text(_fixed), findsOneWidget);
    expect(find.text(_caption), findsNothing);
  });
}
