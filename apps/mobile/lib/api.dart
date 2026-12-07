import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Indirizzo dell'API: lo passa la compilazione (`--dart-define=API_URL=...`); il workflow mobile.yml
/// non lo passa più (la VM non c'è più). Senza, l'API in locale per lo sviluppo con l'emulatore Android.
const String apiUrlFromBuild = String.fromEnvironment('API_URL');
const String defaultApiUrl = apiUrlFromBuild == '' ? 'http://10.0.2.2:4000' : apiUrlFromBuild;

class ApiError implements Exception {
  const ApiError(this.message, this.status);
  final String message;

  /// 0 = server irraggiungibile.
  final int status;

  @override
  String toString() => message;
}

/// Dove resta il token di accesso fra un avvio e l'altro.
abstract class TokenStore {
  Future<String?> read();
  Future<void> write(String? token);
}

class PrefsTokenStore implements TokenStore {
  static const _key = 'dressit.token';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String? token) async {
    final prefs = await SharedPreferences.getInstance();
    if (token == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, token);
    }
  }
}

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.token]);
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String? t) async => token = t;
}

class AuthResult {
  const AuthResult(this.token, this.user);
  final String token;
  final User user;
}

class Api {
  Api({
    http.Client? client,
    TokenStore? tokens,
    String baseUrl = defaultApiUrl,
    this.retryDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 15),
    ],
  })  : _client = client ?? http.Client(),
        tokens = tokens ?? PrefsTokenStore(),
        baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), '');

  final http.Client _client;
  final TokenStore tokens;
  final String baseUrl;

  /// Attese fra un tentativo e l'altro quando il server non si raggiunge (un deploy che riavvia il
  /// container, una rete mobile ballerina), come la versione web.
  final List<Duration> retryDelays;

  /// Chiamato con un 401 quando c'era un token: l'app torna al login.
  void Function()? onUnauthorized;

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await call();
      } on SocketException {
        // riprova sotto
      } on http.ClientException {
        // riprova sotto
      } on TimeoutException {
        // riprova sotto
      }
      if (attempt >= retryDelays.length) {
        throw const ApiError('Impossibile contattare il server. Controlla la connessione e riprova.', 0);
      }
      await Future<void>.delayed(retryDelays[attempt]);
    }
  }

  Future<Map<String, String>> _headers({bool json = false}) async {
    final token = await tokens.read();
    return {
      if (token != null) 'Authorization': 'Bearer $token',
      if (json) 'Content-Type': 'application/json',
    };
  }

  Future<dynamic> _decode(http.Response res, {required bool hadToken}) async {
    if (res.statusCode == 204) return null;
    dynamic data;
    try {
      data = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      data = null;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      if (res.statusCode == 401 && hadToken) onUnauthorized?.call();
      final msg = data is Map && data['error'] is String ? data['error'] as String : 'Errore ${res.statusCode}';
      throw ApiError(msg, res.statusCode);
    }
    return data;
  }

  Future<dynamic> request(String method, String path, {Object? body}) async {
    final headers = await _headers(json: body != null);
    final hadToken = headers.containsKey('Authorization');
    final uri = Uri.parse('$baseUrl$path');
    final res = await _send(() {
      final req = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) req.body = jsonEncode(body);
      return _client.send(req).then(http.Response.fromStream).timeout(const Duration(seconds: 60));
    });
    return _decode(res, hadToken: hadToken);
  }

  /// Ping senza attesa all'avvio: l'API comincia a rispondere mentre si legge o si scrive.
  void wakeUp() {
    _client.get(Uri.parse('$baseUrl/health')).then((_) {}, onError: (_) {});
  }

  // ---- accesso

  AuthResult _auth(dynamic data) =>
      AuthResult('${data['token']}', User.fromJson(data['user'] as Map<String, dynamic>));

  Future<AuthResult> login(String email, String password) async =>
      _auth(await request('POST', '/auth/login', body: {'email': email, 'password': password}));

  Future<AuthResult> register(String email, String password, String? displayName) async => _auth(await request(
        'POST',
        '/auth/register',
        body: {'email': email, 'password': password, if (displayName != null) 'displayName': displayName},
      ));

  /// «Continua come ospite».
  Future<AuthResult> guest() async => _auth(await request('POST', '/auth/guest'));

  /// Un ospite crea un account e tiene l'armadio.
  Future<AuthResult> upgrade(String email, String password, String? displayName) async => _auth(await request(
        'POST',
        '/auth/upgrade',
        body: {'email': email, 'password': password, if (displayName != null) 'displayName': displayName},
      ));

  /// Per gli ospiti restituisce anche un token rinnovato.
  Future<(User, String?)> me() async {
    final data = await request('GET', '/auth/me');
    return (User.fromJson(data['user'] as Map<String, dynamic>), data['token'] as String?);
  }

  // ---- capi

  Future<List<Item>> listItems() async {
    final data = await request('GET', '/items');
    return (data['items'] as List).map((e) => Item.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Item> getItem(String id) async =>
      Item.fromJson((await request('GET', '/items/$id'))['item'] as Map<String, dynamic>);

  /// Carica una foto (JPEG): l'AI riconosce il capo e lo aggiunge all'armadio.
  Future<Item> uploadItem(List<int> jpeg, {String filename = 'capo.jpg'}) async {
    final headers = await _headers();
    final hadToken = headers.containsKey('Authorization');
    final res = await _send(() {
      final req = http.MultipartRequest('POST', Uri.parse('$baseUrl/items'))
        ..headers.addAll(headers)
        ..files.add(http.MultipartFile.fromBytes('image', jpeg, filename: filename, contentType: MediaType('image', 'jpeg')));
      return _client.send(req).then(http.Response.fromStream).timeout(const Duration(seconds: 120));
    });
    final data = await _decode(res, hadToken: hadToken);
    return Item.fromJson(data['item'] as Map<String, dynamic>);
  }

  Future<Item> updateItem(Item item) async => Item.fromJson(
      (await request('PATCH', '/items/${item.id}', body: item.editableJson()))['item'] as Map<String, dynamic>);

  Future<void> deleteItem(String id) async => request('DELETE', '/items/$id');

  // ---- regole «Non abbinare»

  Future<(List<MismatchRule>, int)> listRules() async {
    final data = await request('GET', '/mismatch-rules');
    final rules =
        (data['rules'] as List).map((e) => MismatchRule.fromJson(e as Map<String, dynamic>)).toList();
    return (rules, (data['limit'] as num?)?.toInt() ?? 100);
  }

  /// Crea la regola fra due capi, o restituisce quella già presente (created false).
  Future<(MismatchRule, bool)> createItemRule(String a, String b) async {
    final data = await request('POST', '/mismatch-rules', body: {
      'kind': 'capo',
      'itemIds': [a, b],
    });
    return (MismatchRule.fromJson(data['rule'] as Map<String, dynamic>), data['created'] == true);
  }

  Future<void> deleteRule(String id) async => request('DELETE', '/mismatch-rules/$id');
}
