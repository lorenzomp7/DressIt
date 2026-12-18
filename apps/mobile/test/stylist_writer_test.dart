// La frase di presentazione dello stylist: testo fisso delle regole, o Gemini Nano solo se è già pronto.
import 'dart:async';

// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:dressit/ai/ai_channel.dart';
import 'package:dressit/ai/stylist_writer.dart';
import 'package:flutter_test/flutter_test.dart';

class _Nano implements NanoTextSource {
  _Nano({this.statusValue = 3, this.reply = 'Un look comodo per oggi.', this.fail = false});
  int statusValue;
  String? reply;
  bool fail;
  Completer<String?>? hang;
  int statusCalls = 0;
  final List<String> prompts = [];

  @override
  Future<int> status() async {
    statusCalls++;
    if (fail) throw StateError('no');
    return statusValue;
  }

  @override
  Future<String?> generate(String prompt) {
    prompts.add(prompt);
    if (fail) throw StateError('no');
    return hang?.future ?? Future.value(reply);
  }
}

const _input = ProposalTextInput(
  items: [
    (name: 'Maglia blu', category: 'top', colour: 'blu'),
    (name: 'Jeans', category: 'bottom', colour: null),
  ],
  feelsC: 12,
  minC: 8,
  maxC: 15,
  rain: true,
);

const _fixed = 'Ti propongo questi capi, tra quelli che metti da più tempo.';

void main() {
  test('RuleStylist: le due frasi di sempre, identiche', () async {
    expect(await const RuleStylist().intro(_input), _fixed);
    const withRequired = ProposalTextInput(items: [], requiredItemName: 'Giacca');
    expect(await const RuleStylist().intro(withRequired), 'Ti propongo questi capi insieme a «Giacca».');
  });

  test('con Nano disponibile (3) il testo è quello di Nano', () async {
    final nano = _Nano();
    final writer = GeminiNanoStylist(nano);
    expect(await writer.intro(_input), 'Un look comodo per oggi.');
    final r = await writeIntro(writer, _input);
    expect(r.fromAi, isTrue);
    expect(nano.statusCalls, 1, reason: 'lo stato si chiede una volta per sessione');
  });

  test('stato diverso da 3: testo fisso e nessuna generazione', () async {
    for (final status in [0, 1, 2, -1, 4]) {
      final nano = _Nano(statusValue: status);
      final r = await writeIntro(GeminiNanoStylist(nano), _input);
      expect(r.text, _fixed, reason: 'stato $status');
      expect(r.fromAi, isFalse);
      expect(nano.prompts, isEmpty, reason: 'stato $status');
    }
  });

  test('errore, risposta vuota, troppo lunga, con a capo o con indirizzo web: testo fisso', () async {
    expect(await GeminiNanoStylist(_Nano(fail: true)).intro(_input), _fixed);
    for (final bad in [null, '', '   ', 'a' * 241, 'Prima riga\nseconda', 'Guarda https://esempio.it ora', 'Vai su www.esempio.it']) {
      final writer = GeminiNanoStylist(_Nano(reply: bad));
      expect(await writer.intro(_input), _fixed, reason: '$bad');
    }
    expect(await GeminiNanoStylist(_Nano(reply: 'a' * 240)).intro(_input), 'a' * 240);
    expect(await GeminiNanoStylist(_Nano(reply: '  Ciao  ')).intro(_input), 'Ciao');
  });

  test('un ritardo oltre il timeout dà il testo fisso', () {
    fakeAsync((async) {
      final nano = _Nano()..hang = Completer<String?>();
      final writer = GeminiNanoStylist(nano, timeout: const Duration(seconds: 6));
      String? result;
      writer.intro(_input).then((v) => result = v);
      async.elapse(const Duration(seconds: 5));
      expect(result, isNull);
      async.elapse(const Duration(seconds: 2));
      expect(result, _fixed);
    });
  });

  test('uno stato che non risponde dà il testo fisso', () {
    fakeAsync((async) {
      final writer = GeminiNanoStylist(_HangingStatus(), timeout: const Duration(seconds: 6));
      String? result;
      writer.intro(_input).then((v) => result = v);
      async.elapse(const Duration(seconds: 7));
      expect(result, _fixed);
    });
  });

  test('uno stato -1 non si ricorda: alla proposta dopo si richiede; 0..3 si ricordano', () async {
    final nano = _Nano(statusValue: -1);
    final writer = GeminiNanoStylist(nano);
    expect(await writer.intro(_input), _fixed);
    expect(await writer.intro(_input), _fixed);
    expect(nano.statusCalls, 2, reason: '-1 non resta in memoria');
    nano.statusValue = 3;
    expect(await writer.intro(_input), 'Un look comodo per oggi.');
    expect(await writer.intro(_input), 'Un look comodo per oggi.');
    expect(nano.statusCalls, 3, reason: 'lo stato 3 si ricorda');
    final unavailable = _Nano(statusValue: 1);
    final w2 = GeminiNanoStylist(unavailable);
    await w2.intro(_input);
    await w2.intro(_input);
    expect(unavailable.statusCalls, 1);
  });

  test('un errore di stato (eccezione) non si ricorda', () async {
    final nano = _Nano(fail: true);
    final writer = GeminiNanoStylist(nano);
    expect(await writer.intro(_input), _fixed);
    nano.fail = false;
    expect(await writer.intro(_input), 'Un look comodo per oggi.');
  });

  test('domini nudi nella risposta: testo fisso', () async {
    for (final bad in ['Scrivi a dressit.com per altri look', 'Vedi esempio.it', 'Prova look.co ora']) {
      expect(await GeminiNanoStylist(_Nano(reply: bad)).intro(_input), _fixed, reason: bad);
    }
    expect(await GeminiNanoStylist(_Nano(reply: 'Un look comodo, adatto a oggi.')).intro(_input), 'Un look comodo, adatto a oggi.');
  });

  test('il prompt ha capi e meteo in numeri, mai luoghi né coordinate; il capo da abbinare c\'è', () async {
    final nano = _Nano();
    await GeminiNanoStylist(nano).intro(const ProposalTextInput(
      items: [(name: 'Maglia blu', category: 'top', colour: 'blu')],
      feelsC: 12,
      minC: 8,
      maxC: 15,
      rain: false,
      requiredItemName: 'Giacca',
    ));
    final prompt = nano.prompts.single;
    expect(prompt, contains('Maglia blu'));
    expect(prompt, contains('12'));
    expect(prompt, contains('senza pioggia'));
    expect(prompt, contains('«Giacca»'));
    for (final banned in ['Milano', 'latitudine', 'lat', 'lon', 'coordinat', 'città']) {
      expect(prompt.toLowerCase(), isNot(contains(banned.toLowerCase())), reason: banned);
    }
    // Il tipo di dato non ha nemmeno un campo per il luogo.
    expect(nanoPrompt(const ProposalTextInput(items: [])), contains('meteo non noto'));
  });
}

class _HangingStatus extends _Nano {
  @override
  Future<int> status() => Completer<int>().future;
}
