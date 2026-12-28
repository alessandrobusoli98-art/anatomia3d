import fs from "node:fs";
import path from "node:path";

/** Voce dell'indice: tutto ciò che serve per cercare e listare. */
export type IndexEntry = {
  fma: string;
  it: string | null;
  en: string;
  la: string | null;
  sys: number;
  reg: number;
  c: number;
  ce?: number;
};

export type EnglishCard = {
  name: string;
  la: string | null;
  system: string;
  region: string;
  side: string;
  description: string | null;
  function: string | null;
  origin: string | null;
  insertion: string | null;
  innervation: string | null;
  bloodSupply: string | null;
  clinical: string | null;
  curated: boolean;
};

export type Card = {
  en_card: EnglishCard;
  fma: string;
  it: string | null;
  la: string | null;
  en: string;
  synonyms: string[];
  system: string;
  systemKey: number;
  region: string;
  side: string;
  /** Colore proprio, dove quello del sistema non basta (organi, capelli, occhi). */
  color?: number[] | null;
  description: string | null;
  function: string | null;
  origin: string | null;
  insertion: string | null;
  innervation: string | null;
  bloodSupply: string | null;
  clinical: string | null;
  curated: boolean;
  /** Geometria ricostruita per interpolazione (raccordi tendinei): va detto. */
  reconstructed?: boolean;
  /** Modello derivato da Z-Anatomy: licenza CC BY-SA 4.0 (gli altri CC BY 4.0). */
  shareAlike?: boolean;
  /**
   * Provenienza di ogni campo presente: curated (scheda verificata), dataset,
   * wikidata, derived (composto per regola), reconstructed. Gli atlanti
   * esportati prima della r16 non l'hanno.
   */
  sources?: Record<string, "curated" | "dataset" | "wikidata" | "derived" | "reconstructed">;
  dataset: string;
  triangles: number;
  sizeMM: number[];
  related: { id: string; name: string; kind: string }[];
  ancestry: { id: string; name: string }[];
};

export type SystemInfo = { key: number; name: string; nameEN?: string; count: number; color: number[] };

const root = path.join(process.cwd(), "public", "data");

let indexCache: IndexEntry[] | null = null;
let systemNameCache: Map<number, string[]> | null = null;

/**
 * I nomi dei sistemi, cercabili insieme a quelli delle strutture.
 *
 * Senza questo, «legamento» non trova niente: le 32 strutture del sistema
 * Legamenti portano nel dataset solo il nome inglese, e il sistema a cui
 * appartengono — che è esattamente il modo in cui una persona le nomina —
 * non era testo su cui cercare.
 */
function systemNames(): Map<number, string[]> {
  if (!systemNameCache) {
    systemNameCache = new Map(
      loadSystems().map((s) => [s.key, [s.name, s.nameEN].filter(Boolean).map((v) => normalize(v as string))])
    );
  }
  return systemNameCache;
}

const haystackCache = new Map<string, string[]>();

/** Tutti i testi su cui una struttura può essere trovata, già normalizzati:
 *  si calcolano una volta per istanza invece che a ogni ricerca. */
function haystacksFor(e: IndexEntry): string[] {
  let h = haystackCache.get(e.fma);
  if (!h) {
    const names = [e.it, e.en, e.la, e.fma].filter(Boolean).map((v) => normalize(v as string));
    h = names.concat(systemNames().get(e.sys) ?? []);
    haystackCache.set(e.fma, h);
  }
  return h;
}

export function loadIndex(): IndexEntry[] {
  if (!indexCache) {
    indexCache = JSON.parse(fs.readFileSync(path.join(root, "index.json"), "utf8"));
  }
  return indexCache!;
}

// I dati cambiano solo a ogni deploy: si leggono una volta per istanza, come l'indice.
let systemsCache: SystemInfo[] | null = null;
let metaCache: Record<string, unknown> | null = null;

export function loadSystems(): SystemInfo[] {
  if (!systemsCache) {
    systemsCache = JSON.parse(fs.readFileSync(path.join(root, "systems.json"), "utf8"));
  }
  return systemsCache!;
}

export function loadMeta(): Record<string, unknown> {
  if (!metaCache) {
    metaCache = JSON.parse(fs.readFileSync(path.join(root, "meta.json"), "utf8"));
  }
  return metaCache!;
}

