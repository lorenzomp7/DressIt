import 'package:dressit/widgets/item_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 120, height: 160, child: child))),
    );

/// Lo sfondo di ItemImage: il ColoredBox con il colore indicato.
Finder background(Color color) =>
    find.byWidgetPredicate((widget) => widget is ColoredBox && widget.color == color);

void main() {
  testWidgets('mentre la foto carica lo sfondo ha il colore segnaposto', (tester) async {
    await tester.pumpWidget(host(const ItemImage(url: 'https://example.invalid/carica.jpg', dominantColor: 0xFF336699)));
    expect(background(const Color(0xFF336699)), findsOneWidget);
    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
    expect(tester.getSize(background(const Color(0xFF336699))), const Size(120, 160));
  });

  testWidgets('senza colore segnaposto lo sfondo è il colore neutro del tema, con l\'icona', (tester) async {
    await tester.pumpWidget(host(const ItemImage(url: '')));
    final context = tester.element(find.byType(ItemImage));
    final neutral = Theme.of(context).colorScheme.surfaceContainerHighest;
    expect(background(neutral), findsOneWidget);
    expect(find.byIcon(Icons.checkroom_outlined), findsOneWidget);
  });

  testWidgets('la descrizione è letta come immagine anche senza foto e con un indirizzo https', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(const ItemImage(url: '', label: 'x')));
    expect(tester.getSemantics(find.bySemanticsLabel('x')), matchesSemantics(label: 'x', isImage: true));
    await tester.pumpWidget(host(const ItemImage(url: 'https://example.invalid/foto.jpg', label: 'x')));
    expect(tester.getSemantics(find.bySemanticsLabel('x')), matchesSemantics(label: 'x', isImage: true));
    handle.dispose();
  });

  testWidgets('percorso locale inesistente: restano lo sfondo e l\'icona della foto rotta', (tester) async {
    await tester.pumpWidget(host(const ItemImage(url: '/non/esiste/manca.jpg', dominantColor: 0xFF993333)));
    for (var i = 0; i < 20 && find.byIcon(Icons.broken_image_outlined).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(background(const Color(0xFF993333)), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<FileImage>());
  });

  testWidgets('un URI file: usa il file locale; gli indirizzi https la rete', (tester) async {
    await tester.pumpWidget(host(ItemImage(url: Uri.file('/non/esiste/uri.jpg').toString())));
    expect(tester.widget<Image>(find.byType(Image)).image, isA<FileImage>());
    await tester.pumpWidget(host(const ItemImage(url: 'https://example.invalid/foto.jpg')));
    expect(tester.widget<Image>(find.byType(Image)).image, isA<NetworkImage>());
  });

  testWidgets('se la foto non si carica restano lo sfondo e un\'icona', (tester) async {
    // Nei test di Flutter ogni richiesta HTTP risponde 400: la foto non si carica.
    await tester.pumpWidget(host(const ItemImage(url: 'https://example.invalid/errore.jpg', dominantColor: 0xFF993333)));
    for (var i = 0; i < 20 && find.byIcon(Icons.broken_image_outlined).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(background(const Color(0xFF993333)), findsOneWidget);
    expect(tester.getSize(background(const Color(0xFF993333))), const Size(120, 160));
  });
}
