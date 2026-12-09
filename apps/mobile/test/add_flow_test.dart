import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dressit/api.dart';
import 'package:dressit/app.dart';
import 'package:dressit/models.dart';
import 'package:dressit/photo_quality.dart';
import 'package:dressit/screens/add.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fixtures.dart';

/// Un PNG valido di 1×1 pixel: nessuna foto vera nei test.
final Uint8List png =
    base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// Colore segnaposto restituito dal controllo finto della qualità.
const placeholder = 0xFF336699;

PhotoQualityResult quality({List<String> issues = const []}) => PhotoQualityResult(
      width: 1600,
      height: 1600,
      brightness: 120,
      sharpness: 200,
      issues: issues,
      dominantColor: placeholder,
    );

Future<List<Uint8List>> onePhoto({required bool camera}) async => [png];

Future<PhotoQualityResult> goodQuality(Uint8List bytes) async => quality();

/// La PATCH restituisce il capo con i campi ricevuti, come il server.
http.Response echoPatch(http.Request req) {
  final id = req.url.pathSegments.last;
  final body = jsonDecode(req.body) as Map<String, dynamic>;
  return http.Response(jsonEncode({'item': {...itemJson(id), ...body}}), 200);
}

/// API finta: l'armadio è vuoto, il resto lo decide [handler]. Ogni richiesta finisce in [log].
Api fakeApi(List<http.Request> log, Future<http.Response> Function(http.Request req) handler) => Api(
      tokens: MemoryTokenStore('tok'),
      retryDelays: const [],
      client: MockClient((req) async {
        log.add(req);
        if (req.method == 'GET' && req.url.path == '/items') return http.Response('{"items":[]}', 200);
        return handler(req);
      }),
    );

/// Caricamento riuscito: capi «1», «2»… con i nomi dati, nell'ordine.
Future<http.Response> Function(http.Request req) uploads(List<String> names) {
  var n = 0;
  return (req) async {
    if (req.method == 'POST' && req.url.path == '/items') {
      n++;
      return http.Response(jsonEncode({'item': itemJson('$n', name: names[n - 1])}), 201);
    }
    if (req.method == 'PATCH') return echoPatch(req);
    if (req.method == 'DELETE') return http.Response('', 204);
    return http.Response('{"error":"non trovato"}', 404);
  };
}

Iterable<http.Request> sent(List<http.Request> log, String method) => log.where((r) => r.method == method);

