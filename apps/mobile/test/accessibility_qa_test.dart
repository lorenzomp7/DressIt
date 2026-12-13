// QA del Punto 61: casi limite della descrizione, tutte le foto, animazioni ridotte e guideline su altre
// schermate. Dati sintetici.
import 'dart:io';

import 'package:dressit/app.dart';
import 'package:dressit/item_description.dart';
import 'package:dressit/models.dart';
import 'package:dressit/screens/wardrobe_review.dart';
import 'package:dressit/widgets/item_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

Item make({
  String name = '',
  String subcategory = '',
  String category = 'top',
  List<String> colors = const [],
  String pattern = '',
  String material = '',
}) =>
    Item.fromJson({
      ...itemJson('1', category: category),
      'name': name,
      'subcategory': subcategory,
      'colors': colors,
      'pattern': pattern,
      'material': material,
    });

bool wellFormed(String s) {
  for (var i = 0; i < s.length; i++) {
    final u = s.codeUnitAt(i);
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 >= s.length) return false;
      final n = s.codeUnitAt(i + 1);
      if (n < 0xDC00 || n > 0xDFFF) return false;
      i++;
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      return false;
    }
  }
  return true;
}

void main() {
  group('descrizione: casi limite', () {
    test('campi solo di spazi o colori vuoti sono come assenti', () {
      expect(itemPhotoDescription(make(name: '   ', subcategory: '\n\t', colors: ['', '  '], material: ' ', pattern: ' ')),
          'Capo da sopra');
    });

    test('nome molto lungo senza Tipo: tagliato a 40 caratteri', () {
      final text = itemPhotoDescription(make(name: 'x' * 300, colors: ['blu']));
      expect(text, 'X${'x' * 39} blu');
    });

    test('colori vuoti in mezzo non rubano un posto ai primi tre', () {
      expect(itemPhotoDescription(make(subcategory: 'maglione', colors: ['', 'blu', ' ', 'rosso', 'verde', 'nero'])),
          'Maglione blu, rosso e verde');
    });

    test('un emoji al limite dei 40 caratteri non lascia mezza coppia surrogata', () {
      final text = itemPhotoDescription(make(subcategory: 'maglione', material: '${'a' * 39}😀😀'));
      expect(wellFormed(text), isTrue, reason: 'testo con surrogato spezzato: ${text.codeUnits.last.toRadixString(16)}');
      // Il 40° carattere è l'emoji intero: 39 'a' + 😀, il secondo emoji è tagliato.
      expect(text, 'Maglione di ${'a' * 39}😀');
    });

    test('esattamente 40 rune (anche con emoji) non è tagliato; 41 sì', () {
      final exact = '${'a' * 38}😀😀'; // 40 rune, 42 unità UTF-16
      expect(itemPhotoDescription(make(subcategory: 'maglione', material: exact)), 'Maglione di $exact');
      final over = itemPhotoDescription(make(subcategory: 'maglione', material: '${exact}b'));
      expect(over, 'Maglione di $exact');
    });

    test('il taglio che cade su uno spazio non lascia spazi in coda', () {
      final text = itemPhotoDescription(make(subcategory: 'maglione', material: '${'a' * 39} bbb'));
      expect(text, 'Maglione di ${'a' * 39}');
    });

    test('emoji composto ZWJ tagliato a metà: resta UTF-16 valido', () {
      final family = '\u{1F468}‍\u{1F469}‍\u{1F467}'; // 5 rune
      final text = itemPhotoDescription(make(subcategory: 'maglione', material: '${'a' * 37}$family'));
      expect(wellFormed(text), isTrue);
      expect(text, 'Maglione di ${'a' * 37}\u{1F468}‍\u{1F469}');
    });

    test('categoria sconosciuta o vuota con dati: la testa resta quella dei dati', () {
      expect(itemPhotoDescription(make(category: '', subcategory: 'gilet')), 'Gilet');
      expect(itemPhotoDescription(make(category: '??', name: 'Mio', colors: ['blu'])), 'Mio blu');
    });
  });

  group('ItemImage', () {
    testWidgets('foto con indirizzo vuoto: l\'etichetta c\'è comunque ed è un\'immagine', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ItemImage(url: '', label: 'Scarpe nere'))));
      expect(find.bySemanticsLabel('Scarpe nere'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('foto che non si carica: l\'etichetta resta', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: SizedBox(width: 50, height: 50, child: ItemImage(url: '/non/esiste.jpg', label: 'Borsa rossa')))));
      await tester.pump();
      expect(find.bySemanticsLabel('Borsa rossa'), findsOneWidget);
      handle.dispose();
    });
  });

  testWidgets('riordino: la foto della scheda ha la descrizione completa', (tester) async {
    final handle = tester.ensureSemantics();
    final items = [Item.fromJson(itemJson('1', name: 'Maglione blu', lastWornAt: '2000-01-10'))];
    await tester.pumpWidget(WardrobeScope.scope(
      MemoryWardrobe(items),
      child: MaterialApp(home: WardrobeReviewScreen(items: items, now: () => DateTime(2026, 12, 13, 10))),
    ));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Maglione blu: maglione blu e bianco di lana, tinta unita'), findsOneWidget);
    handle.dispose();
  });

  test('ogni showModalBottomSheet e showDialog del codice passa lo stile «riduci animazioni»', () {
    final call = RegExp(r'show(ModalBottomSheet|Dialog)\s*<[^>]*>\s*\(|show(ModalBottomSheet|Dialog)\s*\(');
    final offenders = <String>[];
    var found = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final text = f.readAsStringSync();
      for (final m in call.allMatches(text)) {
        found++;
        // Il testo della chiamata, fino alla parentesi che la chiude.
        var depth = 0;
        var end = m.end - 1;
        for (var i = m.end - 1; i < text.length; i++) {
          if (text[i] == '(') depth++;
          if (text[i] == ')') {
            depth--;
            if (depth == 0) {
              end = i;
              break;
            }
          }
        }
        final body = text.substring(m.start, end);
        final needed = m.group(1) == 'Dialog' || m.group(0)!.startsWith('showDialog') ? 'animationStyle:' : 'sheetAnimationStyle:';
        if (!body.contains(needed) || !body.contains('reducedMotionStyle(')) offenders.add('${f.path}: ${m.group(0)}');
      }
    }
    expect(found, greaterThanOrEqualTo(10));
    expect(offenders, isEmpty);
  });

  testWidgets('con le animazioni ridotte tornare indietro è subito completo', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(DressItApp(wardrobe: MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]), services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Informazioni'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final first = tester.getRect(find.byType(Scaffold).first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getRect(find.byType(Scaffold).first), first);
    expect(first.topLeft, Offset.zero);
  });

  for (final brightness in Brightness.values) {
    testWidgets('tema ${brightness.name}: Informazioni, Impostazioni e Statistiche rispettano le guideline', (tester) async {
      final handle = tester.ensureSemantics();
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(DressItApp(
        wardrobe: MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]),
        services: fakeServices(),
      ));
      await tester.pumpAndSettle();
      for (final tip in ['Informazioni', 'Impostazioni', 'Statistiche']) {
        final button = find.byTooltip(tip);
        expect(button, findsOneWidget, reason: tip);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      handle.dispose();
    });
  }
}