/** Vero se esiste la scheda (e quindi la pagina /s/<id>): gli antenati e i
 *  correlati includono nodi FMA di raggruppamento che una pagina non ce l'hanno. */
/**
 * Identificativi ammessi: FMA del dataset di base, TD e TB per le porzioni
 * tendinee (TB quelle ricostruite), ZA per le impronte di inserzione, ZL per
 * legamenti e capsule ricostruiti. Il filtro impedisce che un percorso
 * arbitrario arrivi al filesystem.
 */
const STRUCTURE_ID = /^(FMA\d+|T[DB][0-9A-F]{6}|Z[AL][0-9A-F]{6})$/;

export function hasCard(fma: string): boolean {
  return STRUCTURE_ID.test(fma) && fs.existsSync(path.join(root, "s", `${fma}.json`));
}

export function loadCard(fma: string): Card | null {
  const file = path.join(root, "s", `${fma}.json`);
  if (!STRUCTURE_ID.test(fma) || !fs.existsSync(file)) return null;
  return JSON.parse(fs.readFileSync(file, "utf8"));
}

/** Scheda nella lingua richiesta, con gli stessi campi per entrambe. */
export function localized(card: Card, lang: "it" | "en") {
  if (lang === "en") {
    const e = card.en_card;
    return {
      name: e.name,
      la: e.la,
      other: card.it,
      system: e.system,
      region: e.region,
      side: e.side,
      unpairedLabel: "Unpaired / median",
      description: e.description,
      function: e.function,
      origin: e.origin,
      insertion: e.insertion,
      innervation: e.innervation,
      bloodSupply: e.bloodSupply,
      clinical: e.clinical,
      curated: e.curated,
    };
  }
  return {
    name: card.it ?? card.en,
    la: card.la,
    other: card.en,
    system: card.system,
    region: card.region,
    side: card.side,
    unpairedLabel: "Impari / mediano",
    description: card.description,
    function: card.function,
    origin: card.origin,
    insertion: card.insertion,
    innervation: card.innervation,
    bloodSupply: card.bloodSupply,
    clinical: card.clinical,
    curated: card.curated,
  };
}

/** Nome preferito: italiano se c'è, altrimenti il termine del dataset. */
export function displayName(e: { it: string | null; en: string }): string {
  return e.it ?? e.en;
}