Future<void> pumpAdd(
  WidgetTester tester,
  Api api, {
  PhotoSource photos = onePhoto,
  PhotoQualityCheck checkQuality = goodQuality,
  VoidCallback? onOpenWardrobe,
}) async {
  // Schermo alto: editor e pulsanti in fondo visibili senza scorrere.
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final session = Session(api)
    ..user = const User(id: 'u1', email: 'a@b.it', displayName: 'Lorenzo', isAdmin: false, isGuest: false)
    ..loading = false;
  await tester.pumpWidget(Session.scope(
    session,
    child: MaterialApp(
      home: Scaffold(
        body: AddScreen(photos: photos, checkQuality: checkQuality, onOpenWardrobe: onOpenWardrobe),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

bool enabled(WidgetTester tester, String label) => tester
    .widget<ButtonStyleButton>(find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>()))
    .enabled;

void main() {
  testWidgets('la barra del flusso annuncia il passo corrente', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AddFlowProgress(step: 1))));
    expect(find.bySemanticsLabel('Passo 2 di 3: Controlla'), findsOneWidget);
    expect(find.text('Passo 2 di 3 · Controlla'), findsOneWidget);
  });

  testWidgets('foto dalla fotocamera: analisi, nome corretto, salvataggio e di nuovo il passo 1', (tester) async {
    final log = <http.Request>[];
    final upload = Completer<http.Response>();
    final api = fakeApi(log, (req) {
      if (req.method == 'POST') return upload.future;
      if (req.method == 'PATCH') return Future.value(echoPatch(req));
      return Future.value(http.Response('{"error":"non trovato"}', 404));
    });
    await pumpAdd(tester, api);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);

    await tester.tap(find.text('Scatta foto'));
    // La rotellina gira finché il caricamento non finisce: niente pumpAndSettle.
    await tester.pump();
    await tester.pump();
    expect(find.text('Passo 2 di 3 · Controlla'), findsOneWidget);
    expect(find.text('L\'AI sta analizzando il capo…'), findsOneWidget);
    expect(enabled(tester, 'Salva'), isFalse);
    expect(enabled(tester, 'Scarta capo'), isFalse);

    upload.complete(http.Response(jsonEncode({'item': itemJson('1', name: 'Maglia')}), 201));
    await tester.pumpAndSettle();
    expect(find.text('L\'AI sta analizzando il capo…'), findsNothing);
    expect(find.widgetWithText(TextField, 'Maglia'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Maglia'), 'Maglione rosso');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    final patch = sent(log, 'PATCH').single;
    expect(patch.url.path, '/items/1');
    expect((jsonDecode(patch.body) as Map<String, dynamic>)['name'], 'Maglione rosso');

    expect(find.text('Passo 3 di 3 · Fatto'), findsOneWidget);
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('1 capo aggiunto all\'armadio'), findsOneWidget);
    expect(find.text('Maglione rosso'), findsOneWidget);

    await tester.tap(find.text('Aggiungi altri capi'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(find.text('Scatta foto'), findsOneWidget);
  });

  testWidgets('salvare senza modifiche non manda la PATCH', (tester) async {
    final log = <http.Request>[];
    await pumpAdd(tester, fakeApi(log, uploads(['Maglia'])));
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Maglia'), findsOneWidget);

    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(sent(log, 'PATCH'), isEmpty);
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('Maglia'), findsOneWidget);
  });

  testWidgets('due foto dalla galleria: si tiene la prima, si scarta la seconda', (tester) async {
    final log = <http.Request>[];
    await pumpAdd(
      tester,
      fakeApi(log, uploads(['Giacca', 'Camicia'])),
      photos: ({required bool camera}) async => [png, png],
    );
    await tester.tap(find.text('Dalla galleria'));
    await tester.pumpAndSettle();
    expect(sent(log, 'POST'), hasLength(2));
    expect(find.text('Capo 1 di 2'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Giacca'), findsOneWidget);

    await tester.tap(find.text('Salva e continua'));
    await tester.pumpAndSettle();
    expect(find.text('Capo 2 di 2'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Camicia'), findsOneWidget);
    expect(find.text('Salva'), findsOneWidget);

    await tester.tap(find.text('Scarta capo'));
    await tester.pumpAndSettle();
    expect(find.text('Scartare il capo?'), findsOneWidget);
    expect(find.text('L\'AI l\'ha già aggiunto all\'armadio: scartandolo lo togli.'), findsOneWidget);
    await tester.tap(find.text('Scarta'));
    await tester.pumpAndSettle();

    expect(sent(log, 'DELETE').map((r) => r.url.path), ['/items/2']);
    expect(sent(log, 'PATCH'), isEmpty);
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('1 capo aggiunto all\'armadio'), findsOneWidget);
    expect(find.text('Giacca'), findsOneWidget);
    expect(find.text('Camicia'), findsNothing);
  });

  testWidgets('caricamento non riuscito: «Riprova» rifà la richiesta, «Salta foto» torna al passo 1',
      (tester) async {
    final log = <http.Request>[];
    final api = fakeApi(log, (req) async {
      if (req.method == 'POST') return http.Response(jsonEncode({'error': 'Errore del server'}), 500);
      return http.Response('{"error":"non trovato"}', 404);
    });
    await pumpAdd(tester, api);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Errore del server'), findsOneWidget);
    expect(sent(log, 'POST'), hasLength(1));

    await tester.tap(find.text('Riprova'));
    await tester.pumpAndSettle();
    expect(sent(log, 'POST'), hasLength(2));
    expect(find.text('Errore del server'), findsOneWidget);

    await tester.tap(find.text('Salta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(find.text('Errore del server'), findsNothing);
  });

  testWidgets('foto da migliorare: «Scarta foto» non carica nulla, «Usa comunque» prosegue', (tester) async {
    final log = <http.Request>[];
    await pumpAdd(
      tester,
      fakeApi(log, uploads(['Maglia'])),
      checkQuality: (_) async => quality(issues: ['Foto mossa']),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Foto da migliorare'), findsOneWidget);
    expect(find.text('Foto mossa: rifarla?'), findsOneWidget);

    await tester.tap(find.text('Scarta foto'));
    await tester.pumpAndSettle();
    expect(sent(log, 'POST'), isEmpty);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);

    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usa comunque'));
    await tester.pumpAndSettle();
    expect(sent(log, 'POST'), hasLength(1));
    expect(find.text('Passo 2 di 3 · Controlla'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Maglia'), findsOneWidget);
  });

  testWidgets('salvataggio rifiutato: messaggio, resta il passo 2 con i campi come scritti', (tester) async {
    final log = <http.Request>[];
    final api = fakeApi(log, (req) async {
      if (req.method == 'POST') return http.Response(jsonEncode({'item': itemJson('1', name: 'Maglia')}), 201);
      if (req.method == 'PATCH') return http.Response(jsonEncode({'error': 'Nome troppo lungo'}), 400);
      return http.Response('{"error":"non trovato"}', 404);
    });
    await pumpAdd(tester, api);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Maglia'), 'Maglia nuova');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    expect(sent(log, 'PATCH'), hasLength(1));
    expect(find.text('Nome troppo lungo'), findsOneWidget);
    expect(find.text('Passo 2 di 3 · Controlla'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Maglia nuova'), findsOneWidget);
    expect(enabled(tester, 'Salva'), isTrue);
  });

  testWidgets('fotocamera non disponibile: avviso e si resta al passo 1', (tester) async {
    final log = <http.Request>[];
    await pumpAdd(
      tester,
      fakeApi(log, uploads(['Maglia'])),
      photos: ({required bool camera}) async => throw Exception('nessuna fotocamera'),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Fotocamera non disponibile.'), findsOneWidget);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
    expect(sent(log, 'POST'), isEmpty);
  });

  testWidgets('il colore segnaposto della foto resta sul capo dopo la PATCH', (tester) async {
    final log = <http.Request>[];
    await pumpAdd(tester, fakeApi(log, uploads(['Maglia'])));
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Maglia'), 'Maglia blu');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();

    expect(sent(log, 'PATCH'), hasLength(1));
    expect(find.text('Fatto!'), findsOneWidget);
    // La risposta del server non ha il colore: il riquadro della foto lo mostra comunque.
    expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(placeholder)), findsOneWidget);
  });

  testWidgets('il secondo capo si carica mentre si controlla il primo: attesa, poi l\'editor si riempie',
      (tester) async {
    final log = <http.Request>[];
    final second = Completer<http.Response>();
    var posts = 0;
    final api = fakeApi(log, (req) async {
      if (req.method == 'POST') {
        posts++;
        if (posts == 1) return http.Response(jsonEncode({'item': itemJson('1', name: 'Giacca')}), 201);
        return second.future;
      }
      return http.Response('{"error":"non trovato"}', 404);
    });
    await pumpAdd(tester, api, photos: ({required bool camera}) async => [png, png]);
    await tester.tap(find.text('Dalla galleria'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(sent(log, 'POST'), hasLength(2));
    expect(find.text('Capo 1 di 2'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Giacca'), findsOneWidget);

    await tester.tap(find.text('Salva e continua'));
    // Il secondo capo è ancora in caricamento: la rotellina gira, niente pumpAndSettle.
    await tester.pump();
    await tester.pump();
    expect(find.text('Capo 2 di 2'), findsOneWidget);
    expect(find.text('L\'AI sta analizzando il capo…'), findsOneWidget);
    expect(enabled(tester, 'Salva'), isFalse);
    expect(enabled(tester, 'Scarta capo'), isFalse);

    second.complete(http.Response(jsonEncode({'item': itemJson('2', name: 'Camicia')}), 201));
    await tester.pumpAndSettle();
    expect(find.text('L\'AI sta analizzando il capo…'), findsNothing);
    expect(find.widgetWithText(TextField, 'Camicia'), findsOneWidget);
    expect(enabled(tester, 'Salva'), isTrue);
  });

  testWidgets('due tocchi su «Salva» con la PATCH lenta mandano una sola PATCH', (tester) async {
    final log = <http.Request>[];
    final patch = Completer<http.Response>();
    final api = fakeApi(log, (req) {
      if (req.method == 'POST') {
        return Future.value(http.Response(jsonEncode({'item': itemJson('1', name: 'Maglia')}), 201));
      }
      if (req.method == 'PATCH') return patch.future;
      return Future.value(http.Response('{"error":"non trovato"}', 404));
    });
    await pumpAdd(tester, api);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Maglia'), 'Maglia lenta');
    await tester.pump();

    // Il secondo tocco arriva prima che la schermata si ricostruisca con il pulsante disattivato.
    await tester.tap(find.text('Salva'));
    await tester.tap(find.text('Salva'));
    await tester.pump();
    expect(sent(log, 'PATCH'), hasLength(1));

    patch.complete(echoPatch(sent(log, 'PATCH').single));
    await tester.pumpAndSettle();
    expect(sent(log, 'PATCH'), hasLength(1));
    expect(find.text('Fatto!'), findsOneWidget);
    expect(find.text('Maglia lenta'), findsOneWidget);
  });

  testWidgets('«Vai all\'armadio» apre l\'armadio e riporta al passo 1', (tester) async {
    final log = <http.Request>[];
    var opened = 0;
    await pumpAdd(tester, fakeApi(log, uploads(['Maglia'])), onOpenWardrobe: () => opened++);
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.text('Fatto!'), findsOneWidget);

    await tester.tap(find.text('Vai all\'armadio'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Passo 1 di 3 · Foto'), findsOneWidget);
  });

  testWidgets('«Rifai» chiede un\'altra foto e carica quella', (tester) async {
    final log = <http.Request>[];
    var picks = 0;
    var checks = 0;
    await pumpAdd(
      tester,
      fakeApi(log, uploads(['Maglia'])),
      photos: ({required bool camera}) async {
        picks++;
        return [png];
      },
      // La prima foto è mossa, la seconda va bene.
      checkQuality: (_) async => ++checks == 1 ? quality(issues: ['Foto mossa']) : quality(),
    );
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    expect(find.text('Foto da migliorare'), findsOneWidget);

    await tester.tap(find.text('Rifai'));
    await tester.pumpAndSettle();
    expect(picks, 2);
    expect(checks, 2);
    expect(find.text('Foto da migliorare'), findsNothing);
    expect(sent(log, 'POST'), hasLength(1));
    expect(find.text('Passo 2 di 3 · Controlla'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Maglia'), findsOneWidget);
  });

  testWidgets('con il nome vuoto «Salva» è disattivato e non parte la PATCH', (tester) async {
    final log = <http.Request>[];
    await pumpAdd(tester, fakeApi(log, uploads(['Maglia'])));
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Maglia'), '   ');
    await tester.pump();
    expect(find.text('Il nome non può essere vuoto.'), findsOneWidget);
    expect(enabled(tester, 'Salva'), isFalse);

    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(sent(log, 'PATCH'), isEmpty);
    expect(find.text('Passo 2 di 3 · Controlla'), findsOneWidget);
  });

  testWidgets('una modifica annullata (testo cambiato e rimesso uguale) non manda la PATCH', (tester) async {
    final log = <http.Request>[];
    await pumpAdd(tester, fakeApi(log, uploads(['Maglia'])));
    await tester.tap(find.text('Scatta foto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Maglia'), 'Altro nome');
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'Altro nome'), 'Maglia');
    await tester.pump();

    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(sent(log, 'PATCH'), isEmpty);
    expect(find.text('Fatto!'), findsOneWidget);
  });
}
