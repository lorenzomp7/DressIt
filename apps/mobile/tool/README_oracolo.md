# Oracoli dello stylist

Le regole dello stylist (fasce di calore, capospalla obbligatorio o escluso, ripescaggio di scarpe e
capospalla, avvisi per l'utente, composizione del look, riassunto delle previsioni) sono nate in TypeScript
nell'API (`apps/api/src/services/outfitRules.ts`, `weather.ts`) e sono state portate in Dart in
`lib/stylist/` e `lib/weather/`, perché DressIt diventa un'app tutta sul telefono, senza server.

Gli oracoli sono elenchi di scenari con il risultato che dà l'implementazione TypeScript. I test Dart
eseguono il codice Dart sugli stessi ingressi e controllano che il risultato sia identico.

| File in `test/fixtures/` | Test | Generatore | Cosa copre |
| --- | --- | --- | --- |
| `stylist_oracle.json` | `stylist_rules_test.dart` | `generate_stylist_oracle.ts` | capi adatti, avvisi, ripescaggi, regole |
| `stylist_compose_oracle.json` | `stylist_compose_test.dart` | `generate_compose_oracle.ts` | copertura e composizione del look |
| `weather_oracle.json` | `weather_summary_test.dart` | `generate_weather_oracle.ts` | riassunto della risposta di Open-Meteo |

## I file committati sono la fonte di verità

I JSON sono nella repo e `flutter test` li legge da lì (percorso relativo a `apps/mobile`): i test non
hanno bisogno né dell'API né di Node. Quando `apps/api` sarà tolta, i file resteranno la definizione del
comportamento atteso e non si rigenereranno più: le modifiche alle regole si faranno solo in Dart,
aggiornando a mano i file e spiegando il cambiamento nel commit.

### Attenzione: due oracoli derivati a mano

`stylist_compose_oracle.json` e `weather_oracle.json` NON sono stati generati eseguendo TypeScript: nella
sessione in cui sono nati non era possibile installare le dipendenze dell'API. Sono stati ricavati a mano
leggendo il codice TypeScript, nello stesso formato e con lo stesso ordine delle chiavi che i generatori
produrrebbero. I due generatori (`generate_compose_oracle.ts`, `generate_weather_oracle.ts`) non sono mai
stati eseguiti né controllati con `tsc`. Alla prima occasione, finché `apps/api` esiste, rigenerare i file:
se il `git diff` non è vuoto, una delle due parti (derivazione a mano o port Dart) va corretta.

## Rigenerare i file (finché `apps/api` esiste)

Per i due oracoli derivati a mano basta `bash apps/mobile/tool/rigenera_oracoli.sh` (da qualunque cartella):
installa le dipendenze dell'API, rigenera `stylist_compose_oracle.json` e `weather_oracle.json`, non tocca
`stylist_oracle.json`, stampa il `git diff --stat` dei due file e ricorda di lanciare `flutter test`.
Lo stesso a mano:

Dalla radice della repo, con `npm ci --prefix apps/api`:

```bash
npx --prefix apps/api tsx apps/mobile/tool/generate_stylist_oracle.ts > apps/mobile/test/fixtures/stylist_oracle.json
npx --prefix apps/api tsx apps/mobile/tool/generate_compose_oracle.ts > apps/mobile/test/fixtures/stylist_compose_oracle.json
npx --prefix apps/api tsx apps/mobile/tool/generate_weather_oracle.ts > apps/mobile/test/fixtures/weather_oracle.json
```

Gli script non usano database, rete, foto né Gemini e scrivono JSON deterministici. Per controllare i tipi
di uno script con le opzioni dell'API:

```bash
cd apps/api && npx tsc --noEmit --strict --noUncheckedIndexedAccess --esModuleInterop \
  --module nodenext --moduleResolution nodenext --target es2023 --skipLibCheck \
  ../mobile/tool/generate_stylist_oracle.ts
```

## Limite noto del riassunto meteo

`summarizeForecast` (Dart, `lib/weather/open_meteo.dart`) usa il `utc_offset_seconds` fisso della risposta
di Open-Meteo, non la zona IANA come fa il codice TypeScript. Nei giorni di passaggio all'ora legale le
fasce orarie possono quindi differire di un'ora; l'oracolo non copre questo caso.

## Formato di `stylist_oracle.json`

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
sono numeri interi. Gli altri due file hanno la stessa struttura `version` + `cases` con `name`, `input`
ed `expected`; i campi esatti si vedono nei generatori.
