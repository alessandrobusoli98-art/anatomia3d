// Controllo di coerenza dei dati esportati, prima di ogni build.
//
// Il sito, l'endpoint MCP e la ricerca leggono public/data, scritto da
// `a3dtool export-web`; i modelli e le anteprime arrivano da altri passaggi.
// Un'esportazione a metà o fatta da un'altra revisione dell'atlante non
// rompe la build: produce pagine che rispondono 404 o pannelli vuoti. Qui si
// ferma tutto prima del deploy.
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const data = join(root, "public", "data");
const fail = [];
const read = (p) => JSON.parse(readFileSync(p, "utf8"));

if (!existsSync(join(data, "index.json"))) {
  console.log("dati assenti (public/data): controllo saltato");
  process.exit(0);
}

const index = read(join(data, "index.json"));
const meta = read(join(data, "meta.json"));
const systems = new Set(read(join(data, "systems.json")).map((s) => s.key));
const versions = existsSync(join(root, "lib", "model-versions.json")) ? read(join(root, "lib", "model-versions.json")) : null;
const ID = /^(FMA\d+|T[DB][0-9A-F]{6}|Z[AL][0-9A-F]{6})$/;

if (index.length !== meta.structures) fail.push(`index.json ha ${index.length} voci, meta.json ne dichiara ${meta.structures}`);
const seen = new Set();
for (const e of index) {
  if (!ID.test(e.fma)) fail.push(`${e.fma}: identificativo non riconosciuto da lib/data.ts`);
  if (seen.has(e.fma)) fail.push(`${e.fma}: duplicato`);
  seen.add(e.fma);
  if (!systems.has(e.sys)) fail.push(`${e.fma}: sistema ${e.sys} assente da systems.json`);
  if (!existsSync(join(data, "s", `${e.fma}.json`))) fail.push(`${e.fma}: scheda mancante`);
  if (!existsSync(join(root, "public", "preview", `${e.fma}.jpg`))) fail.push(`${e.fma}: anteprima mancante`);
  if (versions && !versions[`${e.fma}.glb`]) fail.push(`${e.fma}: modello mancante`);
}
if (versions && !versions["context/scheletro.glb"]) fail.push("modello di contesto context/scheletro.glb mancante");

if (fail.length) {
  console.error(`✗ dati incoerenti (${fail.length} problemi):`);
  for (const f of fail.slice(0, 20)) console.error("  " + f);
  process.exit(1);
}
console.log(`✓ dati coerenti: ${index.length} strutture con scheda, anteprima e modello`);
