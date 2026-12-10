// Genera l'oracolo di composizione dell'outfit usando le implementazioni TypeScript dell'API
// (coverage, composeOutfit, findCombination di apps/api/src/services/outfitRules.ts, importate in sola lettura).
// Output JSON deterministico su stdout; non usa database, rete, foto o Gemini. Gli scenari sono sintetici.
import type { Category, Item } from "../../api/src/domain.js";
import { composeOutfit, coverage, findCombination, layeringRules } from "../../api/src/services/outfitRules.js";
import type { WeatherSummary } from "../../api/src/services/weather.js";

interface Entry {
  id: string;
  name: string;
  category: Category;
  warmth: number;
  lastWornAt: string | null;
}

/** Un capo dello scenario; il nome è l'id se non se ne dà uno (compare nei messaggi di ripescaggio). */
const e = (id: string, category: Category, warmth = 3, lastWornAt: string | null = null, name = id): Entry => ({
  id,
  name,
  category,
  warmth,
  lastWornAt,
});

const toItem = (entry: Entry): Item => ({
  id: entry.id,
  userId: "fixture-user",
  imageUrl: "",
  imageKey: "fixture",
  lastWornAt: entry.lastWornAt,
  createdAt: "2026-01-01T00:00:00Z",
  updatedAt: "2026-01-01T00:00:00Z",
  name: entry.name,
  category: entry.category,
  subcategory: "",
  colors: [],
  pattern: "",
  material: "",
  seasons: [],
  formality: "casual",
  warmth: entry.warmth,
  tags: [],
  description: "",
});

interface Spec {
  name: string;
  weather: WeatherSummary | null;
  wardrobe: Entry[];
  forbidden?: [string, string][];
  /** Tetto ai nodi della sola findCombination (coverage e composeOutfit usano quello di default). */
  maxNodes?: number;
}

/** 6 °C percepiti, minima 3: capospalla obbligatorio, calore da 2 a 5. */
const cold: WeatherSummary = {
  description: "sereno",
  temperatureC: 7,
  feelsLikeC: 6,
  minC: 3,
  maxC: 9,
  precipitationProbability: 10,
  windKmh: 5,
};
/** 30 °C percepiti: calore da 1 a 3, capospalla escluso. */
const hot: WeatherSummary = {
  description: "sereno",
  temperatureC: 29,
  feelsLikeC: 30,
  minC: 25,
  maxC: 31,
  precipitationProbability: 0,
  windKmh: 3,
};
/** Pioggia con 35 °C: capospalla obbligatorio ma il piumino è troppo caldo. */
const hotRain: WeatherSummary = {
  description: "pioggia",
  temperatureC: 35,
  feelsLikeC: 35,
  minC: 35,
  maxC: 35,
  precipitationProbability: 0,
  windKmh: 0,
  weatherCode: 63,
};
/** Un'occasione di domani sera con 15 °C: i messaggi dicono «Per domani 20:00–23:00». */
const tomorrowEvening: WeatherSummary = {
  description: "sereno",
  temperatureC: 20,
  feelsLikeC: 20,
  minC: 15,
  maxC: 22,
  precipitationProbability: 0,
  windKmh: 0,
  event: {
    start: "2026-12-11T20:00",
    end: "2026-12-11T23:00",
    label: "domani 20:00–23:00",
    source: "selettore",
    description: "sereno",
    weatherCode: 0,
    minC: 15,
    maxC: 15,
    minApparentC: 15,
    maxApparentC: 15,
    precipitationProbability: 0,
    windKmh: 0,
  },
  swing: {
    from: "2026-12-11T20:00",
    to: "2026-12-11T23:00",
    minApparentC: 15,
    maxApparentC: 15,
    rangeC: 0,
    precipitationProbability: 0,
    weatherCode: 0,
  },
};

/** Tre ruoli con coppie vietate che costringono la ricerca a tornare indietro (vedi il commento in basso). */
const backtrackWardrobe = [
  e("t1", "top", 3, "2026-01-01"),
  e("t2", "top", 3, "2026-02-01"),
  e("b1", "bottom", 3, "2026-01-01"),
  e("b2", "bottom", 3, "2026-02-01"),
  e("s1", "shoes", 3, "2026-01-01"),
  e("s2", "shoes", 3, "2026-02-01"),
];
// t1 vale solo con b1 e s1, ma b1 e s1 sono vietati tra loro: l'arc consistency non lo vede, la ricerca sì.
const backtrackForbidden: [string, string][] = [
  ["t1", "b2"],
  ["t1", "s2"],
  ["b1", "s1"],
];

