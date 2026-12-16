# DressIt 👗✨

[English](README.md) · **Italiano**

Il tuo armadio sul telefono, con uno stylist che non manda le tue foto da nessuna parte. DressIt è un'app gratuita per Android: fotografi i capi, li organizzi e ti fai suggerire cosa mettere in base a meteo, occasione, stile e capi indossati di recente.

## DressIt 2.x oggi (in sviluppo, 2.0.0-dev)

Il server di prova è spento (7 dicembre 2026): le versioni 1.x dell'APK non funzionano più. La 2.x è l'app Flutter in `apps/mobile` (schema del database alla versione 13), tutta sul telefono: senza account, senza server, con i dati in un database SQLite e le foto nella memoria riservata all'app. L'APK della 2.x non è ancora una versione rilasciata: si scarica dal workflow «App Android» (vedi *Pubblicazione*).

**Già nell'app**

- **Armadio:** capi con foto (fotocamera o selettore foto di Android) ridotte a 1600 px sul lato lungo e senza EXIF/GPS; «Aggiungi» a passi (foto, controllo, fatto); stato del capo (disponibile, lavanderia, prestato, archiviato) e «Non propormelo per ora»; ricerca e filtri (anche per colore, stile e «Non indossati da» 30/60/90 giorni) e ordinamento, anche per ultimo utilizzo; prezzo e data d'acquisto con costo per utilizzo; versatilità dei capi e «Capi orfani»; annullamento con «Annulla» al posto di «Sei sicuro?».
- **Look e calendario:** look salvati, voti di stile con motivazioni, piano della settimana (oggi più 6 giorni, con «Confermo» il giorno stesso) e «Pronti per oggi» (i look salvati adatti al meteo di oggi).
- **Stylist a regole, senza AI:** porting di `outfitRules.ts` verificato contro l'oracolo (vedi `apps/mobile/tool/README_oracolo.md`); temperature personali per capo; le ultime 20 proposte («Ultime proposte», con il meteo usato ma mai il luogo), da cui si può segnare «L'ho indossata oggi» o «Salva come look»; lista dei desideri con le categorie che lo stylist ha detto mancare.
- **Capi indossati:** «Oggi ho indossato» dalla home, «L'ho indossata oggi» da una proposta, «Confermo» su un look pianificato per oggi. Ogni capo mostra quante volte è stato indossato e l'ultima volta, con l'elenco delle date e il meteo di quel giorno (solo gradi interi e pioggia, mai il luogo).
- **Cura dell'armadio:** statistiche, revisione dei capi dimenticati («Tienilo», «In magazzino» fino a una data, «Dona o vendi»), capsule e «Valigia» (città da un elenco, da 1 a 14 giorni, un look al giorno, lista di controllo).
- **Meteo:** Open-Meteo con coordinate a due decimali; città dall'elenco o «Senza meteo»; il permesso di posizione si chiede solo al tocco di «Usa la mia posizione». Sensibilità al freddo e meteo impostati a mano nelle Impostazioni.
- **Accessibilità e impostazioni:** descrizioni per TalkBack, rispetto di «Riduci animazioni», micro-conferme attivabili da «Animazioni e vibrazione» (senza permessi), sagome di caricamento ovunque.
- **Informazioni:** versione, crediti, sito, informativa sulla privacy e contatto.

**Non ci sono ancora**

- ML Kit e Gemini Nano (AI sul telefono).
- Backup cifrato e Google Drive.
- Le regole «Non abbinare» (nell'app non si possono ancora creare né salvare).
- La registrazione dei capi indossati nei giorni passati.

Permessi Android: fotocamera, selettore foto, posizione approssimativa (facoltativa, solo per il meteo) e Internet. Il backup automatico di Android è disattivato. Dettagli nell'[informativa sulla privacy](https://lorenzomp7.github.io/DressIt/privacy/).

**Primi passi (2.x)**

1. Scarica l'APK dal workflow «App Android» (ultima esecuzione riuscita → allegato `DressIt-apk`, serve l'accesso a GitHub); serve Android 8.0 o successivo.
2. Aggiungi le foto dei tuoi capi e compila le informazioni (categoria, colori, stagione).
3. Scegli il meteo: la tua posizione approssimativa, una città dall'elenco o «Senza meteo».
4. Apri lo stylist, descrivi l'occasione e, quando scegli una proposta, segna «L'ho indossata oggi».

