import 'dart:typed_data';

import 'package:dressit/ai/ai_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const name = 'it.lorenzomp7.dressit/ai';
  const channel = MethodChannel(name);
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(Future<Object?> Function(MethodCall call) handler) =>
      messenger.setMockMethodCallHandler(channel, handler);

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('labels: lista valida, con le voci rotte scartate', () async {
    MethodCall? seen;
    answer((call) async {
      seen = call;
      return [
        {'label': 'Jeans', 'confidence': 0.91},
        {'label': 'Shoe', 'confidence': 1},
        {'label': 42, 'confidence': 0.9},
        {'label': 'Hat'},
        {'label': 'Cap', 'confidence': 'alta'},
        'testo',
        {'label': '', 'confidence': 0.9},
      ];
    });
    final labels = await MlKitChannel().labels(Uint8List.fromList([1, 2, 3]));
    expect(seen!.method, 'labelImage');
    expect((seen!.arguments as Map)['bytes'], Uint8List.fromList([1, 2, 3]));
    expect([for (final l in labels) l.text], ['Jeans', 'Shoe']);
    expect(labels[0].confidence, 0.91);
    expect(labels[1].confidence, 1.0);
  });

  test('labels: risposta che non è una lista, null, PlatformException e plugin mancante danno lista vuota', () async {
    answer((call) async => 'boh');
    expect(await MlKitChannel().labels(Uint8List(1)), isEmpty);
    answer((call) async => null);
    expect(await MlKitChannel().labels(Uint8List(1)), isEmpty);
    answer((call) async => throw PlatformException(code: 'label_failed'));
    expect(await MlKitChannel().labels(Uint8List(1)), isEmpty);
    answer((call) async => throw MissingPluginException());
    expect(await MlKitChannel().labels(Uint8List(1)), isEmpty);
  });

  test('status: da 0 a 3, altro -1, errori -1', () async {
    for (final v in [0, 1, 2, 3]) {
      answer((call) async => v);
      expect(await MlKitChannel().status(), v);
    }
    for (final bad in <Object?>[7, -4, 'x', null, 2.5]) {
      answer((call) async => bad);
      expect(await MlKitChannel().status(), -1, reason: '$bad');
    }
    answer((call) async => throw PlatformException(code: 'x'));
    expect(await MlKitChannel().status(), -1);
    answer((call) async => throw MissingPluginException());
    expect(await MlKitChannel().status(), -1);
  });

  test('generate: testo, null se non è testo, errori diventano null', () async {
    MethodCall? seen;
    answer((call) async {
      seen = call;
      return 'Ciao';
    });
    expect(await MlKitChannel().generate('prompt'), 'Ciao');
    expect(seen!.method, 'nanoGenerate');
    expect((seen!.arguments as Map)['prompt'], 'prompt');
    answer((call) async => 5);
    expect(await MlKitChannel().generate('p'), isNull);
    answer((call) async => throw PlatformException(code: 'generate_failed'));
    expect(await MlKitChannel().generate('p'), isNull);
    answer((call) async => throw MissingPluginException());
    expect(await MlKitChannel().generate('p'), isNull);
  });

  test('un canale passato a mano è quello usato', () async {
    const other = MethodChannel('altro');
    messenger.setMockMethodCallHandler(other, (call) async => 3);
    addTearDown(() => messenger.setMockMethodCallHandler(other, null));
    expect(await MlKitChannel(other).status(), 3);
  });
}
