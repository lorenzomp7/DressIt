#!/usr/bin/env python3
"""Mette nel build.gradle.kts generato da flutter create la firma della release con la chiave fissa
di DressIt (BLOCCO qui sotto), al posto della riga che firma con la chiave di debug.
Idempotente: se il blocco c'è già non cambia nulla. Si ferma con un errore chiaro se il modello di
Flutter è cambiato e la riga a cui si aggancia non c'è, o c'è più di una volta.
Uso: python3 tool/firma_release.py android/app/build.gradle.kts"""
import os
import sys

# Se cambi il BLOCCO passa a v2: le cartelle android/ locali con v1 daranno un errore esplicito.
MARCA = 'firma-dressit v1'
AGGANCIO = 'signingConfig = signingConfigs.getByName("debug")'
BLOCCO = '''
// firma-dressit v1, aggiunto da tool/prepara_android.sh: firma la release con la chiave fissa di
// DressIt, così ogni APK si installa sopra il precedente. La chiave arriva dalle variabili
// DRESSIT_KEYSTORE (percorso del file), DRESSIT_KEYSTORE_PASSWORD (stessa per file e chiave) e
// DRESSIT_KEY_ALIAS (GitHub Actions, o PC) oppure dal file android/key.properties (storeFile,
// storePassword, keyAlias, keyPassword). Senza nessuna delle due resta la chiave di debug:
// l'APK funziona ma non si installa come aggiornamento sopra uno firmato con la chiave fissa.
// Tieni il keystore FUORI da android/ (cartella generata, si cancella) con un percorso assoluto:
// i percorsi relativi partono da android/app/. In key.properties su Windows scrivi il percorso con /
// oppure \\\\ (Properties legge \\ come escape). Un key.properties incompleto blocca anche le build
// debug e flutter run.
val chiave = java.util.Properties()
val fileChiave = rootProject.file("key.properties")
if (fileChiave.isFile) fileChiave.inputStream().use { chiave.load(it) }
System.getenv("DRESSIT_KEYSTORE")?.takeIf { it.isNotBlank() }?.let { keystore ->
    val password = System.getenv("DRESSIT_KEYSTORE_PASSWORD").orEmpty()
    chiave.setProperty("storeFile", keystore)
    chiave.setProperty("storePassword", password)
    chiave.setProperty("keyPassword", password)
    chiave.setProperty("keyAlias", System.getenv("DRESSIT_KEY_ALIAS").orEmpty())
}
fun voce(nome: String): String = chiave.getProperty(nome)?.takeIf { it.isNotBlank() }
    ?: throw GradleException("Firma di DressIt: manca «$nome» (android/key.properties o variabili DRESSIT_KEY*)")
signingConfig = if (chiave.isEmpty()) {
    signingConfigs.getByName("debug")
} else {
    signingConfigs.maybeCreate("dressit").apply {
        storeFile = file(voce("storeFile")).also {
            if (!it.isFile) throw GradleException("Firma di DressIt: il keystore $it non esiste")
        }
        storePassword = voce("storePassword")
        keyAlias = voce("keyAlias")
        keyPassword = voce("keyPassword")
    }
}
'''


def errore(messaggio):
    prefisso = '::error::' if os.environ.get('GITHUB_ACTIONS') == 'true' else 'ERRORE: '
    sys.exit(prefisso + messaggio)


def main(percorso):
    if not os.path.isfile(percorso):
        errore(f'{percorso} non esiste: android/ è stata creata da un Flutter vecchio (build.gradle in '
               'Groovy)? Sposta fuori da apps/mobile/android key.properties e il keystore, se ci sono (altrimenti '
               'la chiave si perde), poi cancella apps/mobile/android e rilancia tool/prepara_android.sh')
    with open(percorso, encoding='utf-8', newline='') as f:
        testo = f.read()
    if MARCA in testo:
        print('Firma della release già configurata')
        return
    if 'firma-dressit' in testo:
        errore(f'{percorso} ha la firma di una versione precedente dello script: sposta fuori da '
               'apps/mobile/android key.properties e il keystore, se ci sono (altrimenti la chiave si perde), '
               'poi cancella apps/mobile/android e rilancia tool/prepara_android.sh')
    righe = testo.split('\n')
    pos = [i for i, r in enumerate(righe) if r.strip() == AGGANCIO]
    if len(pos) != 1:
        errore(f'in {percorso} la riga «{AGGANCIO}» compare {len(pos)} volte invece di una: il modello '
               'di flutter create è cambiato, aggiorna tool/firma_release.py')
    riga = righe[pos[0]]
    rientro = riga[:len(riga) - len(riga.lstrip())]
    fine = '\r' if riga.endswith('\r') else ''  # file con a capo di Windows
    righe[pos[0]:pos[0] + 1] = [(rientro + r + fine) if r else fine for r in BLOCCO.strip('\n').split('\n')]
    with open(percorso, 'w', encoding='utf-8', newline='') as f:
        f.write('\n'.join(righe))
    print('Firma della release configurata')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('Uso: python3 tool/firma_release.py android/app/build.gradle.kts')
    main(sys.argv[1])
