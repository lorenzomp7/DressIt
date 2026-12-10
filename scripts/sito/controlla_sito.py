#!/usr/bin/env python3
"""Controlli del sito statico di DressIt (cartella site/), senza rete e senza dipendenze esterne.

Uso, dalla radice della repo:  python3 -I scripts/sito/controlla_sito.py [site]
Lo esegue .github/workflows/pages.yml prima di pubblicare. Se qualcosa non va elenca i problemi ed esce con 1.
"""
from __future__ import annotations

import re
import struct
import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin, urlsplit

REPO = Path(__file__).resolve().parents[2]
ORIGINE = "https://lorenzomp7.github.io"
BASE = "/DressIt/"
# Indirizzo di ogni pagina sul sito pubblicato (serve a risolvere i link relativi).
PAGINE = {"index.html": BASE, "privacy/index.html": BASE + "privacy/", "404.html": BASE + "404.html"}
# Si pubblicano solo questi file: niente file dimenticati nella cartella.
FILE_AMMESSI = set(PAGINE) | {"stile.css", "sw.js", "icon.png"}
ICONA_APP = REPO / "apps/mobile/assets/icon.png"
EMAIL = "lorenzomainettipm@gmail.com"
# formula di Google alla lettera (con «to any other app»)
LIMITED_USE = ("DressIt's use and transfer to any other app of information received from Google APIs will adhere "
               "to Google API Services User Data Policy, including the Limited Use requirements.")
