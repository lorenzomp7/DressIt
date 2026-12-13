// TalkBack legge la descrizione costruita dai dati del capo su ogni foto. Dati sintetici.
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'memory_looks.dart';
import 'memory_wardrobe.dart';
import 'stylist_fakes.dart';

final description = RegExp('maglione blu e bianco di lana');

void main() {
  testWidgets('la descrizione della foto c\'è nella card, nella scheda, nel look e in «Oggi ho indossato»',
      (tester) async {
    final handle = tester.ensureSemantics();
    final wardrobe = MemoryWardrobe([Item.fromJson(itemJson('1', name: 'Maglione blu'))]);
    final looks = MemoryLooks(wardrobe);
    await looks.createLook(title: 'Serata', itemIds: ['1']);
    await tester.pumpWidget(DressItApp(wardrobe: wardrobe, services: fakeServices(looks: looks)));
    await tester.pumpAndSettle();

    // Card dell'armadio.
    expect(find.bySemanticsLabel(description), findsWidgets);

    // «Oggi ho indossato».
    await tester.tap(find.byTooltip('Oggi ho indossato'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(description), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Scheda del capo.
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(description), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Riga del look.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Look')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Serata'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(description), findsWidgets);
    handle.dispose();
  });
}
