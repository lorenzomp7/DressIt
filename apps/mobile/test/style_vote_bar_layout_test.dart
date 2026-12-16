// Barra del voto di stile su schermo stretto (320 px) e con testo molto grande: niente overflow, pulsanti
// di almeno 48x48, scheda dei motivi raggiungibile. Dati sintetici.
import 'package:dressit/models.dart';
import 'package:dressit/widgets/style_vote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

StyleVote _vote({required bool liked}) => StyleVote(
      id: 'v1',
      lookId: null,
      itemIds: const ['a'],
      liked: liked,
      reasons: liked ? const {} : {StyleReason.colori},
      votedOn: '2026-12-11',
      createdAt: '2026-12-11T09:00:00Z',
    );

Future<void> _pump(WidgetTester tester, StyleVote? vote, double textScale, {bool showPairsHint = false}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final bar = Padding(
    padding: const EdgeInsets.all(16),
    child: StyleVoteBar(vote: vote, showPairsHint: showPairsHint, onChanged: (_, __) async {}),
  );
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
    home: Scaffold(
      // Con l'invito il testo a capo, a x2, supera i 640 px di altezza: le schermate vere scorrono.
      body: showPairsHint ? SingleChildScrollView(child: bar) : bar,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    for (final vote in [null, _vote(liked: true), _vote(liked: false)]) {
      testWidgets('320 px, testo x$scale, voto ${vote == null ? "assente" : vote.liked ? "positivo" : "negativo"}: '
          'nessun overflow e pulsanti da 48 px', (tester) async {
        await _pump(tester, vote, scale);
        expect(tester.takeException(), isNull);
        for (final tooltip in ['Mi piace', 'Non mi piace']) {
          final size = tester.getSize(find.widgetWithIcon(IconButton, tooltip == 'Mi piace'
              ? (vote != null && vote.liked ? Icons.thumb_up : Icons.thumb_up_outlined)
              : (vote != null && !vote.liked ? Icons.thumb_down : Icons.thumb_down_outlined)));
          expect(size.width, greaterThanOrEqualTo(48), reason: tooltip);
          expect(size.height, greaterThanOrEqualTo(48), reason: tooltip);
        }
      });
    }
  }

  testWidgets('320 px, testo x2: la scheda dei motivi si apre, i sei motivi sono visibili scorrendo, senza overflow',
      (tester) async {
    await _pump(tester, null, 2.0);
    await tester.tap(find.byTooltip('Non mi piace'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final reason in StyleReason.values) {
      await tester.ensureVisible(find.widgetWithText(FilterChip, reason.label));
    }
    await tester.ensureVisible(find.text('Salva'));
    expect(find.text('Annulla'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('320 px, testo x$scale, con l\'invito delle coppie: nessun overflow, pulsanti da 48 px, testo in semantica',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _vote(liked: false), scale, showPairsHint: true);
      expect(tester.takeException(), isNull);
      for (final icon in [Icons.thumb_up_outlined, Icons.thumb_down]) {
        final size = tester.getSize(find.widgetWithIcon(IconButton, icon));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      expect(find.byKey(const ValueKey('invito-coppie-vietate')), findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp('coppie di capi che non vuoi mai insieme')), findsOneWidget);
      semantics.dispose();
    });
  }
}