DressIt è un'app solo per Android: non c'è una versione per iPhone e la vecchia versione web non si pubblica più. Nella 1.x account, guardaroba e AI richiedevano Internet; la 2.x usa Internet solo per il meteo.

Verifica, da `apps/mobile`:

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

> **Da qui in giù il README descrive la versione 1.x** (`apps/api`, `apps/web`), tenuta come riferimento: il server è spento e il codice non è più sviluppato.

## DressIt 1.x: com'era

Fotografa i tuoi vestiti, l'AI li cataloga e ti suggerisce outfit in base a meteo, occasione, stile e capi indossati nei giorni precedenti.

## Funzionalità della 1.x

- **Accesso anche senza account:** «Continua come ospite» come in FreeWay; l'ospite può creare un account in qualsiasi momento senza perdere l'armadio.
- **Guardaroba digitale:** foto da fotocamera o galleria, catalogazione AI, filtri e modifica manuale dei capi.
- **Stylist in chat:** fino a tre proposte con immagini e spiegazioni, usando i capi del tuo account.
- **Meteo facoltativo:** la posizione permette di adattare i consigli alle condizioni locali.
- **Memoria degli utilizzi:** conferma «Indosso questo oggi» per aiutare lo stylist a variare capi e combinazioni.
- **Regole «Non abbinare»:** due capi precisi (dalla pagina del capo) o due tipi di capo (es. sandali e cappotto, dalla pagina «Non abbinare») che lo stylist non propone mai insieme.
- **App Android:** si installa dall'APK compilato dal workflow «App Android» (vedi *Pubblicazione*); la vecchia versione web (PWA) non si pubblica più.
- **Pannello amministratore:** statistiche, utenti, capi e monitoraggio delle chiamate AI.

## Primi passi della 1.x

1. Aggiungi le foto dei tuoi capi e controlla i tag riconosciuti dall'AI.
2. Apri la chat e descrivi l'occasione, ad esempio «Un outfit casual per l'ufficio».
3. Consenti la posizione se vuoi consigli basati sul meteo.
4. Quando scegli una proposta, premi **Indosso questo oggi** per registrarla.

## Memoria dei capi indossati (1.x)

