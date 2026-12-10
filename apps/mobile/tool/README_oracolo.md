# Oracolo dello stylist

Le regole dello stylist (fasce di calore, capospalla obbligatorio o escluso, ripescaggio di scarpe e
capospalla, avvisi per l'utente) sono nate in TypeScript nell'API (`apps/api/src/services/outfitRules.ts`
e `weatherForRules` in `apps/api/src/services/weather.ts`) e sono state portate in Dart in
`lib/stylist/outfit_rules.dart` e `lib/stylist/weather.dart`, perché DressIt diventa un'app tutta sul
telefono, senza server.

L'oracolo è l'elenco di scenari con il risultato che dà l'implementazione TypeScript:
`test/fixtures/stylist_oracle.json`. Il test `test/stylist_rules_test.dart` esegue le regole Dart sugli
stessi ingressi e controlla che il risultato sia identico (capi adatti, avvisi parola per parola, capi
ripescati, regole). Così ci si accorge se la versione Dart si allontana da quella originale.

## Il file committato è la fonte di verità

`test/fixtures/stylist_oracle.json` è nella repo e `flutter test` lo legge da lì (percorso relativo alla
cartella `apps/mobile`, da cui parte `flutter test`): i test dell'app non hanno bisogno né dell'API né di
Node. Quando `apps/api` sarà tolta dalla repo, il file resterà la definizione del comportamento atteso e
non si rigenererà più: le modifiche alle regole si faranno solo in Dart, aggiornando a mano il file e
spiegando il cambiamento nel commit.

## Rigenerare il file (finché `apps/api` esiste)

Serve solo se cambiano le regole TypeScript o gli scenari in `tool/generate_stylist_oracle.ts`. Dalla
radice della repo, con le dipendenze dell'API installate (`npm ci --prefix apps/api`):

```bash
npx --prefix apps/api tsx apps/mobile/tool/generate_stylist_oracle.ts > apps/mobile/test/fixtures/stylist_oracle.json
```

Lo script non usa database, rete, foto né Gemini e scrive un JSON deterministico: se le regole non sono
cambiate, `git diff` sul file resta vuoto. Per controllare i tipi dello script con le opzioni dell'API:

```bash
cd apps/api && npx tsc --noEmit --strict --noUncheckedIndexedAccess --esModuleInterop \
  --module nodenext --moduleResolution nodenext --target es2023 --skipLibCheck \
  ../mobile/tool/generate_stylist_oracle.ts
```

## Formato

```json
{
  "version": 1,
  "cases": [
    {
      "name": "nome_dello_scenario",
      "input": { "weather": null, "wardrobe": [{ "id": "…", "name": "…", "category": "top", "warmth": 3 }] },
      "expected": {
        "eligible": [{ "id": "…", "name": "…", "category": "top", "warmth": 3 }],
        "warnings": ["…"],
        "rescuedIds": ["…"],
        "rules": { "band": null, "temperatureC": null, "…": "come LayeringRules.toJson()" }
      }
    }
  ]
}
```

`input.weather` ha la forma di `WeatherSummary` dell'API (con `event` e `swing` facoltativi) e si legge
con `WeatherSummary.fromJson`; `expected` ha la forma di `Eligibility.toJson()` in Dart. Le temperature
sono numeri interi: `jsonDecode` li restituisce come `int`, come i campi di `LayeringRules`.
