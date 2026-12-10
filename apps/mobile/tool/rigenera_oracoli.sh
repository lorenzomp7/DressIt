#!/usr/bin/env bash
# Rigenera gli oracoli di composizione e del meteo con le implementazioni TypeScript di apps/api.
# Non tocca stylist_oracle.json. Si può lanciare da qualunque cartella. Serve Node con npm/npx.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$root"

fixtures=apps/mobile/test/fixtures
compose="$fixtures/stylist_compose_oracle.json"
weather="$fixtures/weather_oracle.json"

npm ci --prefix apps/api

# I generatori scrivono il JSON su stdout: prima in un file temporaneo, così un errore non svuota l'oracolo.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

npx --prefix apps/api tsx apps/mobile/tool/generate_compose_oracle.ts > "$tmp/compose.json"
npx --prefix apps/api tsx apps/mobile/tool/generate_weather_oracle.ts > "$tmp/weather.json"
cp "$tmp/compose.json" "$compose"
cp "$tmp/weather.json" "$weather"

echo
git diff --stat -- "$compose" "$weather"
echo
echo "Fatto. Se il diff non è vuoto, una delle due parti (file derivato a mano o port Dart) va corretta."
echo "Ora lancia, da apps/mobile: flutter test"
