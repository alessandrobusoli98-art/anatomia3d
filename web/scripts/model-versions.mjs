// Impronta del contenuto di ogni modello pubblicato.
//
// I file in /models sono serviti con cache «immutable» di un anno. Va bene
// finché un indirizzo non cambia mai contenuto, ma quando il dataset si
// rigenera lo stesso FMA38928.glb diventa un altro file: chi aveva visitato il
// sito prima continuava a vedere la copia vecchia. È andata proprio così con
// il retto del femore, che dopo la separazione dei tendini tornava rosa a fine
// animazione nei browser che lo avevano già in cache.
//
// Qui si calcola un'impronta per file e la si mette nell'indirizzo: un file
// cambiato ha un indirizzo nuovo, uno invariato resta in cache.
import { createHash } from "node:crypto";
import { readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { join, relative } from "node:path";

const root = join(process.cwd(), "public", "models");
const out = {};
function walk(dir) {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) walk(p);
    else if (name.endsWith(".glb")) {
      out[relative(root, p)] = createHash("sha256").update(readFileSync(p)).digest("hex").slice(0, 10);
    }
  }
}
walk(root);
writeFileSync(join(process.cwd(), "lib", "model-versions.json"), JSON.stringify(out));
console.log(`impronte dei modelli: ${Object.keys(out).length} file`);
