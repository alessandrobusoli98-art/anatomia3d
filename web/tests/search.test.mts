// Test della ricerca e del caricamento dei dati (lib/data.ts) su un campione
// fisso dell'indice: girano senza l'esportazione completa, quindi anche in CI.
//   npm test
import { test } from "node:test";
import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath } from "node:url";

// lib/data.ts legge da <cwd>/public/data: si punta al campione.
const here = path.dirname(fileURLToPath(import.meta.url));
process.chdir(path.join(here, "fixtures"));
const { search, searchWithFallback, hasCard, loadCard } = await import("../lib/data.ts");

const ids = (q: string, limit = 20) => search(q, limit).map((e) => e.fma);

test("l'apostrofo, dritto o tipografico, scioglie l'elisione", () => {
  for (const q of ["tendine d'Achille", "tendine d’Achille", "tendine di Achille"]) {
    assert.deepEqual(ids(q).sort(), ["FMA258847", "FMA264844"], q);
  }
  assert.ok(ids("nervo cutaneo mediale dell’avambraccio").includes("ZAB11DCE"));
  assert.deepEqual(ids("l'arco aortico"), ["FMA3768"]);
});

test("nomi italiani, latini, inglesi e codici", () => {
  assert.equal(ids("soleo")[0], "FMA22558");
  assert.equal(ids("musculus soleus")[0], "FMA22558");
  assert.equal(ids("right soleus")[0], "FMA22558");
  assert.equal(ids("FMA24474")[0], "FMA24474");
  assert.ok(ids("legamento").length > 0, "il nome del sistema deve trovare i legamenti");
});

test("limiti: risultati, lunghezza della domanda, lettere isolate", () => {
  assert.ok(search("legamento", -1).length <= 20);
  assert.ok(search("legamento", Number.NaN).length <= 20);
  assert.ok(search("legamento", 999).length <= 50);
  assert.deepEqual(search("a", 20), []);
  assert.deepEqual(search("   ", 20), []);
  const started = performance.now();
  search(Array.from({ length: 3000 }, (_, i) => `zz${i}`).join(" "), 20);
  searchWithFallback(Array.from({ length: 3000 }, (_, i) => `zz${i}`).join(" "), 20);
  assert.ok(performance.now() - started < 200, "una domanda enorme deve restare economica");
});

test("senza corrispondenza piena: strutture vicine e termini mancanti", () => {
  const r = searchWithFallback("osso di smith");
  assert.equal(r.exact.length, 0);
  assert.ok(r.unmatchedTerms.includes("smith"));
});

test("gli identificativi non validi non toccano il disco", () => {
  for (const bad of ["../meta", "..%2Fmeta", "FMA1/../../x", "", "fma22558"]) {
    assert.equal(hasCard(bad), false, bad);
    assert.equal(loadCard(bad), null, bad);
  }
  assert.equal(hasCard("FMA22558"), true);
  assert.equal(loadCard("FMA22558")?.fma, "FMA22558");
});

test("casi condivisi con l'app (search-cases.json)", async () => {
  const { readFileSync } = await import("node:fs");
  const { cases } = JSON.parse(readFileSync(path.join(here, "search-cases.json"), "utf8"));
  for (const c of cases) assert.equal(ids(c.q)[0], c.top, c.q);
});