URL_NORME_GOOGLE = "https://developers.google.com/terms/api-services-user-data-policy"
SCOPE_DRIVE = "https://www.googleapis.com/auth/drive.appdata"
VIETATI = [  # il sito pubblico non deve mai rivelare l'infrastruttura del vecchio backend
    (re.compile(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?!\.?\d)"), "un indirizzo IP"),  # anche a fine frase: «…1.»
    (re.compile(r"sslip\.io|onrender\.com|render\.com", re.I), "un indirizzo del vecchio backend"),
    (re.compile(r"\b(?:VM_HOST|API_HOST|API_URL|NEXT_PUBLIC_\w+)\b"), "una variabile del backend"),
    (re.compile(r"\boracle\b", re.I), "il fornitore della VM"),
]


class Pagina(HTMLParser):
    """Raccoglie da una pagina quello che serve ai controlli."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.doctype = False
        self.lang = ""
        self.meta: list[dict[str, str]] = []
        self.link: list[dict[str, str]] = []
        self.ancore: list[str] = []   # href dei link <a>
        self.risorse: list[str] = []  # file caricati dalla pagina (img, icona, foglio di stile)
        self.id: dict[str, str] = {}  # id → attributo lang dello stesso elemento
        self.h1 = 0
        self.img_senza_alt = 0
        self.script = 0
        self.titolo = ""
        self._in_titolo = False
        self._testo: list[str] = []

    def handle_decl(self, decl: str) -> None:
        self.doctype |= decl.strip().lower() == "doctype html"

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        a = {k: v or "" for k, v in attrs}
        if a.get("id"):
            self.id[a["id"]] = a.get("lang", "")
        if tag == "html":
            self.lang = a.get("lang", "")
        elif tag == "meta":
            self.meta.append(a)
        elif tag == "link":
            self.link.append(a)
            if a.get("rel") in ("stylesheet", "icon"):
                self.risorse.append(a.get("href", ""))
        elif tag == "a" and "href" in a:
            self.ancore.append(a["href"])
        elif tag == "img":
            self.risorse.append(a.get("src", ""))
            self.img_senza_alt += "alt" not in a
        elif tag == "script":
            self.script += 1
        elif tag == "h1":
            self.h1 += 1
        elif tag == "title":
            self._in_titolo = True

    def handle_endtag(self, tag: str) -> None:
        if tag == "title":
            self._in_titolo = False

    def handle_data(self, data: str) -> None:
        if self._in_titolo:
            self.titolo += data
        self._testo.append(data)

    def testo(self) -> str:
        # unito senza separatori: una frase spezzata da un <a> resta identica all'originale
        return " ".join("".join(self._testo).split())


def destinazione(sito: Path, url_pagina: str, href: str) -> tuple[Path | None, str]:
    """File di site/ a cui porta un link e il suo frammento (#…); None se il link esce dal sito."""
    u = urlsplit(urljoin(ORIGINE + url_pagina, href))
    if f"{u.scheme}://{u.netloc}" != ORIGINE or not u.path.startswith(BASE):
        return None, u.fragment
    resto = u.path[len(BASE):]
    if resto == "" or resto.endswith("/"):
        resto += "index.html"
    return sito / resto, u.fragment


def main() -> int:
    sito = (Path.cwd() / (sys.argv[1] if len(sys.argv) > 1 else "site")).resolve()
    problemi: list[str] = []
    errore = problemi.append

    presenti = {p.relative_to(sito).as_posix() for p in sito.rglob("*") if p.is_file()}
    for f in sorted(FILE_AMMESSI - presenti):
        errore(f"manca {f}")
    for f in sorted(presenti - FILE_AMMESSI):
        errore(f"file non previsto nel sito: {f} (se serve davvero, aggiungilo a FILE_AMMESSI)")

    if "icon.png" in presenti:
        dati = (sito / "icon.png").read_bytes()
        if dati != ICONA_APP.read_bytes():
            errore("icon.png non è l'icona dell'app (deve essere identica a apps/mobile/assets/icon.png)")
        if dati[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", dati[16:24]) != (512, 512):
            errore("icon.png deve essere un PNG 512×512")

    for rel in sorted(presenti):
        if rel.endswith((".html", ".css", ".js")):
            contenuto = (sito / rel).read_text(encoding="utf-8")
            for regex, cosa in VIETATI:
                if m := regex.search(contenuto):
                    errore(f"{rel}: contiene {cosa} ({m.group(0)!r})")

    if "stile.css" in presenti and re.search(r"@import|url\(\s*['\"]?(?:https?:)?//",
                                              (sito / "stile.css").read_text(encoding="utf-8")):
        errore("stile.css: non deve caricare file esterni")

    pagine: dict[str, Pagina] = {}
    for rel in PAGINE:
        if rel in presenti:
            p = Pagina()
            p.feed((sito / rel).read_text(encoding="utf-8"))
            p.close()
            pagine[rel] = p

    esterni: set[str] = set()
    for rel, p in pagine.items():
        url = PAGINE[rel]
        meta = lambda chiave, valore: [m for m in p.meta if m.get(chiave, "").lower() == valore]
        if not p.doctype:
            errore(f"{rel}: manca <!doctype html>")
        if p.lang != "it":
            errore(f"{rel}: <html> deve avere lang=\"it\"")
        if not any(m.get("charset", "").lower() == "utf-8" for m in p.meta):
            errore(f"{rel}: manca <meta charset=\"utf-8\">")
        if not any("width=device-width" in m.get("content", "") for m in meta("name", "viewport")):
            errore(f"{rel}: manca il meta viewport")
        if not any("default-src 'none'" in m.get("content", "") for m in meta("http-equiv", "content-security-policy")):
            errore(f"{rel}: manca la Content-Security-Policy (default-src 'none')")
        if "DressIt" not in p.titolo:
            errore(f"{rel}: il <title> deve contenere «DressIt»")
        if p.h1 != 1:
            errore(f"{rel}: serve esattamente un <h1> (trovati {p.h1})")
        if p.img_senza_alt:
            errore(f"{rel}: {p.img_senza_alt} immagini senza alt")
        if p.script:
            errore(f"{rel}: le pagine non devono contenere <script>")
        icone = [destinazione(sito, url, l.get("href", ""))[0] for l in p.link if l.get("rel") == "icon"]
        if sito / "icon.png" not in icone:
            errore(f"{rel}: manca <link rel=\"icon\"> verso icon.png")
        stili = [destinazione(sito, url, l.get("href", ""))[0] for l in p.link if l.get("rel") == "stylesheet"]
        if sito / "stile.css" not in stili:
            errore(f"{rel}: manca il foglio di stile stile.css")
        if rel != "404.html":
            canonici = [l.get("href") for l in p.link if l.get("rel") == "canonical"]
            if canonici != [ORIGINE + url]:
                errore(f"{rel}: il link canonical deve essere {ORIGINE + url}")
        for href in p.risorse:
            if destinazione(sito, url, href)[0] is None:
                errore(f"{rel}: carica una risorsa esterna ({href}); tutto deve stare in site/")
        for href in p.ancore + p.risorse:
            if href.startswith("mailto:"):
                if href != f"mailto:{EMAIL}":
                    errore(f"{rel}: indirizzo email inatteso {href}")
                continue
            if href.startswith("http://"):
                errore(f"{rel}: link non https {href}")
            if "actions/workflows/mobile.yml" in href and not re.search(r"branch%3Amain(?![\w.\-/%])", href):
                errore(f"{rel}: il link a mobile.yml deve mostrare solo le build di main (?query=branch%3Amain…): {href}")
            if rel == "404.html" and not href.startswith((BASE, "https://", "#")):
                errore(f"{rel}: usa link assoluti {BASE}…, la pagina si apre a qualsiasi profondità ({href})")
            dest, frammento = destinazione(sito, url, href)
            if dest is None:
                esterni.add(href)
            elif not dest.is_file():
                errore(f"{rel}: link interrotto {href}")
            elif frammento:
                bersaglio = pagine.get(dest.relative_to(sito).as_posix())
                if bersaglio is not None and frammento not in bersaglio.id:
                    errore(f"{rel}: il link {href} punta a un id che non esiste")

    if (p := pagine.get("index.html")) is not None:
        t = p.testo()
        if not any(destinazione(sito, BASE, h)[0] == sito / "privacy/index.html" for h in p.ancore):
            errore("index.html: manca il link all'informativa sulla privacy")
        for parola in ("DressIt", EMAIL, "drive.appdata", "Google Drive"):
            if parola not in t:
                errore(f"index.html: manca «{parola}»")
        if p.id.get("english") != "en":
            errore("index.html: manca la sezione in inglese (id=\"english\" lang=\"en\")")

    if (p := pagine.get("privacy/index.html")) is not None:
        t = p.testo()
        if LIMITED_USE not in t:
            errore("privacy: manca, identica, la frase Limited Use richiesta da Google")
        if URL_NORME_GOOGLE not in p.ancore:
            errore(f"privacy: manca il link a {URL_NORME_GOOGLE}")
        for parola in (EMAIL, SCOPE_DRIVE, "7 dicembre 2026", "December 7, 2026",
                       "ML Kit", "Gemini Nano", "Open-Meteo", "GitHub"):
            if parola not in t:
                errore(f"privacy: manca «{parola}»")
        if "it" not in p.id or p.id.get("en") != "en":
            errore("privacy: servono le sezioni id=\"it\" e id=\"en\" lang=\"en\"")
        # una volta nella parte italiana e una in quella inglese (dalla <section id="en"> in poi):
        # la frase Limited Use e lo span del titolare, che così si cambia in un solo punto per lingua
        sorgente = (sito / "privacy/index.html").read_text(encoding="utf-8")
        inizio_en = sorgente.find('<section id="en"')
        if inizio_en >= 0:
            for lingua, parte in (("italiana", sorgente[:inizio_en]), ("inglese", sorgente[inizio_en:])):
                q = Pagina()
                q.feed(parte)
                q.close()
                if (n := q.testo().count(LIMITED_USE)) != 1:
                    errore(f"privacy: la frase Limited Use deve comparire una volta nella parte {lingua} (trovate {n})")
                if (n := parte.count('class="titolare"')) != 1:
                    errore(f"privacy: serve un solo <span class=\"titolare\"> nella parte {lingua} (trovati {n})")

    if "sw.js" in presenti:
        sw = (sito / "sw.js").read_text(encoding="utf-8")
        for parte in ("skipWaiting(", "unregister(", '"dressit-"'):
            if parte not in sw:
                errore(f"sw.js: manca {parte}")
        if re.search(r"addEventListener\(\s*[\"']fetch|\bonfetch\s*=", sw):
            errore("sw.js: non deve gestire le richieste (fetch)")

    if esterni:
        print("Link esterni (da controllare a mano, serve la rete):")
        for e in sorted(esterni):
            print("  ", e)
    if problemi:
        print("PROBLEMI:")
        for x in problemi:
            print("  -", x)
        return 1
    print(f"OK: {len(presenti)} file controllati in {sito}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
