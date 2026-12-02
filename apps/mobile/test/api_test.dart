import 'dart:convert';

import 'package:dressit/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fixtures.dart';

void main() {
  test('manda il token e legge i capi', () async {
    late http.BaseRequest seen;
    final api = Api(
      baseUrl: 'https://api.example/',
      tokens: MemoryTokenStore('tok'),
      client: MockClient((req) async {
        seen = req;
        return http.Response(jsonEncode({'items': [itemJson('1'), itemJson('2', category: 'shoes')]}), 200);
      }),
    );
    final items = await api.listItems();
    expect(seen.url.toString(), 'https://api.example/items');
    expect(seen.headers['Authorization'], 'Bearer tok');
    expect(items.map((i) => i.category), ['top', 'shoes']);
    expect(items.first.colors, ['blu', 'bianco']);
  });

  test('un errore dell\'API diventa ApiError con il messaggio del server; 401 con token esce', () async {
    var unauthorized = 0;
    final api = Api(
      tokens: MemoryTokenStore('tok'),
      client: MockClient((req) async => http.Response(jsonEncode({'error': 'Sessione scaduta'}), 401)),
    )..onUnauthorized = () => unauthorized++;
    await expectLater(api.listItems(), throwsA(isA<ApiError>().having((e) => e.message, 'message', 'Sessione scaduta')));
    expect(unauthorized, 1);
  });

  test('il server irraggiungibile si riprova, poi un errore chiaro', () async {
    var calls = 0;
    final api = Api(
      tokens: MemoryTokenStore(),
      retryDelays: const [Duration.zero, Duration.zero],
      client: MockClient((req) async {
        calls++;
        throw http.ClientException('connessione rifiutata');
      }),
    );
    await expectLater(api.listItems(), throwsA(isA<ApiError>().having((e) => e.status, 'status', 0)));
    expect(calls, 3);
  });

  test('la foto va come multipart nel campo image', () async {
    late http.Request seen;
    final api = Api(
      tokens: MemoryTokenStore('tok'),
      client: MockClient((req) async {
        seen = req;
        return http.Response(jsonEncode({'item': itemJson('9')}), 201);
      }),
    );
    final item = await api.uploadItem([1, 2, 3]);
    expect(item.id, '9');
    expect(seen.method, 'POST');
    expect(seen.headers['content-type'], startsWith('multipart/form-data'));
    expect(seen.body, contains('name="image"'));
    expect(seen.body, contains('image/jpeg'));
  });

  test('login restituisce token e utente', () async {
    final api = Api(
      tokens: MemoryTokenStore(),
      client: MockClient((req) async {
        expect(jsonDecode(req.body), {'email': 'a@b.it', 'password': 'segreta123'});
        return http.Response(
            jsonEncode({
              'token': 't1',
              'user': {'id': 'u1', 'email': 'a@b.it', 'displayName': 'Lorenzo', 'isAdmin': true, 'isGuest': false},
            }),
            200);
      }),
    );
    final r = await api.login('a@b.it', 'segreta123');
    expect(r.token, 't1');
    expect(r.user.isAdmin, isTrue);
    expect(r.user.displayName, 'Lorenzo');
  });
}
