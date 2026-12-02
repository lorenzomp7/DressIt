import 'dart:convert';

import 'package:dressit/api.dart';
import 'package:dressit/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fixtures.dart';

/// Un'API finta: accesso, armadio con due capi, scheda del capo, regole vuote.
Api fakeApi(MemoryTokenStore tokens) => Api(
      tokens: tokens,
      retryDelays: const [],
      client: MockClient((req) async {
        final path = req.url.path;
        if (path == '/health') return http.Response('{"status":"ok"}', 200);
        if (path == '/auth/login') {
          return http.Response(
              jsonEncode({
                'token': 'tok',
                'user': {'id': 'u1', 'email': 'a@b.it', 'displayName': 'Lorenzo', 'isAdmin': false, 'isGuest': false},
              }),
              200);
        }
        if (path == '/items') {
          return http.Response(
              jsonEncode({
                'items': [itemJson('1', name: 'Maglione blu'), itemJson('2', category: 'shoes', name: 'Sneaker')],
              }),
              200);
        }
        if (path == '/items/1') return http.Response(jsonEncode({'item': itemJson('1', name: 'Maglione blu')}), 200);
        if (path == '/mismatch-rules') return http.Response(jsonEncode({'rules': [], 'limit': 100}), 200);
        return http.Response('{"error":"non trovato"}', 404);
      }),
    );

void main() {
  testWidgets('dal login all\'armadio, filtro per categoria e scheda del capo', (tester) async {
    final tokens = MemoryTokenStore();
    await tester.pumpWidget(DressItApp(api: fakeApi(tokens)));
    await tester.pumpAndSettle();

    expect(find.text('Continua come ospite'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('email')), 'a@b.it');
    await tester.enterText(find.byKey(const Key('password')), 'segreta123');
    await tester.tap(find.text('Accedi'));
    await tester.pumpAndSettle();

    expect(tokens.token, 'tok');
    expect(find.text('Il tuo armadio'), findsOneWidget);
    expect(find.text('Ciao Lorenzo 👋'), findsOneWidget);
    expect(find.text('Maglione blu'), findsOneWidget);
    expect(find.text('Sneaker'), findsOneWidget);

    await tester.tap(find.text('Scarpe'));
    await tester.pumpAndSettle();
    expect(find.text('Maglione blu'), findsNothing);
    expect(find.text('Sneaker'), findsOneWidget);

    await tester.tap(find.text('Tutti (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maglione blu'));
    await tester.pumpAndSettle();
    // La scheda è una ListView: i widget sotto la foto (45 % dello schermo) si costruiscono solo
    // quando arrivano in vista, quindi prima di cercarli si scorre la lista della scheda. La lista si
    // cerca dalla ListView (l'armadio sotto è fuori scena), non da un suo figlio, che scorrendo sparisce.
    final scheda = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Salva modifiche'), 200, scrollable: scheda);
    expect(find.text('Salva modifiche'), findsOneWidget);
    // «Non abbinare con…» è sia il titolo della sezione sia il pulsante: si scorre fino al pulsante,
    // che è l'unico e sta sotto il titolo (un .first su un finder ancora vuoto lancerebbe un errore)
    await tester.scrollUntilVisible(find.widgetWithText(OutlinedButton, 'Non abbinare con…'), 200, scrollable: scheda);
    expect(find.text('Non abbinare con…'), findsWidgets);
  });

  testWidgets('con un token salvato si entra subito', (tester) async {
    final api = Api(
      tokens: MemoryTokenStore('vecchio'),
      retryDelays: const [],
      client: MockClient((req) async {
        if (req.url.path == '/auth/me') {
          return http.Response(
              jsonEncode({
                'user': {'id': 'g', 'email': null, 'displayName': null, 'isAdmin': false, 'isGuest': true},
                'token': 'rinnovato',
              }),
              200);
        }
        if (req.url.path == '/items') return http.Response('{"items":[]}', 200);
        return http.Response('{}', 200);
      }),
    );
    await tester.pumpWidget(DressItApp(api: api));
    await tester.pumpAndSettle();
    expect(find.text('Il tuo armadio è vuoto'), findsOneWidget);
    expect(find.text('Stai usando DressIt come ospite'), findsOneWidget);
    expect(await api.tokens.read(), 'rinnovato');
  });
}
