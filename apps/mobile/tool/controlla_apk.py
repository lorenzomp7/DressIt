#!/usr/bin/env python3
"""Controlli dell'APK di DressIt su file di testo già prodotti dal workflow «App Android»:
permessi, minSdk, versione e librerie di statistiche, pubblicità e tracciamento.
Non apre l'APK e non usa la rete. Raccoglie tutti i problemi, poi esce con errore se ce n'è almeno uno.

  badging.txt   aapt dump badging app-release.apk
  file_apk.txt  unzip -Z1 app-release.apk (un file per riga)
  pubspec.lock  dipendenze dell'app
  pubspec.yaml  versione dell'app

Permessi ammessi: quelli di site/privacy/ (Internet, fotocamera, posizione approssimativa, stato della rete per
la diagnostica di ML Kit, collegamento ad AICore per Gemini Nano) più il permesso che Android aggiunge da solo
per i receiver dinamici di AndroidX. Ogni altro permesso ferma la
build: un permesso nuovo va prima deciso dal proprietario e scritto nell'informativa sulla privacy.
Uso: python3 tool/controlla_apk.py badging.txt file_apk.txt pubspec.lock pubspec.yaml"""
import os
import re
import sys

PACCHETTO = 'it.lorenzomp7.dressit'
MIN_SDK = '26'
OBBLIGATORI = {'android.permission.INTERNET'}
AMMESSI = OBBLIGATORI | {
    'android.permission.CAMERA',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.ACCESS_NETWORK_STATE',
    'com.google.android.apps.aicore.service.BIND_SERVICE',
    PACCHETTO + '.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
}
# Nomi dei pacchetti in pubspec.lock. Per Facebook solo i pacchetti noti (facebook_app_events,
# facebook_audience_network, facebook_sdk, flutter_facebook_*, facebook_login...): un generico facebook.*
# bloccherebbe anche nomi innocui come «facebookish». Quel nome resta ammesso, come fissa il test 14.
PACCHETTI_VIETATI = re.compile(
    r'^(firebase(_.*)?|google_mobile_ads|sentry.*|.*analytics.*|.*crashlytics.*|'
    r'facebook_(app_events|audience_network|sdk|login|auth)|flutter_facebook_.*|appsflyer.*|'
    r'mixpanel.*|amplitude.*|posthog.*|onesignal.*|adjust(_.*)?|bugsnag.*|datadog.*|appcenter.*|'
    r'unity_ads.*|applovin.*|branch_sdk|flutter_branch_sdk|admob_flutter|ironsource.*|startapp.*|'
    r'appodeal.*|adcolony.*)$')
# Controllo di riserva sui file dell'APK (librerie arrivate in modo indiretto). Non basta «firebase»:
# firebase-components e firebase-encoders li porta anche Google Sign-In, che DressIt può usare.
# Si bloccano i moduli di statistiche, errori, prestazioni, messaggi e pubblicità, e firebase-iid e
# firebase-installations (li porterebbe il pacchetto pub di ML Kit: DressIt usa un plugin locale).
FILE_VIETATI = re.compile(
    r'^META-INF/.*(firebase-(analytics|measurement|crashlytics|perf|messaging|inappmessaging|iid|installations)|'
    r'play-services-(ads|measurement|analytics)|appsflyer|sentry|mixpanel|amplitude|posthog|onesignal|'
    r'bugsnag|datadog|applovin|unity-ads|facebook-(core|android-sdk|login|share|applinks))', re.I)
PERMESSO = re.compile(r"^uses-permission(?:-sdk-23)?:\s*name='([^']*)'")


def leggi(percorso):
    try:
        with open(percorso, encoding='utf-8', errors='replace') as f:
            return f.read().splitlines()
    except OSError as e:
        prefisso = '::error::' if os.environ.get('GITHUB_ACTIONS') == 'true' else 'ERRORE: '
        sys.exit(f'{prefisso}non riesco a leggere {percorso}: {e.strerror or e}')


def controlla(badging, file_apk, lock, pubspec):
    problemi = []
    permessi = set()
    for riga in badging:
        m = PERMESSO.match(riga)
        if not m:
            continue
        nome = m.group(1)
        permessi.add(nome)
        if nome not in AMMESSI:
            problemi.append(f'permesso non ammesso nell\'APK: {nome} (ammessi solo quelli di site/privacy/)')
        elif riga.startswith('uses-permission-sdk-23'):
            problemi.append(f'permesso dichiarato solo come uses-permission-sdk-23: {nome} (non ammesso)')
    for nome in sorted(OBBLIGATORI - permessi):
        problemi.append(f'manca il permesso {nome}')

    if f"sdkVersion:'{MIN_SDK}'" not in [r.strip() for r in badging]:
        trovata = next((r.strip() for r in badging if r.startswith('sdkVersion:')), 'sdkVersion assente')
        problemi.append(f"il minSdk dell'APK deve essere {MIN_SDK} ({trovata})")

    attesa = next((m.group(1) for r in pubspec if (m := re.match(r'''^version:\s*["']?([^+\s"']+)''', r))), None)
    nomi = [m.group(1) for r in badging if r.startswith('package:')
            for m in [re.search(r"versionName='([^']*)'", r)] if m]
    if attesa is None:
        problemi.append('pubspec.yaml: riga version: non trovata')
    elif nomi != [attesa]:
        problemi.append(f"versionName dell'APK {nomi[0] if nomi else 'assente'} diverso da quello di "
                        f'pubspec.yaml ({attesa})')

    for riga in lock:
        m = re.match(r'^  ([A-Za-z0-9_]+):\s*$', riga)
        if m and PACCHETTI_VIETATI.match(m.group(1)):
            problemi.append(f'libreria vietata in pubspec.lock: {m.group(1)} (statistiche, pubblicità o tracciamento)')
    for riga in file_apk:
        if FILE_VIETATI.search(riga.strip()):
            problemi.append(f"file dell'APK di una libreria vietata: {riga.strip()}")
    return problemi


def main(argv):
    if len(argv) != 4:
        sys.exit('Uso: python3 tool/controlla_apk.py badging.txt file_apk.txt pubspec.lock pubspec.yaml')
    problemi = controlla(*(leggi(p) for p in argv))
    prefisso = '::error::' if os.environ.get('GITHUB_ACTIONS') == 'true' else 'ERRORE: '
    for p in problemi:
        print(prefisso + p)
    if problemi:
        return 1
    print('APK controllato: permessi, minSdk, versione e librerie a posto')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
