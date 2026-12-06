# DressIt 👗✨

Fotografa i tuoi vestiti, l'AI li cataloga e ti suggerisce outfit in base a meteo, occasione, stile e capi indossati nei giorni precedenti.

## Funzionalità

- **Accesso anche senza account:** «Continua come ospite» come in FreeWay; l'ospite può creare un account in qualsiasi momento senza perdere l'armadio.
- **Guardaroba digitale:** foto da fotocamera o galleria, catalogazione AI, filtri e modifica manuale dei capi.
- **Stylist in chat:** fino a tre proposte con immagini e spiegazioni, usando i capi del tuo account.
- **Meteo facoltativo:** la posizione permette di adattare i consigli alle condizioni locali.
- **Memoria degli utilizzi:** conferma «Indosso questo oggi» per aiutare lo stylist a variare capi e combinazioni.
- **Regole «Non abbinare»:** due capi precisi (dalla pagina del capo) o due tipi di capo (es. sandali e cappotto, dalla pagina «Non abbinare») che lo stylist non propone mai insieme.
- **PWA per smartphone:** utilizzabile dal browser e aggiungibile alla schermata Home su Android e iPhone.
- **Pannello amministratore:** statistiche, utenti, capi e monitoraggio delle chiamate AI.

## Primi passi

1. Apri l'indirizzo del frontend fornito dal tuo deploy e crea un account.
2. Aggiungi le foto dei tuoi capi e controlla i tag riconosciuti dall'AI.
3. Apri la chat e descrivi l'occasione, ad esempio «Un outfit casual per l'ufficio».
4. Consenti la posizione se vuoi consigli basati sul meteo.
5. Quando scegli una proposta, premi **Indosso questo oggi** per registrarla.

Su iPhone, apri il sito in Safari e usa **Condividi → Aggiungi alla schermata Home**.
Su Android, usa l'opzione di installazione o aggiunta alla schermata Home del browser.
Le funzioni di account, guardaroba e AI richiedono la connessione Internet.

## Memoria dei capi indossati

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

## Regole «Non abbinare»

