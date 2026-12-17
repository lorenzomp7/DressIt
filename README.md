# DressIt 👗✨

**English** · [Italiano](README.it.md)

Your wardrobe on your phone, with a stylist that sends your photos nowhere. DressIt is a free Android app: you photograph your clothes, organise them and get suggestions on what to wear based on weather, occasion, style and what you wore recently.

> The app itself is in Italian. Italian screen labels are quoted below with an English gloss where it helps.

## DressIt 2.x today (in development, 2.0.0-dev)

The test server was shut down (7 December 2026): the 1.x APKs no longer work. 2.x is the Flutter app in `apps/mobile` (database schema version 13), fully on the phone: no account, no server, data in a SQLite database and photos in the app's own storage. The 2.x APK is not a released version yet: you download it from the "App Android" workflow (see *Publishing*).

**Already in the app**

- **Wardrobe:** items with photos (camera or the Android photo picker), reduced to 1600 px on the long side and stripped of EXIF/GPS; "Aggiungi" (add) in steps (photo, review, done); item status (available, in the wash, lent out, archived) and "Non propormelo per ora" (don't suggest it for now); search and filters (including colour, style and "not worn for" 30/60/90 days) and sorting, including by last wear; price and purchase date with cost per wear; item versatility and "Capi orfani" (orphan items); "Annulla" (undo) snackbars instead of "Sei sicuro?" (are you sure?) dialogs.
- **Looks and calendar:** saved looks, style votes with reasons, the week plan (today plus 6 days, confirmed with "Confermo" on the day) and "Pronti per oggi" (saved looks that suit today's weather).
- **Rule-based stylist, no AI:** a port of `outfitRules.ts` checked against the oracle (see `apps/mobile/tool/README_oracolo.md`); personal temperature limits per item; the last 20 proposals ("Ultime proposte", with the weather numbers used but never the place), from which you can tap "L'ho indossata oggi" (I wore it today) or "Salva come look" (save as look); a wish list of the categories the stylist said were missing.
- **Worn items:** "Oggi ho indossato" (today I wore) from the home screen, for today or a past day you pick (yesterday or any day up to a year back, never the future; the weather is saved only if the stylist read it that same day), "L'ho indossata oggi" from a proposal, "Confermo" on a look planned for today. Each item shows how many times it was worn and the last time, with the list of dates and that day's weather (whole degrees and rain only, never the place).
- **Wardrobe care:** statistics, a review of forgotten items ("Tienilo" keep it, "In magazzino" in storage until a date, "Dona o vendi" donate or sell), capsules and "Valigia" (suitcase) trips (city from a built-in list, 1 to 14 days, one look per day, packing checklist).
- **Weather:** Open-Meteo with coordinates rounded to two decimals; a city from the list or "Senza meteo" (no weather); the location permission is asked only when you tap "Usa la mia posizione" (use my location). Cold/heat sensitivity and hand-set weather presets in Settings.
- **Accessibility and settings:** TalkBack descriptions, respect for reduced motion, micro-confirmations that can be switched off in "Animazioni e vibrazione" (no permission needed), loading skeletons everywhere.
- **About screen:** version, credits, website, privacy policy and contact.

**Not there yet**

- ML Kit and Gemini Nano (on-device AI).
- Encrypted backup and Google Drive.
- "Non abbinare" (don't pair) rules: they cannot be created or saved in the app yet.
- Logging worn items for past days.

Android permissions: camera, photo picker, approximate location (optional, weather only) and Internet. Android automatic backup is turned off. Details in the [privacy policy](https://lorenzomp7.github.io/DressIt/privacy/).

**Getting started (2.x)**

1. Download the APK from the "App Android" workflow (latest successful run → artifact `DressIt-apk`; GitHub sign-in required); Android 8.0 or later is needed.
2. Add photos of your clothes and fill in the details (category, colours, season).
3. Choose the weather source: your approximate location, a city from the list, or "Senza meteo".
4. Open the stylist, describe the occasion and, when you pick a proposal, tap "L'ho indossata oggi".

DressIt is Android only: there is no iPhone version and the old web version is no longer published. In 1.x, account, wardrobe and AI all needed the Internet; 2.x uses the Internet only for the weather.

Checks, from `apps/mobile`:

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

> **From here on, the README describes version 1.x** (`apps/api`, `apps/web`), kept as a reference: the server is off and the code is no longer developed.

## DressIt 1.x: how it was

Photograph your clothes, the AI catalogues them and suggests outfits based on weather, occasion, style and the items you wore in the previous days.

## 1.x features

- **Sign in, or not:** "Continua come ospite" (continue as guest) as in FreeWay; a guest can create an account at any time without losing the wardrobe.
- **Digital wardrobe:** photos from camera or gallery, AI cataloguing, filters and manual editing of items.
- **Stylist chat:** up to three proposals with images and explanations, using the items in your account.
- **Optional weather:** location lets advice adapt to local conditions.
- **Wear memory:** confirm "Indosso questo oggi" (I'm wearing this today) so the stylist can vary items and combinations.
- **"Non abbinare" rules:** two specific items (from the item page) or two item types (e.g. sandals and coat, from the "Non abbinare" page) that the stylist never proposes together.
- **Android app:** installed from the APK built by the "App Android" workflow (see *Publishing*); the old web version (PWA) is no longer published.
- **Admin panel:** statistics, users, items and monitoring of AI calls.

## 1.x getting started

1. Add photos of your clothes and check the tags recognised by the AI.
2. Open the chat and describe the occasion, for example "A casual outfit for the office".
3. Allow location if you want weather-based advice.
4. When you pick a proposal, press **Indosso questo oggi** to record it.

## Worn-items memory (1.x)

With "Indosso questo oggi", DressIt records the items and the day in your account's database,
across sessions and devices. The stylist receives the last 30 recorded days and, for each item,
the day of its last wear and its wears in the last 30 and 90 days: it prefers items worn little
or not worn for a while and varies combinations, while respecting weather, occasion and explicit
requests.
Unconfirmed suggestions and merely planned looks do not enter the memory. Repeated confirmations
on the same day do not duplicate wears; the day follows the device's time zone. A confirmation can
be undone for a few seconds with "Annulla", and from "I miei look" (my looks) past days can be
recorded too (up to 30). Several looks on the same day (day, evening) are distinct events, but an
item counts once per day. An item's last wear (`lastWornAt`, `YYYY-MM-DD`) is always computed from
the history.
For an occasion on another day (the occasion's weather has a day other than today) the stylist card
offers "Pianifica per domani" (plan for tomorrow, or the day) instead of "Indosso questo oggi": it
saves the look, if it isn't already, and puts it in that day's calendar (evening from 17:00). If it
replaces another look planned for the same moment it says so ("Sostituisce «Cena» per domani sera",
i.e. it replaces "Dinner" for tomorrow evening) and "Annulla" puts that look back; if the plan has
changed in the meantime (for example from another tab) "Annulla" touches nothing.
The migration keeps the last wear already known; it does not rebuild the earlier history.
Variety is also checked in code, after the model's answer (tops, bottoms and dresses):
- an item worn yesterday, if there is a suitable alternative in the same category (not worn
  yesterday, of a similar style, meaning formality within one level, and with no forbidden pairs
  with the rest), is flagged with the alternative of the closest warmth and, if tied, the least
  recently used; if no complete outfit is free of yesterday's items, the stylist asks the model
  once to replace it;
- without alternatives the item stays, with an explanation ("it's the only "Bottom" suitable for
  today", "you wore the others yesterday too", "their style is too different");
- a combination already worn in the last 14 days is only flagged, with the date; on days with
  recorded looks the comparison is with each whole look (a day look and an evening look do not
  form a mixed combination), otherwise with all of that day's items.
For a future occasion ("Quando" selector or a time in the message) the days count from that
occasion: for tomorrow, the "yesterday" item is the one worn today.
It is not an absolute ban: these are warnings on the outfit, and an explicit user request takes
priority.

## "Non abbinare" rules (1.x)

From an item's page ("Non abbinare con…", don't pair with…) you forbid pairs of specific items;
from the "Non abbinare" page (icon in the wardrobe) pairs of item types: a category with a type
(e.g. Shoes · sandals + Outerwear · coat) or a whole category. The rules apply in code, not only
in the prompt: an outfit with a forbidden pair triggers the second attempt and, if it remains, is
discarded; the outfit composed without Gemini respects them. If, given the weather and the rules,
no combination is left, the stylist does not call Gemini and invites you to review the rules
("Controlla le regole" link in the chat). If instead the model proposes only forbidden pairs but
the rules leave possible combinations, the code composes the outfit, with no further calls.
Maximum 100 rules per account; deleting an item deletes its rules.

## Data and external services (1.x)

Account and wardrobe are stored on the server in PostgreSQL. Images are sent to the API and to
Gemini for analysis; with Cloudinary configured they are kept on that service. The stylist
receives the wardrobe, the request, the recent conversation and the wear history. If you allow
location, the API uses it to query Open-Meteo.

## Architecture (1.x)

| Component | Role | Connections |
|---|---|---|
| Next.js PWA | Interface, photos, chat | API over HTTPS and JWT |
| Fastify API | Authentication, wardrobe, suggestions | PostgreSQL, Gemini, Cloudinary, Open-Meteo |
| PostgreSQL | Accounts, items, wears and AI monitoring | Accessed by the backend |

**"Add item" flow:** photo from the browser (resized client-side) → `POST /items` → `sharp` rotates (EXIF), strips the GPS metadata and resizes to 1024px → **in parallel** Gemini extracts the attributes from the photo as structured JSON and the image goes to Cloudinary → row saved in Postgres.

**"What do I wear?" flow:** the chat sends the message, history and location (optional) → the API loads the wardrobe, reads the weather from Open-Meteo and **applies the warmth and outerwear rules in code** (`services/outfitRules.ts`, on the occasion's weather: warmth band from the occasion window, outerwear mandatory if between leaving and returning it drops below 10 °C or rains, excluded only if even the minimum is above 25 °C, a layer to take off with a swing of at least 8 degrees) (if no shoes are suitable the closest stays; if outerwear is needed and none is suitable the closest stays only if it is off by one warmth level, otherwise it becomes optional; always with a warning) → if fewer than 2 tops or 2 bottoms remain (and no dress) it does not call Gemini: with at least one top and one bottom it composes a combination in code from the least recently used items (respecting the "Non abbinare" rules), otherwise it says what to add; if the "Non abbinare" rules leave no combination, it invites you to review them → otherwise it asks Gemini for one or more outfits as structured JSON → **every outfit is checked in code** (only the user's IDs, a dress or top + bottom, one item per category, shoes and outerwear when needed, no pair forbidden by the "Non abbinare" rules): if any fails, or if no complete outfit avoids yesterday's items that have an alternative, there is **a single second attempt** with the errors and yesterday's items explained to the model (the answer with more valid outfits wins, then the one without yesterday's items), then the outfit arrives marked "incompleto" (incomplete) and without "Indosso questo oggi"; outfits with a forbidden pair are discarded, and yesterday's items and recent combinations become warnings on the outfit.

## Project stack

| Layer | Choice | Why |
|---|---|---|
| App (2.x) | **Flutter** (`apps/mobile`), Android APK from the "App Android" workflow | always signed with the same key: each version installs over the previous one |
| Data on the phone (2.x) | **SQLite** (`sqflite`, schema version 13) and photos in the app's own storage | no account or server; photos stripped of EXIF/GPS with the `image` package |
| Frontend (1.x) | **Next.js 16 (App Router, static export) + React 19 + Tailwind CSS 4** (`apps/web`), old web version no longer published | PWA (manifest + service worker), `<input capture>` for the native camera, light/dark theme |
| Backend (1.x) | **Node 22 + Fastify 5 + TypeScript** | fast, native multipart, rate limiting and JWT as official plugins |
| AI (1.x) | **Google Gemini (`gemini-3.8-flash`) via `@google/genai`** | a single multimodal model for vision and reasoning, fast and cheap; **JSON output constrained** by a schema (`responseJsonSchema`) and revalidated with Zod |
| Database (1.x) | **PostgreSQL 16** + `pg` + SQL migrations | native arrays (`TEXT[]`) for colours/tags/seasons |
| Images (1.x) | **Local disk** or **Cloudinary** | Cloudinary adds a CDN and resizing |
| Weather | **Open-Meteo** | free, no API key; in 2.x the request starts from the phone |
| Publishing | **GitHub Pages** (static site) and **APK** signed by GitHub Actions | €0/month, all from GitHub Actions workflows |

> For 1.x: the model is configurable with `GEMINI_MODEL` (default `gemini-3.8-flash`). If Gemini blocks a request with its safety filters or the response does not match the schema, the API returns a clear error instead of saving wrong data.

## Folder structure

```
DressIt/
├── .github/workflows/ci.yml     # CI: typecheck + build of api and web on every PR
├── .github/workflows/pages.yml  # checks and publishing of the site (site/) on GitHub Pages
├── .github/workflows/mobile.yml # App Android: analysis, tests, signed APK
├── .github/workflows/agent-tools.yml # checks of the agent tools
├── site/                        # GitHub Pages site: home and privacy policy
├── docker-compose.yml           # Postgres for local development (1.x)
├── docs/                        # agent tools and cards on the competitor apps analysed
├── apps/
│   ├── mobile/                  # Flutter 2.x app, all on the phone
│   │   ├── lib/                 # app.dart, screens/, storage/ (SQLite), stylist/ (rules), widgets/
│   │   ├── test/                # app tests and stylist oracles
│   │   └── tool/                # scripts for APK, signing and oracles
│   ├── api/                     # Fastify backend
│   │   ├── migrations/001_init.sql
│   │   ├── Dockerfile           # alternative to the native Node runtime
│   │   └── src/
│   │       ├── server.ts        # bootstrap + graceful shutdown
│   │       ├── app.ts           # plugins (CORS, rate limit, multipart, JWT, static)
│   │       ├── config.ts        # ENV validation with Zod
│   │       ├── domain.ts        # item schema (shared by AI and API)
│   │       ├── db/              # pg pool + migration runner
│   │       ├── plugins/auth.ts  # JWT + `authenticate` decorator
│   │       ├── repositories/    # SQL queries (users, items)
│   │       ├── routes/          # auth, items, outfits, health
│   │       └── services/
│   │           ├── ai.ts        # ⭐ Gemini integration (tagging + stylist)
│   │           ├── image.ts     # normalisation with sharp
│   │           ├── storage.ts   # Cloudinary | local disk
│   │           └── weather.ts   # Open-Meteo
│   └── web/                     # Next.js PWA frontend
│       ├── public/sw.js         # service worker
│       ├── public/icons/        # PWA icons (generated by scripts/generate-icons.mjs)
│       └── src/
│           ├── app/
│           │   ├── page.tsx           # wardrobe (grid + filters)
│           │   ├── add/page.tsx       # camera/gallery + AI analysis queue
│           │   ├── item/page.tsx      # item detail and editing
│           │   ├── assistant/page.tsx # stylist chat
│           │   ├── login/page.tsx
│           │   └── manifest.ts        # web app manifest
│           ├── components/      # AuthProvider, BottomNav, OutfitCard, ItemCard…
│           └── lib/             # API client, types, image resizing, geolocation
```

## API (1.x)

| Method | Path | Description |
|---|---|---|
| `POST` | `/auth/register` · `/auth/login` | returns `{ token, user }` |
| `POST` | `/auth/guest` | "Continua come ospite": creates a user without email, `{ token, user }` with `isGuest: true` (maximum 5 per hour per address) |
| `POST` | `/auth/upgrade` | the guest creates an account `{ email, password, displayName? }`: same user, same wardrobe |
| `GET` | `/auth/me` | current user; for guests also a renewed `token` |
| `GET` | `/items` · `/items/:id` | wardrobe; `lastWornAt` is the `YYYY-MM-DD` day of the last wear, computed from the history (it used to be an ISO timestamp) |
| `POST` | `/items` | multipart `image` → AI tagging + saving |
| `PATCH` · `DELETE` | `/items/:id` | manual edit / deletion (including the image) |
| `POST` | `/items/wear` | `{ itemIds, timezone?, date? }` → records the items worn today or on a day within the last 30; `{ updated, date, inserted }` |
| `DELETE` | `/items/wear?date&itemIds=a,b` | undoes that day's direct confirmations (without `itemIds`: all) → `{ removed }` |
| `GET` · `POST` | `/outfits` | saved looks · `{ title, itemIds, source?, favourite?, fromEntryId? }` (201, or 200 if the AI card is already saved) |
| `GET` · `PATCH` · `DELETE` | `/outfits/:id` | one look: rename, favourite, items (`itemIds` in the new order) |
| `GET` · `POST` | `/outfits/calendar` | `?from&to&timezone` (maximum 62 days) → `{ entries }` · `{ outfitId, plannedOn, slot?, timezone? }` plans → `{ entry, replaced }` (`replaced`: `{ outfitId, title }` of the open plan replaced on the same day and moment, or `null`) |
| `POST` · `DELETE` | `/outfits/calendar/:id/wear` | confirms a planned look as worn (`{ date?, timezone? }`) · undoes the confirmation |
| `DELETE` | `/outfits/calendar/:id` | removes a calendar entry (and its wears) |
| `POST` | `/outfits/wear` | `{ outfitId }` or `{ itemIds, title? }`, plus `date?`, `slot?` (day, evening, other), `timezone?` → `{ entry, outcome }` |
| `GET` | `/weather?lat&lon` | current weather |
| `POST` | `/outfits/suggest` | `{ message, history, location?, timezone }` → `{ reply, outfits[] (with complete, problems), weather, missingCategories, rulesBlocked }` |
| `GET` | `/mismatch-rules` | "Non abbinare" rules `{ rules, limit }`, with the items' names and photos |
| `POST` | `/mismatch-rules` | `{ kind: "capo", itemIds: [a, b] }` or `{ kind: "categoria", a: { category, subcategory? }, b }` → `{ rule, created }`: 201 new, 200 already present, 404 item not yours, 409 over 100 |
| `DELETE` | `/mismatch-rules/:id` | deletes a rule |
| `POST` | `/mcp` | MCP server (Streamable HTTP, sessionless) with `list_items`, `suggest_outfit`, `log_wear`: see below |
| `GET` | `/health` | health check |
| `GET` | `/admin/stats` · `/admin/users` · `/admin/items` | **admin only**: statistics, users, latest analysed items |
| `DELETE` | `/admin/users/:id` | **admin only**: deletes an account with all its items and images |

### Using the wardrobe from Claude (MCP)

`POST /mcp` is an [MCP](https://modelcontextprotocol.io) server. With it, Claude or another assistant
uses your wardrobe without opening the PWA: "what do I wear tonight?", "log that I wore the blue
jacket today". It is built with the official `@modelcontextprotocol/sdk` (MIT) and has three tools:

| Tool | What it does |
|---|---|
| `list_items` | your items, filterable by `category`, `season`, `formality` and text (`search`), up to `limit` (default 50); `lastWornAt` is a `YYYY-MM-DD` day |
| `suggest_outfit` | the same stylist as the chat: up to 3 outfits for an `occasion`, with the weather if you pass `location` and only with your items; maximum 15 calls per minute per user |
| `log_wear` | records the `item_ids` of a look as worn, today or on a day (`date`) within the last 30; all or nothing, no duplicates |

Access uses the same token as the API, which is valid for 30 days and gives access to your whole
wardrobe: treat it like a password. Each tool sees only the items of the token's user. The limit is
30 requests per minute on `/mcp`. Calls to Gemini count like those of the chat, so no extra cost.

```bash
API=http://localhost:4000                     # the API locally (see Local development)
TOKEN=$(curl -s "$API/auth/login" -H 'content-type: application/json' \
  -d '{"email":"you@example.com","password":"…"}' | node -pe 'JSON.parse(require("fs").readFileSync(0)).token')
claude mcp add --transport http dressit "$API/mcp" --header "Authorization: Bearer $TOKEN"   # Claude Code
```

With Claude Desktop or another client, give the same address `…/mcp` and the header
`Authorization: Bearer <token>`. Custom connectors on claude.ai need OAuth instead,
which is not available here yet.

## Local development (1.x)

Requires Node.js 22+, npm and Docker for the database. Run the commands from the repository root.

```bash
docker compose up -d                          # Postgres on :5432

cd apps/api
cp .env.example .env                          # fill in the required variables of the file
npm ci
npm run build
node --env-file=.env dist/db/migrate.js
npm run dev                                   # http://localhost:4000

cd ../web
cp .env.example .env.local
npm ci
npm run dev                                   # http://localhost:3000
```

To check typecheck and build of both apps, from the root:

```bash
npm ci
npm run check
```

The API tests (`cd apps/api && npm test`) run without a database. The MCP server tests on a real
database start if `TEST_DATABASE_URL` points to a throwaway database with "test" in its name,
because they empty it. With the Postgres from `docker compose`:

```bash
docker compose exec db createdb -U dressit dressit_test
TEST_DATABASE_URL=postgres://dressit:dressit@127.0.0.1:5432/dressit_test npm test
```

To try the camera from a phone locally you need HTTPS (e.g. `npx next dev --experimental-https` or a tunnel such as ngrok).

## Publishing (free: GitHub Pages and APK)

- **Site** → GitHub Pages, <https://lorenzomp7.github.io/DressIt/>: home and [privacy policy](https://lorenzomp7.github.io/DressIt/privacy/), static files from `site/` (workflow `pages.yml`, on every push to `main` that touches `site/`). The old PWA in `apps/web` is no longer published.
- **Android app** → the APK is built and signed by the `mobile.yml` workflow on every push to `main` or `main_claude` that touches `apps/mobile`.

The VM and the Render fallback are gone: `apps/api` and `apps/web` stay in the repo as a reference and run
locally (see *Local development*; the API's environment variables are described in `apps/api/.env.example`).

1. In **Settings → Secrets and variables → Actions** of the repo only the APK signing secrets are needed:

   | Type | Name | Value |
   |---|---|---|
   | Secret | `ANDROID_KEYSTORE_BASE64` | fixed APK key (workflow `mobile.yml`): the `.p12` (PKCS12) file in base64, on one line (Linux: `base64 -w0 key.p12`; Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes('chiave.p12'))`); without it the APK build stops (in pull requests without these secrets it uses the debug key) |
   | Secret | `ANDROID_KEYSTORE_PASSWORD` | password of the `.p12`, the same for file and key |
   | Secret | `ANDROID_KEY_ALIAS` | alias of the key in the `.p12`: `dressit` |

2. **Settings → Pages → Source: GitHub Actions**.
3. The app is installed from the APK: "App Android" workflow → latest successful run → artifact `DressIt-apk` (GitHub access required). The site <https://lorenzomp7.github.io/DressIt/> has the home and the privacy policy.

### Admin access (1.x)

1. Set `ADMIN_EMAILS` in the API's `.env` to your email (several emails separated by commas) and restart the API.
2. In the app **register** (or sign in) with that email: the 🛡️ icon appears at the top right of the wardrobe and opens `/admin`.
3. The panel shows:
   - **Overview:** total users and items and those of the last 7 days, AI calls with error rate and mean/p95 latency (photo analysis and stylist separately), items per category, latest AI errors.
   - **Users:** list with the number of items and AI calls; you can view their items or delete the account.
   - **Items:** the latest uploaded items with photos and AI-generated tags, to judge their quality.

The role is verified on every request by the backend: removing an email from `ADMIN_EMAILS` revokes access at the next restart. No admin password is written in the code.

### API notes

- **Security:** passwords with bcrypt (cost 12), 30-day JWT (guests: 90 days from last use, renewed when the app opens), global rate limit and a stricter one on login and AI, EXIF/GPS metadata removed from photos, IDs returned by the AI verified against the DB, ENV validated at startup.
- **AI costs:** tagging uses `thinkingLevel: LOW` on 1024px images; the stylist uses `thinkingLevel: MEDIUM` and puts instructions + wardrobe (which rarely change) at the start of the prompt, so Gemini's implicit cache reuses them.

## Tools for agent-based development

The repository integrates agent-skills, Playwriter, Vibetest, MCP configuration
for container-use and Gemini CLI. They are development tools, separate from the app's
dependencies. Instructions and prerequisites in
[development-tools.md](docs/agents/development-tools.md), DressIt scenarios in
[qa.md](docs/agents/qa.md).

The tools run on the developer's computer, on an agent host or in the configured
GitHub Actions workflows. Being in the repository does not enable them
automatically in ChatGPT or Claude Code: the client must load the configuration and
the host must have the prerequisites.

From the root, run `npm run check` for the project checks and `npm run agent:test:browser` after building the frontend for the local browser check.

| Tool | Use |
|---|---|
| agent-skills | Procedures for development and review |
| Playwriter | Control and checks of the connected browser |
| Vibetest | Browser exploration and tests with a configured model |
| container-use | Isolated environments on a host with Docker |
| Gemini CLI | Terminal assistant with its own authentication |
| REA (MCP server `rea` in `.mcp.json`, also active in the cloud; skill `rea`) and `scripts/apk/analizza_apk.py` | Analysis of competing wardrobe apps from their APKs: cards in [docs/app-analizzate](docs/app-analizzate/README.md) |

Browser checks in CI use simulated API responses; they do not attest that the
deploy, the Google credentials or the real AI calls work.

## Verification status (1.x)

For 2.x, the "App Android" workflow runs analysis, tests and APK checks on every push to `main` or `main_claude` that touches `apps/mobile`; the checks below concern 1.x only.

Checks completed on **17 November 2026** on the merge commit
[`d733cbf`](https://github.com/lorenzomp7/DressIt/commit/d733cbf24c76013bffa0335c229cfc0350e72c06)
of [PR #3](https://github.com/lorenzomp7/DressIt/pull/3), merged into `main`.

| Check | Result | Run |
|---|---|---|
| API: typecheck and build | Passed | [CI](https://github.com/lorenzomp7/DressIt/actions/runs/44152288645) |
| Web: typecheck and build | Passed | [CI](https://github.com/lorenzomp7/DressIt/actions/runs/44152288645) |
| MCP protocol initialisation | Passed, with no model API calls | [Agent tools](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525) |
| Browser runtime | Passed: frontend with simulated API responses and Vibetest browser start/stop cycle | [Agent tools](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525) |
| container-use runtime | Passed: isolated environment and command run in the container | [Agent tools](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525) |

These results concern the indicated commit. They do not verify real calls to
Gemini, Google authentication, the quality of AI suggestions, migrations on a
production database or the deploy. The earlier failed runs of the tools were
followed by the successful runs reported above.

## CI results — 17 November 2026

Checks of [PR #3](https://github.com/lorenzomp7/DressIt/pull/3), head
`08df07c35827b8078a3c6d08307728086dd1bcb4` and merge
`d733cbf24c76013bffa0335c229cfc0350e72c06`: all finished successfully;
no failures in the runs checked.

| Scope | Actual result |
|---|---|
| Typecheck and build | API and web passed: [PR CI](https://github.com/lorenzomp7/DressIt/actions/runs/44152217746), [merge CI](https://github.com/lorenzomp7/DressIt/actions/runs/44152288645). |
| Browser with fixtures | Runtime · browser job passed with simulated API responses; it does not verify the deploy or real external services. |
| Container runtime | Runtime · container job passed without model credentials. |
| MCP protocol | Initialisation passed without API calls. |
| Real AI | Not tested: no attestation about the Google credentials, the tagging or real Gemini suggestions. |

Agent tools runs: [head push](https://github.com/lorenzomp7/DressIt/actions/runs/44152038770),
[PR](https://github.com/lorenzomp7/DressIt/actions/runs/44152217838),
[merge](https://github.com/lorenzomp7/DressIt/actions/runs/44152288525).
The browser/container preparation steps skipped in the matrix are conditional:
they are not evidence of tests run.
