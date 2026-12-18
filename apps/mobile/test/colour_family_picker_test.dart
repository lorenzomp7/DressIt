// Il selettore «Colore principale»: nel passo «Controlla» di Aggiungi e nella scheda del capo.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/add/review_form.dart';
import 'package:dressit/screens/item.dart';
import 'package:dressit/stylist/colour_harmony.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';

/// Il colore segnaposto di un rosso (come lo darebbe la foto).
const _redPhoto = 0xFFB83030;

Item _noColours({int? dominant}) =>
    Item.fromJson({...itemJson('1', name: 'Maglione'), 'colors': const <String>[]}).copyWith(dominantColor: dominant);

class _FormHost extends StatefulWidget {
  const _FormHost({required this.draft, required this.colours});
  final Item draft;
  final TextEditingController colours;

  @override
  State<_FormHost> createState() => _FormHostState();
}

class _FormHostState extends State<_FormHost> {
  late Item draft = widget.draft;
  final name = TextEditingController(text: 'Maglione');
  final subcategory = TextEditingController();
  final material = TextEditingController();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: AddReviewForm(
            draft: draft,
            name: name,
            subcategory: subcategory,
            colors: widget.colours,
            material: material,
            enabled: true,
            onChanged: (d) => setState(() => draft = d),
            onWarmthChanged: (_) {},
          ),
        ),
      );
}

Future<TextEditingController> _pumpForm(WidgetTester tester, Item draft, {String colours = ''}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final controller = TextEditingController(text: colours);
  addTearDown(controller.dispose);
  await tester.pumpWidget(MaterialApp(home: _FormHost(draft: draft, colours: controller)));
  await tester.pumpAndSettle();
  return controller;
}

Finder _dot(String label) => find.bySemanticsLabel('Colore principale: $label');

Matcher _dotSemantics(String label, {required bool selected}) =>
    isSemantics(label: 'Colore principale: $label', isSelected: selected, isButton: true);

void main() {
  testWidgets('passo Controlla: il colore dalla foto è evidenziato ma il campo «Colori» resta vuoto', (tester) async {
    final handle = tester.ensureSemantics();
    final colours = await _pumpForm(tester, _noColours(dominant: _redPhoto));
    expect(find.text('COLORE PRINCIPALE'), findsOneWidget);
    expect(find.textContaining('Dalla foto: rosso'), findsOneWidget);
    expect(tester.getSemantics(_dot('rosso')), _dotSemantics('rosso', selected: false));
    expect(tester.getSemantics(_dot('blu')), _dotSemantics('blu', selected: false));
    expect(colours.text, isEmpty);
    handle.dispose();
  });

  testWidgets('passo Controlla: un tocco su «blu» scrive «blu»; con «rosso, bianco» diventa «blu, bianco»', (tester) async {
    final empty = await _pumpForm(tester, _noColours());
    await tester.ensureVisible(find.byTooltip('blu'));
    await tester.tap(find.byTooltip('blu'));
    await tester.pumpAndSettle();
    expect(empty.text, 'blu');
    expect(find.text('Scelto: blu'), findsOneWidget);
  });

  testWidgets('passo Controlla: «rosso, bianco» + blu', (tester) async {
    final colours = await _pumpForm(tester, _noColours(), colours: 'rosso, bianco');
    await tester.ensureVisible(find.byTooltip('blu'));
    await tester.tap(find.byTooltip('blu'));
    await tester.pumpAndSettle();
    expect(colours.text, 'blu, bianco');
  });

  testWidgets('scheda del capo: stesso comportamento e il salvataggio scrive il colore principale per primo',
      (tester) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = MemoryWardrobe([_noColours(dominant: _redPhoto)]);
    await tester.pumpWidget(WardrobeScope.scope(
      w,
      child: MaterialApp(home: ItemScreen(itemId: '1', now: () => DateTime(2026, 12, 11, 9, 30))),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dalla foto: rosso'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('verde'));
    await tester.tap(find.byTooltip('verde'));
    await tester.pumpAndSettle();
    expect(find.text('Scelto: verde'), findsOneWidget);
    await tester.tap(find.text('Salva modifiche'));
    await tester.pumpAndSettle();
    expect(w.items['1']!.colors.first, 'verde');
  });

  testWidgets('semantica «Colore principale: blu» selezionato; aree di tocco e contrasto a norma', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpForm(tester, _noColours(), colours: 'blu');
    expect(_dot('blu'), findsOneWidget);
    expect(tester.getSemantics(_dot('blu')), _dotSemantics('blu', selected: true));
    expect(find.text('Scelto: blu'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('la spunta ha contrasto almeno 3:1 con ogni colore (bianco o nero, il migliore)', (tester) async {
    double contrast(Color a, Color b) {
      final l1 = a.computeLuminance(), l2 = b.computeLuminance();
      return (l1 > l2 ? l1 + 0.05 : l2 + 0.05) / (l1 > l2 ? l2 + 0.05 : l1 + 0.05);
    }

    for (final family in ColourFamily.values) {
      await _pumpForm(tester, _noColours(), colours: family.label);
      final tick = tester.widget<Icon>(find.descendant(of: find.byTooltip(family.label), matching: find.byIcon(Icons.check)));
      expect(contrast(tick.color!, Color(family.argb)), greaterThanOrEqualTo(3), reason: family.label);
    }
  });

  testWidgets('semantica: «selezionato» solo per il colore salvato, non per il suggerimento dalla foto', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpForm(tester, _noColours(dominant: _redPhoto));
    expect(tester.getSemantics(_dot('rosso')), _dotSemantics('rosso', selected: false));
    handle.dispose();
  });

  test('la palette del selettore sono le 20 famiglie', () {
    expect(ColourFamily.values.length, 20);
  });
}