const accents = /[̀-ͯ]/g;
// Apostrofo dritto, tipografico (quello che iPhone e Mac inseriscono da soli),
// lettera modificatrice e accento grave usato al suo posto.
const apostrophes = /['’ʼ`]/g;

/** Testo confrontabile: senza accenti, minuscolo, con l'elisione sciolta in
 *  due parole. «tendine d'Achille» diventa «tendine d achille» e trova
 *  «tendine di Achille»; senza questo il termine «d'achille» non compariva in
 *  nessun nome. */
function normalize(s: string): string {
  return s.normalize("NFD").replace(accents, "").replace(apostrophes, " ").toLowerCase();
}

/** Lunghezza massima della domanda e numero massimo di termini: oltre, una
 *  ricerca anonima costerebbe secondi di CPU (termini × 2.655 strutture). */
const MAX_QUERY_LENGTH = 200;
const MAX_TERMS = 8;

/** I termini di una domanda, normalizzati, senza doppioni e senza le lettere
 *  isolate lasciate dall'elisione («d», «l»), che corrisponderebbero a
 *  qualsiasi parola con quell'iniziale. */
function queryTerms(query: string): string[] {
  const q = normalize(query.slice(0, MAX_QUERY_LENGTH).trim());
  const terms = q.split(/\s+/).filter((t) => t.length >= 2);
  return [...new Set(terms)].slice(0, MAX_TERMS);
}

type Term = { text: string; wordStart: RegExp };

/** Prepara i termini una volta per ricerca, invece di un'espressione regolare
 *  nuova per ogni struttura e ogni nome. */
function compileTerms(terms: string[]): Term[] {
  return terms.map((text) => ({
    text,
    wordStart: new RegExp(`\\b${text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}`),
  }));
}

/**
 * Ricerca per nome italiano, inglese, latino e identificativo FMA.
 * Ordina per: corrispondenza esatta, inizio parola, contenuto, e a parità
 * privilegia le strutture con scheda redazionale e i nomi più brevi.
 */
/**
 * Esito di una ricerca: le corrispondenze piene e, quando non ce ne sono,
 * quelle parziali.
 *
 * Serve perché le domande vere non sono chiavi di ricerca. Chi chiede
 * «legamento crociato anteriore» a un assistente si aspetta una risposta
 * anche se quel legamento non sta nel dataset — e sapere che l'atlante ha 32
 * legamenti, nessuno dei quali è quello, vale molto più di un elenco vuoto
 * che sembra un guasto.
 */
export type SearchOutcome = {
  /** Strutture che soddisfano ogni termine della domanda. */
  exact: IndexEntry[];
  /** Strutture che ne soddisfano solo una parte, dalla più vicina. */
  near: IndexEntry[];
  /** I termini della domanda che non trovano riscontro in nessuna struttura. */
  unmatchedTerms: string[];
};

/** Ricerca piena, e se non dà nulla ricerca per singoli termini. */
export function searchWithFallback(query: string, limit = 20): SearchOutcome {
  const exact = search(query, limit);
  const terms = compileTerms(queryTerms(query));
  if (exact.length > 0 || terms.length < 2) {
    return { exact, near: [], unmatchedTerms: [] };
  }

  // Quali termini esistono da qualche parte nell'indice, e quali no.
  const matched = new Set<string>();
  const scored = new Map<string, { e: IndexEntry; hits: number; score: number }>();
  for (const e of loadIndex()) {
    const haystacks = haystacksFor(e);
    let hits = 0;
    let score = 0;
    for (const term of terms) {
      const best = termScore(term, haystacks);
      if (best > 0) {
        hits += 1;
        score += best;
        matched.add(term.text);
      }
    }
    if (hits > 0) {
      scored.set(e.fma, { e, hits, score: score + e.c * 8 });
    }
  }

  const near = [...scored.values()]
    // Prima chi soddisfa più termini, poi chi li soddisfa meglio.
    .sort((a, b) => b.hits - a.hits || b.score - a.score)
    .slice(0, limit)
    .map((s) => s.e);

  return { exact: [], near, unmatchedTerms: terms.map((t) => t.text).filter((t) => !matched.has(t)) };
}

/** Quanto bene un termine corrisponde a uno dei nomi di una struttura. */
function termScore(term: Term, haystacks: string[]): number {
  const t = term.text;
  let best = 0;
  for (const h of haystacks) {
    if (h === t) best = Math.max(best, 100);
    else if (h.startsWith(t)) best = Math.max(best, 70);
    else if (term.wordStart.test(h)) best = Math.max(best, 50);
    else if (h.includes(t)) best = Math.max(best, 25);
    else if (sameStem(t, h)) best = Math.max(best, 60);
  }
  return best;
}

/**
 * Vero per parole che differiscono solo nella desinenza: «legamento» e
 * «Legamenti», «muscolo» e «muscoli», «vertebra» e «vertebrae». In italiano
 * la differenza fra singolare e plurale è l'ultima lettera, e chi cerca non
 * ha ragione di indovinare quale forma sia stata scritta nel dataset.
 */
function sameStem(a: string, b: string): boolean {
  if (a.length < 5 || b.length < 5) return false;
  if (Math.abs(a.length - b.length) > 1) return false;
  const stem = Math.min(a.length, b.length) - 1;
  return a.slice(0, stem) === b.slice(0, stem);
}

export function search(query: string, limit = 20): IndexEntry[] {
  const terms = compileTerms(queryTerms(query));
  if (terms.length === 0) return [];
  limit = Number.isFinite(limit) && limit > 0 ? Math.min(Math.floor(limit), 50) : 20;
  const scored: { e: IndexEntry; score: number }[] = [];

  for (const e of loadIndex()) {
    const haystacks = haystacksFor(e);
    let score = 0;
    for (const term of terms) {
      const best = termScore(term, haystacks);
      // Ogni termine deve trovare riscontro: una corrispondenza piena è
      // quella che soddisfa l'intera domanda.
      if (best === 0) { score = 0; break; }
      score += best;
    }
    if (score > 0) {
      score += e.c * 8;
      score -= Math.min(displayName(e).length, 60) / 12;
      scored.push({ e, score });
    }
  }
  scored.sort((a, b) => b.score - a.score);
  return scored.slice(0, limit).map((s) => s.e);
}
