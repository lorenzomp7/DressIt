import 'dart:async';

import 'package:flutter/material.dart';

/// Dopo quanto compare la prima frase.
@visibleForTesting
const stylistThinkingDelay = Duration(milliseconds: 400);

/// Ogni quanto avanza la frase successiva.
@visibleForTesting
const stylistThinkingStep = Duration(milliseconds: 900);

const _phrases = ['Guardo il meteo…', 'Scelgo i capi…', 'Controllo gli abbinamenti…'];

/// Frasi che avanzano mentre si attende il meteo. Sono scandite dal tempo, non da passi reali del calcolo:
/// servono a far capire che l'app sta lavorando. Prima di [stylistThinkingDelay] non c'è testo, così con un
/// meteo veloce non compare nulla; dopo l'ultima frase ci si ferma.
class StylistThinking extends StatefulWidget {
  const StylistThinking({super.key});

  @override
  State<StylistThinking> createState() => _StylistThinkingState();
}

class _StylistThinkingState extends State<StylistThinking> {
  Timer? _timer;
  int _index = -1;

  @override
  void initState() {
    super.initState();
    _timer = Timer(stylistThinkingDelay, _first);
  }

  void _first() {
    if (!mounted) return;
    setState(() => _index = 0);
    _timer = Timer.periodic(stylistThinkingStep, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _index++);
      if (_index >= _phrases.length - 1) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _index < 0
        ? const SizedBox(key: ValueKey('nessuna-frase'), height: 20)
        : Text(
            _phrases[_index],
            key: ValueKey(_phrases[_index]),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          );
    final Widget child = MediaQuery.disableAnimationsOf(context)
        ? text
        : AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: text);
    // Le frasi sono solo un aiuto visivo: per i lettori di schermo restano «Sto cercando il meteo…» e
    // l'etichetta della sagoma, senza annunci che cambiano ogni pochi secondi.
    return ExcludeSemantics(child: child);
  }
}
