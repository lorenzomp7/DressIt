// La frase con cui lo stylist presenta una proposta. I capi li sceglie SEMPRE `lib/stylist/` con le regole;
// qui si decide solo chi scrive la frase: le regole (testo fisso) o, sui telefoni dove Gemini Nano è già
// pronto, Gemini Nano. In ogni altro caso (stato diverso da «disponibile», errore, ritardo, testo strano) vale
// il testo fisso: l'app non scarica mai il modello e non mostra mai un pulsante per farlo.
import 'dart:async';

import 'ai_channel.dart';

/// Quello che si dice a chi scrive la frase: i capi (nome, categoria, colore), il meteo di quel giorno in
/// numeri e il capo da abbinare, se c'è. MAI il luogo, la città o le coordinate: non sono tra i dati.
class ProposalTextInput {
  const ProposalTextInput({
    required this.items,
    this.feelsC,
    this.minC,
    this.maxC,
    this.rain,
    this.requiredItemName,
  });
  final List<({String name, String category, String? colour})> items;
  final int? feelsC;
  final int? minC;
  final int? maxC;
  final bool? rain;
  final String? requiredItemName;
}

abstract interface class StylistWriter {
  /// La frase di presentazione della proposta.
  Future<String> intro(ProposalTextInput input);
}

/// Il testo fisso di sempre, scritto dalle regole. Non fa nulla di asincrono di vero: è il ripiego di tutti.
class RuleStylist implements StylistWriter {
  const RuleStylist();

  @override
  Future<String> intro(ProposalTextInput input) async => ruleIntro(input);
}

/// La frase delle regole: con un capo da abbinare «Abbinalo ora», altrimenti quella di sempre.
String ruleIntro(ProposalTextInput input) {
  final required = input.requiredItemName;
  return required != null
      ? 'Ti propongo questi capi insieme a «$required».'
      : 'Ti propongo questi capi, tra quelli che metti da più tempo.';
}

/// Il testo di una risposta di Gemini Nano se si può mostrare: non vuoto, al più 240 caratteri, su una riga e
/// senza indirizzi web; altrimenti null.
String? acceptNanoText(String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty || text.length > 240) return null;
  if (text.contains('\n') || text.contains('\r')) return null;
  if (RegExp(r'https?:|www\.|://', caseSensitive: false).hasMatch(text)) return null;
  return text;
}

/// Il testo da dare a Gemini Nano. Solo capi e meteo in numeri, in italiano.
String nanoPrompt(ProposalTextInput input) {
  final garments = [
    for (final i in input.items) '${i.name} (${i.category}${i.colour == null ? '' : ', ${i.colour}'})',
  ].join('; ');
  final weather = input.feelsC == null
      ? 'meteo non noto'
      : 'temperatura percepita ${input.feelsC} gradi, minima ${input.minC}, massima ${input.maxC}, '
          '${input.rain == true ? 'pioggia prevista' : 'senza pioggia'}';
  final required = input.requiredItemName == null ? '' : ' Nomina il capo «${input.requiredItemName}».';
  return 'Scrivi in italiano UNA sola frase breve (al massimo 25 parole), amichevole, senza elenchi, emoji, '
      'indirizzi web né a capo, che presenti questo outfit. Capi: $garments. Meteo: $weather.$required '
      'Rispondi solo con la frase.';
}

/// Scrive la frase con Gemini Nano quando lo stato è «disponibile» (3); altrimenti usa [fallback].
class GeminiNanoStylist implements StylistWriter {
  GeminiNanoStylist(this.source, {this.fallback = const RuleStylist(), this.timeout = const Duration(seconds: 6)});
  final NanoTextSource source;
  final StylistWriter fallback;
  final Duration timeout;

  /// Lo stato si chiede una volta per sessione.
  Future<int>? _status;

  Future<int> _askStatus() async {
    try {
      return await source.status().timeout(timeout);
    } catch (_) {
      return -1;
    }
  }

  @override
  Future<String> intro(ProposalTextInput input) async {
    try {
      final status = await (_status ??= _askStatus());
      if (status != nanoAvailable) return await fallback.intro(input);
      final text = acceptNanoText(await source.generate(nanoPrompt(input)).timeout(timeout));
      return text ?? await fallback.intro(input);
    } catch (_) {
      return await fallback.intro(input);
    }
  }
}

/// La frase di [writer] e se l'ha scritta l'AI: lo è quando il testo è diverso da quello fisso delle regole.
Future<({String text, bool fromAi})> writeIntro(StylistWriter writer, ProposalTextInput input) async {
  final text = await writer.intro(input);
  return (text: text, fromAi: text != ruleIntro(input));
}