Dalla pagina di un capo («Non abbinare con…») si vietano coppie di capi precisi; dalla pagina
«Non abbinare» (icona nell'armadio) coppie di tipi di capo: una categoria con un tipo
(es. Scarpe · sandali + Capispalla · cappotto) o tutta la categoria. Le regole valgono nel codice,
non solo nel prompt: un outfit con una coppia vietata provoca il secondo tentativo e, se resta,
viene scartato; l'outfit composto senza Gemini le rispetta. Se con il meteo e le regole non resta
nessuna combinazione possibile lo stylist non chiama Gemini e invita a ricontrollare le regole
(link «Controlla le regole» nella chat). Se invece il modello propone solo coppie vietate ma le regole
lasciano combinazioni possibili, l’outfit lo compone il codice, senza altre chiamate. Massimo 100 regole
per account; eliminare un capo elimina le sue regole.

## Dati e servizi esterni

Account e guardaroba sono salvati sul server in PostgreSQL. Le immagini vengono
inviate all'API e a Gemini per l'analisi; con Cloudinary configurato vengono conservate
su quel servizio. Lo stylist riceve guardaroba, richiesta, conversazione recente e
storico degli utilizzi. Se autorizzi la posizione, l'API la usa per interrogare
Open-Meteo.

## Architettura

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
| Frontend | **Next.js 16 (App Router, export statico) + React 19 + Tailwind CSS 4**, pubblicato su **GitHub Pages** | PWA installabile (manifest + service worker), `<input capture>` per la fotocamera nativa, tema chiaro/scuro |
| Backend | **Node 22 + Fastify 5 + TypeScript** | veloce, multipart nativo, rate limiting e JWT come plugin ufficiali |
| AI | **Google Gemini (`gemini-3.8-flash`) via `@google/genai`** | un solo modello multimodale per vision e ragionamento, veloce ed economico; **output JSON vincolato** da schema (`responseJsonSchema`) e rivalidato con Zod |
| Database | **PostgreSQL 16** (container sulla VM Oracle) + `pg` + migration SQL | dati su volume persistente, non raggiungibile da Internet; array nativi (`TEXT[]`) per colori/tag/stagioni |
| Immagini | **Disco della VM** (volume Docker) o **Cloudinary** | sulla VM le foto restano tra un riavvio e l'altro; Cloudinary aggiunge CDN e ridimensionamento |
| Meteo | **Open-Meteo** | gratuito, senza API key |
| Deploy | **GitHub Pages + VM Oracle Cloud Always Free** (Docker + Caddy) | 0 €/mese, API sempre accesa, HTTPS automatico; tutto dai workflow GitHub Actions |

> Il modello è configurabile con `GEMINI_MODEL` (default `gemini-3.8-flash`). Se Gemini blocca una richiesta per i filtri di sicurezza o la risposta non rispetta lo schema, l'API restituisce un errore chiaro invece di salvare dati sbagliati.

## Struttura delle cartelle

```
DressIt/
├── .github/workflows/ci.yml     # CI: typecheck + build di api e web su ogni PR
├── .github/workflows/pages.yml  # build del frontend e pubblicazione su GitHub Pages
├── .github/workflows/deploy-backend.yml # API + Postgres sulla VM Oracle
├── deploy/                      # compose, Caddy e guida della VM (deploy/README.md)
├── docker-compose.yml           # Postgres per lo sviluppo locale
├── apps/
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

## API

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
| `GET` | `/health` | health check (usato dal workflow di deploy) |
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
API=https://dressit.<IP con i trattini>.sslip.io        # o il tuo API_HOST
TOKEN=$(curl -s "$API/auth/login" -H 'content-type: application/json' \
  -d '{"email":"tu@esempio.it","password":"…"}' | node -pe 'JSON.parse(require("fs").readFileSync(0)).token')
claude mcp add --transport http dressit "$API/mcp" --header "Authorization: Bearer $TOKEN"   # Claude Code
```

Con Claude Desktop o un altro client vanno indicati lo stesso indirizzo `…/mcp` e l'header
`Authorization: Bearer <token>`. Ai connettori personalizzati di claude.ai serve invece OAuth,
che qui non c'è ancora.

## Sviluppo locale

Richiede Node.js 22+, npm e Docker per il database. Esegui i comandi dalla radice del repository.

```bash
docker compose up -d                          # Postgres su :5432

cd apps/api
cp .env.example .env                          # inserisci GEMINI_API_KEY e JWT_SECRET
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

Per provare la fotocamera da telefono in locale serve HTTPS (es. `npx next dev --experimental-https` o un tunnel tipo ngrok); in produzione HTTPS c'è già (GitHub Pages per il frontend, Caddy con Let's Encrypt per l'API).

## Deploy (gratuito: GitHub Pages + VM Oracle)

- **Sito** → GitHub Pages, <https://lorenzomp7.github.io/DressIt/>: home e [informativa sulla privacy](https://lorenzomp7.github.io/DressIt/privacy/), file statici di `site/` (workflow `pages.yml`, a ogni push su `main` che tocca `site/`). La vecchia PWA di `apps/web` non si pubblica più.
- **API + PostgreSQL** → una VM Oracle Cloud *Always Free* condivisa con gli altri progetti, 0 €/mese, sempre accesa
  (workflow `deploy-backend.yml`, a ogni push su `main` che tocca `apps/api` o `deploy`).

1. **Crea la VM** una volta sola seguendo [deploy/README.md](deploy/README.md).
2. In **Settings → Secrets and variables → Actions** del repo:

   | Tipo | Nome | Valore |
   |---|---|---|
   | Secret | `VM_HOST` | IP pubblico della VM (secret e non variabile: GitHub lo nasconde nei log) |
   | Secret | `VM_SSH_KEY` | chiave privata SSH della VM |
   | Secret | `POSTGRES_PASSWORD` | password del database, solo lettere e numeri (es. `openssl rand -hex 24`) |
   | Secret | `JWT_SECRET` | almeno 32 caratteri casuali (es. `openssl rand -hex 32`) |
   | Secret | `GEMINI_API_KEY` | da [Google AI Studio](https://aistudio.google.com/apikey) → *Create API key*; facoltativa: senza, l'app parte con l'AI spenta (aggiunta dei capi e stylist rispondono «Assistente AI non attivo») |
   | Secret | `CLOUDINARY_URL` | facoltativa: `cloudinary://<key>:<secret>@<cloud_name>`; senza, le foto restano sul disco della VM |
   | Variable | `ADMIN_EMAILS` | email degli amministratori, separate da virgola |
   | Variable | `GEMINI_MODEL` | facoltativa, di base `gemini-3.8-flash` |
   | Variable | `API_HOST` | facoltativa: dominio tuo per l'API (record DNS `A` verso la VM) |
   | Variable | `CORS_ORIGIN` | facoltativa, di base `https://lorenzomp7.github.io`; aggiungi qui un eventuale dominio custom del frontend |
   | Secret | `BACKUP_FERNET_KEY` | facoltativa: attiva il backup su Google Drive insieme a `RCLONE_DRIVE_TOKEN` (vedi [deploy/README.md](deploy/README.md#backup-su-google-drive-dressit)) |
   | Secret | `RCLONE_DRIVE_TOKEN` | facoltativa: token OAuth di rclone per il tuo Google Drive |
   | Secret | `ANDROID_KEYSTORE_BASE64` | chiave fissa dell'APK (workflow `mobile.yml`): il file `.p12` (PKCS12) in base64, su una riga (Linux: `base64 -w0 chiave.p12`; Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes('chiave.p12'))`); senza, la build dell'APK si ferma (nelle pull request senza questi secret usa la chiave di debug) |
   | Secret | `ANDROID_KEYSTORE_PASSWORD` | password del `.p12`, uguale per file e chiave |
   | Secret | `ANDROID_KEY_ALIAS` | alias della chiave nel `.p12`: `dressit` |

3. **Settings → Pages → Source: GitHub Actions**.
4. Da **Actions** lancia *Deploy backend* e poi *GitHub Pages* (*Run workflow*). L'API risponde su
   `https://dressit.<IP con i trattini>.sslip.io` e applica le migration all'avvio; il frontend la usa in automatico.
5. L'app si installa dall'APK: workflow *App Android* → ultima esecuzione riuscita → allegato `DressIt-apk` (serve l'accesso a GitHub). Il sito <https://lorenzomp7.github.io/DressIt/> ha la home e l'informativa sulla privacy.

### Accesso admin

1. Imposta la variabile `ADMIN_EMAILS` con la tua email (più email separate da virgola) e rilancia *Deploy backend*.
2. Nell'app **registrati** (o accedi) con quella email: in alto a destra nell'armadio compare l'icona 🛡️ che apre `/admin`.
3. Il pannello mostra:
   - **Panoramica:** utenti e capi totali/ultimi 7 giorni, chiamate AI con tasso d'errore e latenza media/p95 (analisi foto e stylist separati), capi per categoria, ultimi errori AI.
   - **Utenti:** elenco con numero di capi e chiamate AI; puoi vederne i capi o eliminare l'account.
   - **Capi:** gli ultimi capi caricati con foto e tag generati dall'AI, per valutarne la qualità.

Il ruolo è verificato a ogni richiesta dal backend: togliendo un'email da `ADMIN_EMAILS` l'accesso viene revocato al deploy successivo. Nessuna password admin è scritta nel codice.

### Variabili d'ambiente dell'API

Sulla VM le imposta il workflow a partire da secret e variabili del repo (`deploy/compose.yml`).

| Variabile | Da dove arriva | Note |
|---|---|---|
| `DATABASE_URL` | automatica | Postgres nel container `dressit-db`, rete interna, nessun SSL necessario |
| `JWT_SECRET` | secret | obbligatoria |
| `GEMINI_API_KEY` | secret | facoltativa: senza, l'AI resta spenta (503 «Assistente AI non attivo») |
| `CLOUDINARY_URL` | secret | facoltativa |
| `ADMIN_EMAILS`, `GEMINI_MODEL` | variabili | facoltative |
| `GUEST_INACTIVE_DAYS` | variabile, di base `90` | giorni dopo l'ultimo uso in cui scade l'accesso di un ospite; ogni notte gli ospiti più vecchi vengono cancellati con le foto (gli account mai) |
| `CORS_ORIGIN` | variabile, di base `https://lorenzomp7.github.io` | lista separata da virgole |
| `PUBLIC_API_URL` | automatica (`https://` + host dell'API) | usata per gli URL delle immagini salvate su disco |
| `GEMINI_BASE_URL` | opzionale | endpoint alternativo (proxy aziendale o mock per i test) |
| `DATABASE_SSL` | opzionale | `true` solo con un Postgres gestito esterno |

Il frontend legge `NEXT_PUBLIC_API_URL` (host dell'API) e `NEXT_PUBLIC_BASE_PATH` (`/DressIt`) **in fase di build**:
li imposta `pages.yml`; se cambi `VM_HOST` o `API_HOST` rilancia *GitHub Pages*.

### Note per la produzione

- **Sempre online:** l'API gira 24/7 sulla VM (niente sleep, niente keep-alive). GitHub Pages non permette
  header HTTP personalizzati: `nosniff` lo imposta già GitHub, `Referrer-Policy` è ora un tag `<meta>` nella
  pagina, `Permissions-Policy` non è più applicato (la fotocamera la chiede comunque il browser).
- **Backup:** con i secret `BACKUP_FERNET_KEY` e `RCLONE_DRIVE_TOKEN` il container `dressit-backup` salva
  ogni notte il database (e ogni settimana le foto) su Google Drive, cifrati, con 30 giorni di conservazione.
  Attivazione, controlli e ripristino sono in [deploy/README.md](deploy/README.md#backup-su-google-drive-dressit).
  Copia manuale al volo: `sudo docker exec dressit-db pg_dump -U dressit dressit > dressit.sql`.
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

## Stato delle verifiche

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