Con «Indosso questo oggi» DressIt registra i capi e il giorno nel database del tuo account,
anche tra sessioni e dispositivi diversi. Lo stylist riceve gli ultimi 30 giorni registrati
e, per ogni capo, il giorno dell’ultimo utilizzo e gli utilizzi negli ultimi 30 e 90 giorni:
preferisce i capi usati poco e non messi da tempo e varia le combinazioni, rispettando meteo,
occasione e richieste esplicite.
I suggerimenti non confermati e i look solo pianificati non entrano nella memoria. Conferme
ripetute nello stesso giorno non duplicano gli utilizzi; il giorno segue il fuso orario del
dispositivo. Una conferma si annulla per qualche secondo con «Annulla», e da «I miei look» si
registrano anche i giorni passati (fino a 30). Più look nello stesso giorno (giorno, sera) sono
eventi distinti, ma un capo conta una volta al giorno. L'ultimo utilizzo di un capo (`lastWornAt`,
`YYYY-MM-DD`) si calcola sempre dallo storico.
Per un'occasione di un altro giorno (meteo dell'occasione con un giorno diverso da oggi) la card dello
stylist propone «Pianifica per domani» (o il giorno) invece di «Indosso questo oggi»: salva il look, se
non lo è già, e lo mette nel calendario di quel giorno (sera dalle 17). Se prende il posto di un altro
look pianificato per lo stesso momento lo dice («Sostituisce «Cena» per domani sera») e «Annulla» rimette
quel look; se nel frattempo il piano è cambiato (per esempio da un'altra scheda) «Annulla» non tocca nulla.
La migrazione conserva l’ultimo utilizzo già noto; non ricostruisce lo storico precedente.
La varietà è controllata anche nel codice, dopo la risposta del modello (capi sopra, sotto e abiti):
- un capo indossato ieri, se c’è un’alternativa adatta della stessa categoria (non di ieri, di stile
  simile, cioè formalità entro un livello, e senza coppie vietate col resto), viene segnalato con
  l’alternativa di calore più vicino e, a parità, meno usata di recente; se nessun outfit completo è
  senza capi di ieri, lo stylist chiede
  una volta al modello di sostituirlo;
- senza alternative il capo resta, con la spiegazione («è l’unico capo «Sotto» adatto a oggi», «anche
  gli altri li hai messi ieri», «hanno uno stile troppo diverso»);
- una combinazione già indossata negli ultimi 14 giorni viene solo segnalata, con la data; nei giorni con
  look registrati il confronto è con ciascun look intero (un look di giorno e uno di sera non formano una
  combinazione mista), negli altri con tutti i capi del giorno.
Per un’occasione futura (selettore «Quando» o ora nel messaggio) i giorni contano da quella: per domani
il capo «di ieri» è quello messo oggi.
Non è un divieto assoluto: sono avvisi sull’outfit e una richiesta esplicita dell’utente ha priorità.

## Regole «Non abbinare» (1.x)

Dalla pagina di un capo («Non abbinare con…») si vietano coppie di capi precisi; dalla pagina
«Non abbinare» (icona nell'armadio) coppie di tipi di capo: una categoria con un tipo
(es. Scarpe · sandali + Capispalla · cappotto) o tutta la categoria. Le regole valgono nel codice,
non solo nel prompt: un outfit con una coppia vietata provoca il secondo tentativo e, se resta,
viene scartato; l'outfit composto senza Gemini le rispetta. Se con il meteo e le regole non resta
nessuna combinazione possibile lo stylist non chiama Gemini e invita a ricontrollare le regole
(link «Controlla le regole» nella chat). Se invece il modello propone solo coppie vietate ma le regole
lasciano combinazioni possibili, l’outfit lo compone il codice, senza altre chiamate. Massimo 100 regole
per account; eliminare un capo elimina le sue regole.

## Dati e servizi esterni (1.x)

Account e guardaroba sono salvati sul server in PostgreSQL. Le immagini vengono
inviate all'API e a Gemini per l'analisi; con Cloudinary configurato vengono conservate
su quel servizio. Lo stylist riceve guardaroba, richiesta, conversazione recente e
storico degli utilizzi. Se autorizzi la posizione, l'API la usa per interrogare
Open-Meteo.

## Architettura (1.x)

| Componente | Ruolo | Collegamenti |
|---|---|---|
| PWA Next.js | Interfaccia, foto, chat | API via HTTPS e JWT |
| API Fastify | Autenticazione, guardaroba, suggerimenti | PostgreSQL, Gemini, Cloudinary, Open-Meteo |
| PostgreSQL | Account, capi, utilizzi e monitoraggio AI | Accesso dal backend |

**Flusso "aggiungi capo":** foto dal browser (ridimensionata lato client) → `POST /items` → `sharp` ruota (EXIF), toglie i metadati GPS e ridimensiona a 1024px → **in parallelo** Gemini estrae dalla foto gli attributi in JSON strutturato e l'immagine va su Cloudinary → riga salvata in Postgres.

**Flusso "cosa mi metto?":** la chat invia messaggio, storico e posizione (facoltativa) → l'API carica il guardaroba, legge il meteo da Open-Meteo e **applica nel codice le regole di calore e capospalla** (`services/outfitRules.ts`, sul meteo dell'occasione: fascia di calore dalla finestra dell'occasione, capospalla obbligatorio se tra uscita e rientro si scende sotto 10 °C o piove, escluso solo se anche la minima è sopra 25 °C, uno strato da togliere con un'escursione di almeno 8 gradi) (se nessuna scarpa è adatta resta la più vicina; se serve un capospalla e nessuno è adatto resta il più vicino solo se fuori di un livello di calore, altrimenti diventa facoltativo; sempre con un avviso) → se restano meno di 2 top o 2 bottom (e nessun abito) non chiama Gemini: con almeno un capo sopra e uno sotto compone nel codice una combinazione con i capi usati meno di recente (che rispetta le regole «Non abbinare»), altrimenti indica cosa aggiungere; se sono le regole «Non abbinare» a non lasciare nessuna combinazione, invita a ricontrollarle → altrimenti chiede a Gemini uno o più outfit in JSON strutturato → **ogni outfit è controllato nel codice** (solo ID dell'utente, abito oppure top + bottom, un capo per categoria, scarpe e capospalla quando servono, nessuna coppia vietata dalle regole «Non abbinare»): se qualcuno non passa, o se nessun outfit completo evita i capi di ieri che hanno un'alternativa, c'è **un solo secondo tentativo** con errori e capi di ieri spiegati al modello (vince la risposta con più outfit validi, poi senza capi di ieri), poi l'outfit arriva marcato «incompleto» e senza «Indosso questo oggi»; gli outfit con una coppia vietata vengono scartati e capi di ieri e combinazioni recenti diventano avvisi sull'outfit.

## Stack del progetto

| Livello | Scelta | Motivo |
|---|---|---|
| App (2.x) | **Flutter** (`apps/mobile`), APK per Android dal workflow «App Android» | firmata sempre con la stessa chiave: ogni versione si installa sopra la precedente |
| Dati sul telefono (2.x) | **SQLite** (`sqflite`, schema alla versione 13) e foto nella memoria riservata all'app | niente account né server; foto pulite da EXIF/GPS con il pacchetto `image` |
| Frontend (1.x) | **Next.js 16 (App Router, export statico) + React 19 + Tailwind CSS 4** (`apps/web`), vecchia versione web non più pubblicata | PWA (manifest + service worker), `<input capture>` per la fotocamera nativa, tema chiaro/scuro |
| Backend (1.x) | **Node 22 + Fastify 5 + TypeScript** | veloce, multipart nativo, rate limiting e JWT come plugin ufficiali |
| AI (1.x) | **Google Gemini (`gemini-3.8-flash`) via `@google/genai`** | un solo modello multimodale per vision e ragionamento, veloce ed economico; **output JSON vincolato** da schema (`responseJsonSchema`) e rivalidato con Zod |
| Database (1.x) | **PostgreSQL 16** + `pg` + migration SQL | array nativi (`TEXT[]`) per colori/tag/stagioni |
| Immagini (1.x) | **Disco locale** o **Cloudinary** | Cloudinary aggiunge CDN e ridimensionamento |
| Meteo | **Open-Meteo** | gratuito, senza API key; nella 2.x la richiesta parte dal telefono |
| Pubblicazione | **GitHub Pages** (sito statico) e **APK** firmato da GitHub Actions | 0 €/mese, tutto dai workflow GitHub Actions |

> Per la 1.x: il modello è configurabile con `GEMINI_MODEL` (default `gemini-3.8-flash`). Se Gemini blocca una richiesta per i filtri di sicurezza o la risposta non rispetta lo schema, l'API restituisce un errore chiaro invece di salvare dati sbagliati.

## Struttura delle cartelle

```
DressIt/
├── .github/workflows/ci.yml     # CI: typecheck + build di api e web su ogni PR
├── .github/workflows/pages.yml  # controlli e pubblicazione del sito (site/) su GitHub Pages
├── .github/workflows/mobile.yml # App Android: analisi, test, APK firmato
├── .github/workflows/agent-tools.yml # verifiche degli strumenti per agenti
├── site/                        # sito su GitHub Pages: home e informativa sulla privacy
├── docker-compose.yml           # Postgres per lo sviluppo locale (1.x)
├── docs/                        # strumenti per agenti e schede delle app concorrenti analizzate
├── apps/
│   ├── mobile/                  # App Flutter 2.x, tutto sul telefono
│   │   ├── lib/                 # app.dart, screens/ (schermate), storage/ (SQLite), stylist/ (regole), widgets/
│   │   ├── test/                # test dell'app e oracoli dello stylist
│   │   └── tool/                # script per APK, firma e oracoli
│   ├── api/                     # Backend Fastify
│   │   ├── migrations/001_init.sql
│   │   ├── Dockerfile           # alternativa al runtime Node nativo
│   │   └── src/
│   │       ├── server.ts        # bootstrap + graceful shutdown
│   │       ├── app.ts           # plugin (CORS, rate limit, multipart, JWT, static)
│   │       ├── config.ts        # validazione ENV con Zod
│   │       ├── domain.ts        # schema del capo (condiviso da AI e API)
│   │       ├── db/              # pool pg + migration runner
│   │       ├── plugins/auth.ts  # JWT + decorator `authenticate`
│   │       ├── repositories/    # query SQL (users, items)
│   │       ├── routes/          # auth, items, outfits, health
│   │       └── services/
│   │           ├── ai.ts        # ⭐ integrazione Gemini (tagging + stylist)
│   │           ├── image.ts     # normalizzazione con sharp
│   │           ├── storage.ts   # Cloudinary | disco locale
│   │           └── weather.ts   # Open-Meteo
│   └── web/                     # Frontend Next.js PWA
│       ├── public/sw.js         # service worker
│       ├── public/icons/        # icone PWA (generate da scripts/generate-icons.mjs)
│       └── src/
│           ├── app/
│           │   ├── page.tsx           # armadio (griglia + filtri)
│           │   ├── add/page.tsx       # fotocamera/galleria + coda di analisi AI
│           │   ├── item/page.tsx      # dettaglio e modifica capo
│           │   ├── assistant/page.tsx # chat stylist
│           │   ├── login/page.tsx
│           │   └── manifest.ts        # web app manifest
│           ├── components/      # AuthProvider, BottomNav, OutfitCard, ItemCard…
│           └── lib/             # client API, tipi, resize immagini, geolocalizzazione
```

## API (1.x)

| Metodo | Path | Descrizione |
|---|---|---|
| `POST` | `/auth/register` · `/auth/login` | restituisce `{ token, user }` |
| `POST` | `/auth/guest` | «Continua come ospite»: crea un utente senza email, `{ token, user }` con `isGuest: true` (massimo 5 l'ora per indirizzo) |
| `POST` | `/auth/upgrade` | l'ospite crea un account `{ email, password, displayName? }`: stesso utente, stesso armadio |
| `GET` | `/auth/me` | utente corrente; per gli ospiti anche un `token` rinnovato |
| `GET` | `/items` · `/items/:id` | guardaroba; `lastWornAt` è il giorno `YYYY-MM-DD` dell'ultimo utilizzo, calcolato dallo storico (prima era un timestamp ISO) |
| `POST` | `/items` | multipart `image` → tagging AI + salvataggio |
| `PATCH` · `DELETE` | `/items/:id` | modifica manuale / eliminazione (anche dell'immagine) |
| `POST` | `/items/wear` | `{ itemIds, timezone?, date? }` → registra i capi indossati oggi o in un giorno degli ultimi 30; `{ updated, date, inserted }` |
| `DELETE` | `/items/wear?date&itemIds=a,b` | annulla le conferme dirette di quel giorno (senza `itemIds`: tutte) → `{ removed }` |
| `GET` · `POST` | `/outfits` | look salvati · `{ title, itemIds, source?, favourite?, fromEntryId? }` (201, o 200 se la card AI è già salvata) |
| `GET` · `PATCH` · `DELETE` | `/outfits/:id` | un look: rinomina, preferito, capi (`itemIds` nel nuovo ordine) |
| `GET` · `POST` | `/outfits/calendar` | `?from&to&timezone` (massimo 62 giorni) → `{ entries }` · `{ outfitId, plannedOn, slot?, timezone? }` pianifica → `{ entry, replaced }` (`replaced`: `{ outfitId, title }` del piano aperto sostituito nello stesso giorno e momento, o `null`) |
| `POST` · `DELETE` | `/outfits/calendar/:id/wear` | conferma un look pianificato come indossato (`{ date?, timezone? }`) · annulla la conferma |
| `DELETE` | `/outfits/calendar/:id` | toglie una voce del calendario (e i suoi utilizzi) |
| `POST` | `/outfits/wear` | `{ outfitId }` oppure `{ itemIds, title? }`, più `date?`, `slot?` (giorno, sera, altro), `timezone?` → `{ entry, outcome }` |
| `GET` | `/weather?lat&lon` | meteo attuale |
| `POST` | `/outfits/suggest` | `{ message, history, location?, timezone }` → `{ reply, outfits[] (con complete, problems), weather, missingCategories, rulesBlocked }` |
| `GET` | `/mismatch-rules` | regole «Non abbinare» `{ rules, limit }`, con nome e foto dei capi |
| `POST` | `/mismatch-rules` | `{ kind: "capo", itemIds: [a, b] }` o `{ kind: "categoria", a: { category, subcategory? }, b }` → `{ rule, created }`: 201 nuova, 200 già presente, 404 capo non tuo, 409 oltre 100 |
| `DELETE` | `/mismatch-rules/:id` | elimina una regola |
| `POST` | `/mcp` | server MCP (Streamable HTTP, senza sessioni) con `list_items`, `suggest_outfit`, `log_wear`: vedi sotto |
| `GET` | `/health` | health check |
| `GET` | `/admin/stats` · `/admin/users` · `/admin/items` | **solo admin**: statistiche, utenti, ultimi capi analizzati |
| `DELETE` | `/admin/users/:id` | **solo admin**: elimina un account con tutti i suoi capi e immagini |

### Usare l'armadio da Claude (MCP)

`POST /mcp` è un server [MCP](https://modelcontextprotocol.io). Con lui Claude o un altro assistente
usa il tuo armadio senza aprire la PWA: «cosa mi metto stasera?», «segna che oggi ho messo la
giacca blu». È fatto con l'SDK ufficiale `@modelcontextprotocol/sdk` (MIT) e ha tre strumenti:

| Strumento | Cosa fa |
|---|---|
| `list_items` | i tuoi capi, filtrabili per `category`, `season`, `formality` e testo (`search`), fino a `limit` (di base 50); `lastWornAt` è un giorno `YYYY-MM-DD` |
| `suggest_outfit` | lo stesso stylist della chat: fino a 3 outfit per `occasion`, con il meteo se passi `location` e solo con i tuoi capi; massimo 15 chiamate al minuto per utente |
| `log_wear` | segna come indossati gli `item_ids` di un look, oggi o in un giorno (`date`) degli ultimi 30; tutto o niente, senza doppioni |

L'accesso usa lo stesso token delle API, che vale 30 giorni e dà accesso a tutto il tuo armadio:
trattalo come una password. Ogni strumento vede solo i capi dell'utente del token. Il limite è di
30 richieste al minuto su `/mcp`. Le chiamate a Gemini contano come quelle della chat, quindi
nessun costo in più.

```bash
API=http://localhost:4000                     # l'API in locale (vedi Sviluppo locale)
TOKEN=$(curl -s "$API/auth/login" -H 'content-type: application/json' \
  -d '{"email":"tu@esempio.it","password":"…"}' | node -pe 'JSON.parse(require("fs").readFileSync(0)).token')
claude mcp add --transport http dressit "$API/mcp" --header "Authorization: Bearer $TOKEN"   # Claude Code
```

Con Claude Desktop o un altro client vanno indicati lo stesso indirizzo `…/mcp` e l'header
`Authorization: Bearer <token>`. Ai connettori personalizzati di claude.ai serve invece OAuth,
che qui non c'è ancora.

## Sviluppo locale (1.x)

Richiede Node.js 22+, npm e Docker per il database. Esegui i comandi dalla radice del repository.

```bash
docker compose up -d                          # Postgres su :5432

cd apps/api
cp .env.example .env                          # compila le variabili obbligatorie del file
npm ci
npm run build
node --env-file=.env dist/db/migrate.js
npm run dev                                   # http://localhost:4000

cd ../web
cp .env.example .env.local
npm ci
npm run dev                                   # http://localhost:3000
```

Per verificare typecheck e build di entrambe le app, dalla radice:

```bash
npm ci
npm run check
```

I test dell'API (`cd apps/api && npm test`) girano senza database. Quelli del server MCP su un
database vero partono se `TEST_DATABASE_URL` punta a un database usa e getta con "test" nel nome,
perché lo svuotano. Con il Postgres di `docker compose`:

```bash
docker compose exec db createdb -U dressit dressit_test
TEST_DATABASE_URL=postgres://dressit:dressit@127.0.0.1:5432/dressit_test npm test
```

Per provare la fotocamera da telefono in locale serve HTTPS (es. `npx next dev --experimental-https` o un tunnel tipo ngrok).

## Pubblicazione (gratuita: GitHub Pages e APK)

- **Sito** → GitHub Pages, <https://lorenzomp7.github.io/DressIt/>: home e [informativa sulla privacy](https://lorenzomp7.github.io/DressIt/privacy/), file statici di `site/` (workflow `pages.yml`, a ogni push su `main` che tocca `site/`). La vecchia PWA di `apps/web` non si pubblica più.
- **App Android** → l'APK lo compila e lo firma il workflow `mobile.yml` a ogni push su `main` o `main_claude` che tocca `apps/mobile`.

La VM e la riserva su Render non ci sono più: `apps/api` e `apps/web` restano nella repo come riferimento e si avviano
in locale (vedi *Sviluppo locale*; le variabili d'ambiente dell'API sono descritte in `apps/api/.env.example`).

1. In **Settings → Secrets and variables → Actions** del repo servono solo i secret della firma dell'APK:

   | Tipo | Nome | Valore |
   |---|---|---|
   | Secret | `ANDROID_KEYSTORE_BASE64` | chiave fissa dell'APK (workflow `mobile.yml`): il file `.p12` (PKCS12) in base64, su una riga (Linux: `base64 -w0 chiave.p12`; Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes('chiave.p12'))`); senza, la build dell'APK si ferma (nelle pull request senza questi secret usa la chiave di debug) |
   | Secret | `ANDROID_KEYSTORE_PASSWORD` | password del `.p12`, uguale per file e chiave |
   | Secret | `ANDROID_KEY_ALIAS` | alias della chiave nel `.p12`: `dressit` |

2. **Settings → Pages → Source: GitHub Actions**.
3. L'app si installa dall'APK: workflow *App Android* → ultima esecuzione riuscita → allegato `DressIt-apk` (serve l'accesso a GitHub). Il sito <https://lorenzomp7.github.io/DressIt/> ha la home e l'informativa sulla privacy.

### Accesso admin (1.x)

1. Imposta `ADMIN_EMAILS` nell'`.env` dell'API con la tua email (più email separate da virgola) e riavvia l'API.
2. Nell'app **registrati** (o accedi) con quella email: in alto a destra nell'armadio compare l'icona 🛡️ che apre `/admin`.
3. Il pannello mostra:
   - **Panoramica:** utenti e capi totali/ultimi 7 giorni, chiamate AI con tasso d'errore e latenza media/p95 (analisi foto e stylist separati), capi per categoria, ultimi errori AI.
   - **Utenti:** elenco con numero di capi e chiamate AI; puoi vederne i capi o eliminare l'account.
   - **Capi:** gli ultimi capi caricati con foto e tag generati dall'AI, per valutarne la qualità.

Il ruolo è verificato a ogni richiesta dal backend: togliendo un'email da `ADMIN_EMAILS` l'accesso viene revocato al riavvio successivo. Nessuna password admin è scritta nel codice.

### Note sull'API

- **Sicurezza:** password con bcrypt (cost 12), JWT a 30 giorni (ospiti: 90 giorni dall'ultimo uso, rinnovati all'apertura dell'app), rate limit globale e più stretto su login e AI, metadati EXIF/GPS rimossi dalle foto, ID restituiti dall'AI verificati contro il DB, ENV validate all'avvio.
- **Costi AI:** il tagging usa `thinkingLevel: LOW` su immagini da 1024px; lo stylist usa `thinkingLevel: MEDIUM` e mette istruzioni + guardaroba (che cambiano di rado) all'inizio del prompt, così la cache implicita di Gemini li riutilizza.

## Strumenti per lo sviluppo con agenti

Il repository integra agent-skills, Playwriter, Vibetest, configurazione
MCP per container-use e Gemini CLI. Sono strumenti di sviluppo, separati dalle
dipendenze dell'app. Istruzioni e prerequisiti in
[development-tools.md](docs/agents/development-tools.md), scenari DressIt in
[qa.md](docs/agents/qa.md).

Gli strumenti si eseguono sul computer dello sviluppatore, su un host dell'agente
o nei workflow GitHub Actions configurati. La presenza nel repository non li
abilita automaticamente in ChatGPT o Claude Code: il client deve caricare la
configurazione e l'host deve avere i prerequisiti.

Dalla radice, esegui `npm run check` per i controlli del progetto e `npm run agent:test:browser` dopo la build del frontend per la verifica locale del browser.

| Strumento | Utilizzo |
|---|---|
| agent-skills | Procedure per sviluppo e revisione |
| Playwriter | Controllo e verifiche del browser collegato |
| Vibetest | Esplorazione e test browser con modello configurato |
| container-use | Ambienti isolati su un host con Docker |
| Gemini CLI | Assistente da terminale con autenticazione propria |
| REA (server MCP `rea` in `.mcp.json`, attivo anche nel cloud; skill `rea`) e `scripts/apk/analizza_apk.py` | Analisi delle app di guardaroba concorrenti dai loro APK: schede in [docs/app-analizzate](docs/app-analizzate/README.md) |

Le verifiche browser in CI usano risposte API simulate; non attestano il
funzionamento del deploy, delle credenziali Google o delle chiamate AI reali.

## Stato delle verifiche (1.x)

Per la 2.x il workflow «App Android» esegue a ogni push su `main` o `main_claude` che tocca `apps/mobile` l'analisi, i test e i controlli dell'APK; le verifiche che seguono riguardano solo la 1.x.

Verifiche concluse il **17 novembre 2026** sul commit di merge
[`d733cbf`](https://github.com/lorenzomp7/DressIt/commit/d733cbf24c76013bffa0335c229cfc0350e72c06)
della [PR #3](https://github.com/lorenzomp7/DressIt/pull/3), integrata in `main`.

| Verifica | Risultato | Esecuzione |
|---|---|---|
| API: typecheck e build | Superata | [CI](https://github.com/lorenzomp7/DressIt/actions/runs/44152288645) |
| Web: typecheck e build | Superata | [CI](https://github.com/lorenzomp7/DressIt/actions/runs/44152288645) |
| Inizializzazione protocollo MCP | Superata, senza chiamate API ai modelli | [Agent tools](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525) |
| Runtime browser | Superata: frontend con risposte API simulate e ciclo di avvio/chiusura browser Vibetest | [Agent tools](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525) |
| Runtime container-use | Superata: ambiente isolato e comando eseguito nel container | [Agent tools](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525) |

Questi risultati riguardano il commit indicato. Non verificano le chiamate reali a
Gemini, l'autenticazione Google, la qualità dei suggerimenti AI, le migrazioni su
un database di produzione o il deploy. Le esecuzioni precedenti fallite
degli strumenti sono state seguite dalle esecuzioni riuscite riportate sopra.

## Risultati CI — 17 novembre 2026

Verifiche della [PR #3](https://github.com/lorenzomp7/DressIt/pull/3), head
`08df07c35827b8078a3c6d08307728086dd1bcb4` e merge
`d733cbf24c76013bffa0335c229cfc0350e72c06`: tutte terminate con esito positivo;
nessun fallimento nelle esecuzioni controllate.

| Ambito | Risultato effettivo |
|---|---|
| Typecheck e build | API e web superati: [CI PR](https://github.com/lorenzomp7/DressIt/actions/runs/44152217746), [CI merge](https://github.com/lorenzomp7/DressIt/actions/runs/44152288645). |
| Browser con fixture | Job Runtime · browser superato con risposte API simulate; non verifica il deploy o servizi esterni reali. |
| Runtime container | Job Runtime · container superato senza credenziali del modello. |
| Protocollo MCP | Inizializzazione superata senza chiamate API. |
| AI reale | Non testata: nessuna attestazione sul funzionamento delle credenziali Google, sul tagging o sui suggerimenti Gemini reali. |

Esecuzioni Agent tools: [head push](https://github.com/lorenzomp7/DressIt/actions/runs/44152038770),
[PR](https://github.com/lorenzomp7/DressIt/actions/runs/44152217838),
[merge](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525).
Gli step di preparazione browser/container saltati nella matrice sono condizionali:
non costituiscono prove eseguite.
