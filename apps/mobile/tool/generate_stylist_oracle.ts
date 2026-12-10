// Genera l'oracolo differenziale usando le implementazioni TypeScript dell'API.
// Output JSON deterministico su stdout; non usa database, rete, foto o Gemini.
import type { Category, Item } from "../../api/src/domain.js";
import { layeringRules, selectEligible } from "../../api/src/services/outfitRules.js";
import type { WeatherSummary } from "../../api/src/services/weather.js";

const item = (id: string, category: Category, warmth = 3, name = id): Item => ({
  id,
  userId: "fixture-user",
  imageUrl: "",
  imageKey: "fixture",
  lastWornAt: null,
  createdAt: "2026-01-01T00:00:00Z",
  updatedAt: "2026-01-01T00:00:00Z",
  name,
  category,
  subcategory: "",
  colors: [],
  pattern: "",
  material: "",
  seasons: [],
  formality: "casual",
  warmth,
  tags: [],
  description: "",
});

const current = (feelsLikeC: number, extra: Partial<WeatherSummary> = {}): WeatherSummary => ({
  description: "test",
  temperatureC: feelsLikeC,
  feelsLikeC,
  minC: feelsLikeC,
  maxC: feelsLikeC,
  precipitationProbability: 0,
  windKmh: 0,
  ...extra,
});

const cases = [
  { name: "no_weather", weather: null, wardrobe: [{ id: "top-1", name: "Top 1", category: "top", warmth: 3 }, { id: "bottom-1", name: "Bottom 1", category: "bottom", warmth: 3 }] },
  { name: "hot_weather", weather: current(30), wardrobe: [{ id: "top-light", name: "Top light", category: "top", warmth: 1 }, { id: "bottom-light", name: "Bottom light", category: "bottom", warmth: 2 }, { id: "coat", name: "Cappotto", category: "outerwear", warmth: 5 }] },
  { name: "cold_requires_coat", weather: current(6), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 2 }, { id: "bottom", name: "Bottom", category: "bottom", warmth: 3 }, { id: "shoes", name: "Shoes", category: "shoes", warmth: 3 }, { id: "coat", name: "Coat", category: "outerwear", warmth: 4 }] },
  { name: "rain_requires_light_outerwear", weather: current(28, { weatherCode: 63 }), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 2 }, { id: "bottom", name: "Bottom", category: "bottom", warmth: 2 }, { id: "trench", name: "Trench", category: "outerwear", warmth: 4 }, { id: "coat", name: "Cappotto", category: "outerwear", warmth: 5 }] },
  { name: "event_uses_coldest_outing_temperature", weather: current(20, {
      event: { start: "2026-12-10T08:00", end: "2026-12-10T11:00", label: "domani 08:00–11:00", source: "selettore", description: "variabile", weatherCode: 1, minC: 5, maxC: 8, minApparentC: 5, maxApparentC: 5, precipitationProbability: 10, windKmh: 5 },
      swing: { from: "2026-12-10T08:00", to: "2026-12-10T20:00", minApparentC: 5, maxApparentC: 20, rangeC: 15, precipitationProbability: 10, weatherCode: 1 },
    }), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 2 }, { id: "bottom", name: "Bottom", category: "bottom", warmth: 3 }, { id: "coat", name: "Giacca", category: "outerwear", warmth: 4 }] },
  { name: "shoes_rescue", weather: current(30), wardrobe: [{ id: "boot-5", name: "Stivali", category: "shoes", warmth: 5 }, { id: "shoe-4", name: "Polacchini", category: "shoes", warmth: 4 }] },
  { name: "outerwear_rescue", weather: current(5), wardrobe: [{ id: "jacket", name: "Giacca", category: "outerwear", warmth: 1 }] },
  { name: "cold_without_outerwear", weather: current(6), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 2 }, { id: "bottom", name: "Bottom", category: "bottom", warmth: 3 }] },
  // Pioggia col caldo e solo un piumino: troppo lontano per il ripescaggio, il capospalla diventa facoltativo.
  { name: "rain_outerwear_too_warm", weather: current(35, { weatherCode: 63 }), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 1 }, { id: "bottom", name: "Bottom", category: "bottom", warmth: 1 }, { id: "piumino", name: "Piumino", category: "outerwear", warmth: 5 }] },
  // Neve (codice 73) con percepita alta: il messaggio dice «nevica».
  { name: "snow_outerwear_too_warm", weather: current(26, { weatherCode: 73 }), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 1 }, { id: "piumino", name: "Piumino", category: "outerwear", warmth: 5 }] },
  // Occasione calda ma rientro freddo: capospalla per il freddo, nessuno ripescabile, testo «Per domani …».
  { name: "event_cold_return_no_rescue", weather: current(20, {
      event: { start: "2026-12-10T12:00", end: "2026-12-10T15:00", label: "domani 12:00–15:00", source: "selettore", description: "sereno", weatherCode: 0, minC: 26, maxC: 26, minApparentC: 26, maxApparentC: 26, precipitationProbability: 0, windKmh: 5 },
      swing: { from: "2026-12-10T12:00", to: "2026-12-10T23:00", minApparentC: 8, maxApparentC: 26, rangeC: 18, precipitationProbability: 0, weatherCode: 0 },
    }), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 1 }, { id: "piumino", name: "Piumino", category: "outerwear", warmth: 5 }] },
  // Media negativa a metà (-1,5): Math.round dà -1. Etichetta «oggi …»: niente occasione nei testi.
  { name: "event_negative_half_rounding", weather: current(0, {
      event: { start: "2026-12-09T18:00", end: "2026-12-09T21:00", label: "oggi 18:00–21:00", source: "testo", description: "nuvoloso", weatherCode: 3, minC: -1, maxC: 2, minApparentC: -3, maxApparentC: 0, precipitationProbability: 10, windKmh: 10 },
    }), wardrobe: [{ id: "top", name: "Top", category: "top", warmth: 3 }, { id: "bottom", name: "Bottom", category: "bottom", warmth: 4 }, { id: "coat", name: "Cappotto", category: "outerwear", warmth: 5 }] },
  // Due scarpe ugualmente lontane: si ripesca la prima nell'ordine dell'armadio (ordinamento stabile).
  { name: "shoes_tie_keeps_first", weather: current(30), wardrobe: [{ id: "boot-a", name: "Stivali A", category: "shoes", warmth: 5 }, { id: "boot-b", name: "Stivali B", category: "shoes", warmth: 5 }] },
];

const result = cases.map((entry) => {
  const wardrobe = entry.wardrobe.map((i) => item(i.id, i.category as Category, i.warmth, i.name));
  const rules = layeringRules(entry.weather);
  const selected = selectEligible(wardrobe, rules);
  return {
    name: entry.name,
    input: { weather: entry.weather, wardrobe: entry.wardrobe },
    expected: {
      eligible: selected.eligible.map((i) => ({ id: i.id, name: i.name, category: i.category, warmth: i.warmth })),
      warnings: selected.warnings,
      rescuedIds: selected.rescuedIds,
      rules: selected.rules,
    },
  };
});

process.stdout.write(`${JSON.stringify({ version: 1, cases: result }, null, 2)}\n`);
