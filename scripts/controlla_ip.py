#!/usr/bin/env python3
"""La repo è pubblica: nessun file tracciato da git deve contenere un indirizzo IPv4 pubblico, né scritto per intero
né dentro un nome sslip.io o nip.io (con i trattini o con i punti). Prende il posto di apps/api/test/vmHost.test.ts, tolto con
la VM il 07/12/2026.

Ammessi: indirizzi privati, locali e riservati (127.x, 10.x, 192.168.x, 172.16-31.x, 0.0.0.0, documentazione, …) e
l'unico esempio documentato 130.61.10.20 / 130-61-10-20. Si saltano i file binari e i package-lock.json.

Uso, dalla radice della repo:  python3 -I scripts/controlla_ip.py [file …]
Senza argomenti controlla tutti i file tracciati (git ls-files). Se trova qualcosa lo elenca ed esce con 1.
"""
import ipaddress
import re
import subprocess
import sys
from pathlib import Path

RADICE = Path(__file__).resolve().parents[1]
ESEMPIO = ipaddress.IPv4Address('130.61.10.20')
# quattro numeri separati da punti, non attaccati a lettere, cifre o altri punti: «v1.2.3.4» o «1.2.3.4.5» non contano
IPV4 = re.compile(r'(?<![\w.])(\d{1,3}(?:\.\d{1,3}){3})(?![\w]|\.\d)')
# anche con un trattino davanti all'indirizzo: «dressit-130-61-10-20.sslip.io»
SSLIP = re.compile(r'(?<!\d)(\d{1,3}(?:[-.]\d{1,3}){3})\.(?:sslip|nip)\.io', re.IGNORECASE)
SALTA = ('package-lock.json',)


def pubblico(testo):
    """L'indirizzo se è un IPv4 pubblico diverso dall'esempio, altrimenti None."""
    try:
        ip = ipaddress.IPv4Address(testo)
    except ValueError:
        return None  # per esempio 999.1.2.3: non è un indirizzo
    if ip == ESEMPIO or not ip.is_global:
        return None
    return ip


def problemi(percorso, nome):
    try:
        dati = percorso.read_bytes()
    except OSError:
        return []
    if b'\0' in dati[:8192]:
        return []  # file binario
    testo = dati.decode('utf-8', errors='replace')  # anche i file non UTF-8 si controllano
    trovati = []
    for n, riga in enumerate(testo.splitlines(), 1):
        for m in SSLIP.finditer(riga):
            # ogni nome sslip.io o nip.io con un indirizzo diverso dall'esempio, anche privato: servivano solo alla VM
            if m.group(1).replace('-', '.') != str(ESEMPIO):
                trovati.append(f'{nome}:{n}: nome sslip.io/nip.io con un indirizzo vero ({m.group(0)})')
        for m in IPV4.finditer(riga):
            if pubblico(m.group(1)):
                trovati.append(f'{nome}:{n}: indirizzo IPv4 pubblico ({m.group(1)})')
    return trovati


def main(argomenti):
    if argomenti:
        file = [(Path(a), a) for a in argomenti]
    else:
        elenco = subprocess.run(['git', 'ls-files', '-z'], cwd=RADICE, capture_output=True, check=True).stdout
        file = [(RADICE / f, f) for f in elenco.decode('utf-8').split('\0') if f]
    tutti = []
    controllati = 0
    for percorso, nome in file:
        if Path(nome).name in SALTA or not percorso.is_file():
            continue
        controllati += 1
        tutti += problemi(percorso, nome)
    if tutti:
        print('Indirizzi da togliere (la repo è pubblica: usa 130.61.10.20 negli esempi):')
        for t in tutti:
            print('  -', t)
        return 1
    print(f'OK: nessun indirizzo IPv4 pubblico in {controllati} file')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