const specs: Spec[] = [
  {
    name: "least_recent_wins",
    weather: null,
    wardrobe: [
      e("t1", "top", 3, "2026-12-05"),
      e("t2", "top", 3, "2026-11-01"),
      e("t3", "top"),
      e("b1", "bottom", 3, "2026-12-01"),
      e("b2", "bottom", 3, "2026-10-01"),
    ],
  },
  // Stessa data: a parità resta l'ordine dell'armadio (ordinamento stabile).
  {
    name: "same_date_keeps_wardrobe_order",
    weather: null,
    wardrobe: [e("tB", "top", 3, "2026-12-01"), e("tA", "top", 3, "2026-12-01"), e("tC", "top", 3, "2026-12-01"), e("bX", "bottom")],
  },
  {
    name: "forbidden_pair_skips_oldest",
    weather: null,
    wardrobe: [
      e("t1", "top", 3, "2026-10-01"),
      e("t2", "top", 3, "2026-11-01"),
      e("b1", "bottom", 3, "2026-10-05"),
      e("b2", "bottom", 3, "2026-11-05"),
    ],
    forbidden: [["t1", "b1"]],
  },
  {
    name: "forbidden_prunes_top",
    weather: null,
    wardrobe: [e("t1", "top", 3, "2026-10-01"), e("t2", "top", 3, "2026-11-01"), e("b1", "bottom", 3, "2026-10-01")],
    forbidden: [["t1", "b1"]],
  },
  {
    name: "rules_block_the_only_outfit",
    weather: null,
    wardrobe: [e("t1", "top"), e("b1", "bottom")],
    forbidden: [["t1", "b1"]],
  },
  {
    name: "node_cap_1_truncated",
    weather: null,
    wardrobe: [
      e("t1", "top", 3, "2026-10-01"),
      e("t2", "top", 3, "2026-11-01"),
      e("b1", "bottom", 3, "2026-10-01"),
      e("b2", "bottom", 3, "2026-11-01"),
    ],
    maxNodes: 1,
  },
  {
    name: "node_cap_2_is_enough",
    weather: null,
    wardrobe: [
      e("t1", "top", 3, "2026-10-01"),
      e("t2", "top", 3, "2026-11-01"),
      e("b1", "bottom", 3, "2026-10-01"),
      e("b2", "bottom", 3, "2026-11-01"),
    ],
    maxNodes: 2,
  },
  { name: "empty_wardrobe", weather: null, wardrobe: [] },
  { name: "only_a_dress", weather: null, wardrobe: [e("d1", "dress")] },
  { name: "dress_with_shoes", weather: null, wardrobe: [e("d1", "dress"), e("sh1", "shoes")] },
  { name: "only_tops", weather: null, wardrobe: [e("t1", "top"), e("t2", "top")] },
  {
    name: "cold_weather_full_outfit",
    weather: cold,
    wardrobe: [
      e("t1", "top", 3),
      e("t2", "top", 4, "2026-11-01"),
      e("b1", "bottom", 3),
      e("b2", "bottom", 1),
      e("sh1", "shoes", 3),
      e("c1", "outerwear", 4),
      e("c2", "outerwear", 5, "2026-10-01"),
    ],
  },
  {
    name: "hot_weather_no_bottoms",
    weather: hot,
    wardrobe: [e("t1", "top", 1), e("b1", "bottom", 5), e("c1", "outerwear", 3)],
  },
  { name: "hot_weather_dress_too_heavy", weather: hot, wardrobe: [e("t1", "top", 1), e("d1", "dress", 5)] },
  {
    name: "shoes_rescued",
    weather: hot,
    wardrobe: [e("t1", "top", 1), e("b1", "bottom", 2), e("sh1", "shoes", 5, null, "Stivali")],
  },
  {
    name: "rescued_shoes_dropped_when_forbidden",
    weather: hot,
    wardrobe: [e("t1", "top", 1), e("b1", "bottom", 2), e("sh1", "shoes", 5, null, "Stivali")],
    forbidden: [["b1", "sh1"]],
  },
  {
    name: "coat_rescued_in_cold",
    weather: cold,
    wardrobe: [e("t1", "top", 3), e("b1", "bottom", 3), e("c1", "outerwear", 1, null, "Giacca leggera")],
  },
  { name: "cold_no_coat_in_wardrobe", weather: cold, wardrobe: [e("t1", "top", 2), e("b1", "bottom", 3)] },
  {
    name: "rain_makes_coat_optional",
    weather: hotRain,
    wardrobe: [e("top", "top", 1), e("bottom", "bottom", 1), e("piumino", "outerwear", 5, null, "Piumino")],
  },
  { name: "backtracking", weather: null, wardrobe: backtrackWardrobe, forbidden: backtrackForbidden },
  { name: "backtracking_cap_4_truncated", weather: null, wardrobe: backtrackWardrobe, forbidden: backtrackForbidden, maxNodes: 4 },
  { name: "backtracking_cap_5_enough", weather: null, wardrobe: backtrackWardrobe, forbidden: backtrackForbidden, maxNodes: 5 },
  { name: "top_bottom_before_dress", weather: null, wardrobe: [e("t1", "top"), e("b1", "bottom"), e("d1", "dress")] },
  {
    name: "dress_when_pair_forbidden",
    weather: null,
    wardrobe: [e("t1", "top"), e("b1", "bottom"), e("d1", "dress")],
    forbidden: [["t1", "b1"]],
  },
  {
    name: "occasion_rules_blocked",
    weather: tomorrowEvening,
    wardrobe: [e("t1", "top"), e("b1", "bottom")],
    forbidden: [["t1", "b1"]],
  },
];

const result = specs.map((spec) => {
  const wardrobe = spec.wardrobe.map(toItem);
  const forbidden = spec.forbidden ?? [];
  const cov = coverage(wardrobe, spec.weather, layeringRules(spec.weather), forbidden);
  const composed = composeOutfit(cov.eligible, cov.rules, forbidden, cov.rescuedIds);
  const found = findCombination(cov.eligible, cov.rules, forbidden, cov.rescuedIds, spec.maxNodes);
  return {
    name: spec.name,
    input: {
      weather: spec.weather,
      wardrobe: spec.wardrobe,
      forbidden,
      ...(spec.maxNodes === undefined ? {} : { maxNodes: spec.maxNodes }),
    },
    expected: {
      coverage: {
        ok: cov.ok,
        possible: cov.possible,
        missing: cov.missing,
        message: cov.message,
        warnings: cov.warnings,
        rescuedIds: cov.rescuedIds,
        rulesBlocked: cov.rulesBlocked,
        counts: cov.counts,
        eligibleIds: cov.eligible.map((i) => i.id),
      },
      compose: composed.map((i) => i.id),
      find: { ids: found.items ? found.items.map((i) => i.id) : null, truncated: found.truncated },
    },
  };
});

process.stdout.write(`${JSON.stringify({ version: 1, cases: result }, null, 2)}\n`);
