# DressIt

Work on `main_claude` for the integration work requested by the owner; `main` and `main_claude` are kept aligned.
Do only what the owner asked: do not push to `main` or `main_claude` (a push can start workflows such as «App Android»), run workflows or change secrets without his explicit OK.

## DressIt 2.x: goal and current state

**Goal (decided by the owner, 6 Dec 2026):** `apps/mobile`, a Flutter app for Android where everything stays on the phone.
- No account and no server.
- Wardrobe in a local SQLite database.
- AI on the phone (ML Kit, Gemini Nano where available), never the owner's Gemini key. Not the pub package `google_mlkit_*` (it would bring Firebase IID and extra permissions): the local plugin only.
- Backup as described in `site/privacy/`, optional: once the user sets a backup password, a copy every night, encrypted on the phone, kept in the app's own storage; also uploaded to the user's Google Drive if they connect their account (only the `drive.appdata` scope for files, plus `openid email profile` for Google Sign-In; profile data stays on the phone). Optional recovery key.

**Current state: migration in progress (phase 2).** Check the code before assuming anything is done.
- The app no longer uses `Api()`, `LoginScreen` or `lib/api.dart` (removed): there is no login and no account. `lib/main.dart` starts `DressItApp(wardrobe: …, services: AppServices.onThisPhone(wardrobe))` (with `wardrobe = LocalWardrobeRepository(LocalDatabase())`) and `lib/app.dart` opens directly on the wardrobe. The screens get the wardrobe as the `WardrobeRepository` interface (`lib/storage/wardrobe_repository.dart`) through `WardrobeScope`; `LocalWardrobeRepository` is its SQLite implementation.
- The screens read and write through `lib/storage/` (local SQLite, plus photos saved in the app's own storage after being stripped of EXIF/GPS). At startup the app also cleans leftovers: the photo picker cache, interrupted photo writes and the old 1.x preferences file.
- Already in the app: wardrobe, Looks (saved outfits), a rule-based stylist (`lib/stylist/`, no AI) with weather from Open-Meteo (approximate location on tap, a city from the built-in list, or none; only the choice is stored in settings), the last 20 stylist proposals («Ultime proposte» in the Looks tab, with the weather numbers used, never the place; from there «L'ho indossata oggi» and «Salva come look»), the wish list («Lista dei desideri» on the home screen: only the category the stylist said was missing, how many times and the first and last day; «Comprato» removes it and opens «Aggiungi»), and the About screen (`lib/screens/about.dart`).
- «Oggi ho indossato» on the home screen can log today or a past day chosen with «Ieri» or «Altro giorno…» (never the future, up to 1 year back; changing day drops unsaved ticks and restarts from what is saved for that day); the weather is saved only if the Stylist read it that same day (no network, never the place).
- The item screen shows how many days the item was worn and the last one («Indossato N volte · ultima volta oggi/ieri/gg/mm/aaaa»), computed from `wear_history` when reading (no schema change).
- The wardrobe grid also shows a usage line on each card («Mai indossato», «Non indossato da 60 giorni»); the filter panel has «Colore», «Stile» and «Non indossati da» (30/60/90 days) and the sort «Non indossati da più tempo»; the item screen lists the wear dates in a closed «Date in cui l'hai indossato» list (all computed from `wear_history`, no schema change).
- Also in the app (schema version 15): item status (disponibile, lavanderia, prestato, archiviato) and «Non propormelo per ora» (`stylist_paused`); wardrobe filters and search, sorting by most recent, cost per wear and versatility, «Capi orfani»; price, currency and purchase date with cost per wear; «Statistiche»; Undo snackbars instead of «Sei sicuro?» confirmations; style votes on proposals and looks, with reasons; the week plan (`look_plans`, today plus 6 days; on the day, «Confermo» on the Wardrobe tab logs it as worn); «Pronti per oggi» (saved looks that fit today's weather); personal temperature limits per item (`min_temp_c`, `max_temp_c`); the weather of each wear day (`wear_weather`: whole degrees and rain only, no place); the wardrobe review of forgotten items («Tienilo», «In magazzino» until a date via `stored_until`, «Dona o vendi»); «Aggiungi» in steps (photo, review, done); basic accessibility (TalkBack descriptions from item data, reduced motion) and micro-confirmations («Animazioni e vibrazione» in settings, no permission); capsules and «Valigia» trips (city from the built-in list, 1–14 days, one look per day, packing checklist; no network if «Senza meteo» is chosen); the table `mismatch_rules` (pairs of items or of item types not to match, version 14) with its repository methods (save, list, delete; kept by Undo after deleting an item), storage only.
- Colours and matching (all on the phone, no AI, no network, no schema change): «Colore principale» (20 families, `lib/stylist/colour_harmony.dart`) in «Aggiungi» (step «Controlla») and on the item screen, written as the first value of `colors` (the family is computed from that text, else from the photo placeholder colour); the colour harmony score is used only by «Mescola» (button under every stylist proposal, on the plan-day page and on «Abbinalo ora», `lib/stylist/shuffle.dart`; it never repeats a combination already seen until none are left) and by the «Colori poco armonici» note (shown only when at least one of the two items has a colour written by the user, never for two photo-only colours, because the family from the photo can be wrong). «Abbinalo ora» is a button on each saved item in the «Fatto» step of «Aggiungi»: the stylist page with that item in every proposal (`lib/stylist/required_item.dart`); its first proposal does not use the score. The first stylist proposal everywhere is still the least recently worn items.
- AI on the phone (schema 15; `lib/ai/`, local plugin `apps/mobile/packages/dressit_ai`): in «Aggiungi», ML Kit image labeling (model inside the APK) proposes category and type from the photo (`lib/ai/garment_labeler.dart`: only the clothing labels listed in `clothingLabels`, confidence at least 0.5, mapped to the app's own categories); the colour stays the one computed from the pixels and is not written into `colors`; the user checks and corrects, and a line says «Categoria e tipo proposti dalla foto: controllali». On «Salva» the repository writes the original proposal once, at creation, in `items.ai_attributes` (JSON: category, type, colour family, at most 5 clothing labels, never the photo) and recomputes `items.edited_fields` (the proposed fields the user changed; `lib/ai/edited_fields.dart`); «Statistiche» shows read-only «Proposte dalla foto» (e.g. «Categoria: corretta 1 volta su 4 (25%)»), hidden if no item has a proposal. The stylist always picks items with the rules; `StylistWriter` (`lib/ai/stylist_writer.dart`) only writes the introduction sentence: `RuleStylist` is the fixed text, `GeminiNanoStylist` uses Gemini Nano only when its status is AVAILABLE (3), with fallback to the fixed text on any other status, error, timeout (6 s), empty, longer than 240 characters, or text with a URL or a line break; the app never calls the model download and has no button for it; the prompt carries items and weather numbers, never the place; the caption «Scritto da Gemini Nano sul telefono» shows only for Nano text. New optional item fields: brand, size, notes, care (item screen, section «Dettagli»). `ai_attributes` is filtered to clothing only (at most 5 labels, with `colour_source: "pixels"` because the colour comes from the photo pixels, not from ML Kit), for privacy: never the raw ML Kit output. The Dart side is `lib/ai/ai_channel.dart` (MethodChannel `it.lorenzomp7.dressit/ai`); the Kotlin plugin has only two Gradle dependencies (`com.google.mlkit:image-labeling:17.0.9`, `com.google.mlkit:genai-prompt:1.0.0`), no Firebase, WorkManager or encryption. The Kotlin cannot be compiled in the cloud (no Android SDK): it has only been checked by reading and has to be built and tried on a real phone.
- Not in the app yet: the backup, past days from «L'ho indossata oggi» on a recent proposal and «Confermo» on today's planned look (both log today only; the wear dates are only listed, read-only, on the item screen) and the «Non abbinare» rules on screen and in the stylist (the storage exists since schema 14, but there is no screen to create them and the stylist does not use them yet). The privacy page marks backup as coming; update that marker when it ships.
- `apps/api` (Fastify/Postgres/Gemini) and `apps/web` (Next.js PWA) are the 1.x version. The server is off and they are not developed any more: change them only if the owner asks. `apps/api` is also used to regenerate the stylist oracle (`apps/mobile/tool/README_oracolo.md`) until it is removed.

**Rules that must not break:**
- App name and icon are always «DressIt» (`tool/prepara_android.sh`, `assets/icon.png`); package `it.lorenzomp7.dressit`.
- Release APKs are signed with the fixed DressIt key (secrets `ANDROID_KEYSTORE_*`, `ANDROID_KEY_ALIAS`); only pull requests without those secrets get a debug-signed APK. Never change the signing or the secrets.
- Android automatic backup stays off: `allowBackup` and `fullBackupContent` false, `dataExtractionRules` present (written by `tool/prepara_android.sh`, checked by the «App Android» workflow).
- Permissions only as listed in `site/privacy/`: camera, the Android photo picker, optional approximate location (weather from Open-Meteo), Internet, network state (ML Kit diagnostics) and the AICore binding `com.google.android.apps.aicore.service.BIND_SERVICE` (Gemini Nano); `tool/controlla_apk.py` blocks every other permission and the `firebase-iid` / `firebase-installations` files. Any new permission, service or data flow needs the owner's OK and an update of the privacy page.
- The «App Android» workflow starts by itself on every push to `main` or `main_claude` that touches `apps/mobile`, and builds the APK as an artifact.

## Development workflow

The upstream engineering workflows are pinned in `tools/agent-skills`.
Initialize them with `git submodule update --init --recursive`.
Read only the relevant `skills/<name>/SKILL.md` and its references as needed:
- frontend-ui-engineering for UI work;
- security-and-hardening for local data, backup, encryption and Android permissions;
- debugging-and-error-recovery for failures;
- code-review-and-quality before delivering a change;
- api-and-interface-design only for the legacy API.
The user's scope and authorization take precedence. Do not preload the whole pack.

## Verification

From `apps/mobile` (the same checks as the «App Android» workflow):

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

- Add a test in `apps/mobile/test/` for every behavior change.
- The stylist rules in `lib/stylist/` must keep passing `test/stylist_rules_test.dart` against the oracle
  `test/fixtures/stylist_oracle.json`. While `apps/api` exists, regenerate the oracle as in `tool/README_oracolo.md`;
  afterwards update it by hand and explain why in the commit.
- Every change to the SQLite schema is a new numbered migration at the end of `lib/storage/migrations.dart` (previous version + 1, and raise `LocalDatabase.version`) plus a test that opens a file of the previous version filled with synthetic data and checks that the data are all still there after the upgrade. Never change only `onCreate` or the version-1 schema, never edit a migration that has already shipped, no DROP or data-losing ALTER, no UPSERT or RETURNING (Android 8 has SQLite 3.18). Before migrating, the app copies the database file to `dressit_prima_della_migrazione.db` in the app's folder (only the last copy is kept); a database newer than the app is refused without touching it, with a message asking to reinstall the newest DressIt.
- Camera, photo picker, APK installation and on-device AI cannot be proven in the cloud: say what still has to be tried on a real phone.
- Only if you touch the legacy code: `npm run verify` (API/web typechecks and builds, then the API tests).

Report actual results. Never use real photos or personal data in tests or reports; use synthetic fixtures.
Never include keys, keystores, passwords, photos or personal data in commits.

## Legacy Gemini API

Only for changes to `apps/api/src/services/ai.ts`: read `.claude/skills/gemini-api-dev/SKILL.md`
(official Google skill, origin in its `SOURCE.md`) and the hosted doc page it points to.
The app 2.x does not call the Gemini API with the owner's key.

## Isolated work

When container-use is available, create one environment per concurrent task using its MCP tools.
Inside it install Flutter stable (`.claude/hooks/installa_flutter.sh`) and run the app's verification there.
Do not start workflows (GitHub Pages, «App Android») or change secrets as part of setup.
Review the resulting branch/diff before integrating it into the user's branch.
