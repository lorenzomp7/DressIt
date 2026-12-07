#!/usr/bin/env bash
# Prova di scripts/controlla_ip.py su file costruiti qui: gli indirizzi pubblici e i nomi sslip.io/nip.io veri fanno
# fallire, esempio documentato, indirizzi privati e numeri di versione no. Serve solo python3.
# Gli indirizzi «veri» di prova si costruiscono qui sotto a runtime: scritti per intero in questo file (tracciato) farebbero
# fallire controlla_ip.py sulla repo.
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/controlla_ip.py"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
ok() { echo "  ✓ $*"; }
ko() { echo "  ✗ $*"; exit 1; }
passa() { python3 -I "$SCRIPT" "$1" >/dev/null || ko "doveva passare: $2"; ok "$2"; }
ferma() { ! python3 -I "$SCRIPT" "$1" >/dev/null || ko "doveva fermarsi: $2"; ok "$2"; }
scrivi() { printf '%s\n' "$2" > "$W/$1"; echo "$W/$1"; }
O=8; IP="$O.$O.$O.$O"; IP2="$O.$O.4.4"; PRIV="1$((0)).0.0.1"

passa "$(scrivi esempio.md 'API: https://dressit.130-61-10-20.sslip.io e ssh ubuntu@130.61.10.20')" "esempio documentato"
passa "$(scrivi privati.yml 'db: 127.0.0.1, 10.0.2.2:4000, 192.168.1.5, 172.18.0.2, 0.0.0.0, 169.254.169.254')" "indirizzi privati e locali"
passa "$(scrivi versioni.txt 'REA 6.10.1, v1.2.3.4, build 1.2.3.4.5, 999.1.2.3')" "numeri di versione e numeri non validi"
printf 'PNG\0 %s' "$IP" > "$W/binario.png"; passa "$W/binario.png" "file binario saltato"
ferma "$(scrivi ip.md "la VM risponde su $IP")" "IPv4 pubblico"
ferma "$(scrivi fine.md "Server: $IP2.")" "IPv4 pubblico a fine frase"
ferma "$(scrivi trattini.md "https://dressit.${IP//./-}.sslip.io")" "nome sslip.io con i trattini"
ferma "$(scrivi trattino-davanti.md "https://dressit-${IP//./-}.sslip.io")" "nome sslip.io con un trattino davanti all'indirizzo"
ferma "$(scrivi punti.md "https://dressit.$IP.sslip.io")" "nome sslip.io con i punti"
ferma "$(scrivi nip.md "https://dressit.${IP//./-}.nip.io")" "nome nip.io"
ferma "$(scrivi privato-sslip.md "https://dressit.${PRIV//./-}.sslip.io")" "nome sslip.io anche con un indirizzo privato"
printf 'caff\xe8 su %s\n' "$IP" > "$W/latin1.txt"; ferma "$W/latin1.txt" "file non UTF-8 controllato lo stesso"
echo "Tutto ok"
