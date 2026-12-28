// Compila il pannello che gli assistenti AI mostrano nella conversazione.
//
// Il pannello gira in un iframe isolato servito dall'assistente, non dal
// sito: non può usare il bundle di Next, quindi si compila a parte in un
// unico file, con three.js e la stessa resa del visualizzatore del sito.
// L'impronta del contenuto finisce nell'indirizzo, come per i modelli, così
// un pannello aggiornato non resta nascosto dietro la cache.
import { build } from "esbuild";
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const out = join(process.cwd(), "public", "mcp", "pannello.js");
mkdirSync(join(process.cwd(), "public", "mcp"), { recursive: true });
await build({
  entryPoints: [join(process.cwd(), "widget", "pannello.ts")],
  bundle: true,
  minify: true,
  format: "iife",
  target: "es2020",
  outfile: out,
  legalComments: "none",
  logLevel: "warning",
});
const hash = createHash("sha256").update(readFileSync(out)).digest("hex").slice(0, 10);
writeFileSync(join(process.cwd(), "lib", "widget-version.json"), JSON.stringify({ pannello: hash }));
console.log(`pannello MCP: ${(readFileSync(out).length / 1024).toFixed(0)} KB, impronta ${hash}`);
