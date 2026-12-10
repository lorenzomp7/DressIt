#!/usr/bin/env python3
"""Porta a 26 il minSdk del build.gradle.kts generato da flutter create (di default è
flutter.minSdkVersion, che dipende dalla versione di Flutter). Android 8.0 (API 26) è il minimo di DressIt.
Idempotente: se c'è già «minSdk = 26» non cambia nulla. Si ferma con un errore chiaro, lasciando il file
com'è, se la riga «minSdk = …» manca o compare più di una volta (il modello di Flutter è cambiato).
Uso: python3 tool/min_sdk.py android/app/build.gradle.kts"""
import os
import re
import sys

MIN_SDK = 26
RIGA = re.compile(r'^(\s*)minSdk\s*=\s*[^\r\n]*?(\r?)$')


def errore(messaggio):
    prefisso = '::error::' if os.environ.get('GITHUB_ACTIONS') == 'true' else 'ERRORE: '
    sys.exit(prefisso + messaggio)


def main(percorso):
    if not os.path.isfile(percorso):
        errore(f'{percorso} non esiste: lancia prima flutter create (tool/prepara_android.sh)')
    with open(percorso, encoding='utf-8', newline='') as f:
        testo = f.read()
    righe = testo.split('\n')
    pos = [i for i, r in enumerate(righe) if RIGA.match(r)]
    if len(pos) != 1:
        errore(f'in {percorso} la riga «minSdk = …» compare {len(pos)} volte invece di una: il modello '
               'di flutter create è cambiato, aggiorna tool/min_sdk.py')
    m = RIGA.match(righe[pos[0]])
    nuova = f'{m.group(1)}minSdk = {MIN_SDK}{m.group(2)}'
    if righe[pos[0]] == nuova:
        print(f'minSdk già {MIN_SDK}')
        return
    righe[pos[0]] = nuova
    with open(percorso, 'w', encoding='utf-8', newline='') as f:
        f.write('\n'.join(righe))
    print(f'minSdk portato a {MIN_SDK}')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('Uso: python3 tool/min_sdk.py android/app/build.gradle.kts')
    main(sys.argv[1])
