// Prova di fumo di un deploy: ricerca, endpoint MCP, intestazioni e firma del
// catalogo, contro l'indirizzo indicato (predefinito: produzione).
//   node scripts/smoke.mjs [https://anatomia3d.app]
import { createPublicKey, verify } from "node:crypto";

const base = (process.argv[2] ?? "https://anatomia3d.app").replace(/\/$/, "");
// Deve coincidere con CatalogSignature.publicKeyBase64 nell'app.
const CATALOG_PUBLIC_KEY = "G+Ze01qIA5sQoJoX6feUODZGwnvC+psYAzkNuzBMp34=";

let failures = 0;
async function check(name, fn) {
  try {
    await fn();
    console.log(`✓ ${name}`);
  } catch (e) {
    failures++;
    console.error(`✗ ${name}: ${e.message}`);
  }
}
function expect(cond, msg) { if (!cond) throw new Error(msg); }
const rpc = (body) =>
  fetch(`${base}/api/mcp`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });

await check("ricerca con apostrofo", async () => {
  const r = await (await fetch(`${base}/api/search?q=${encodeURIComponent("tendine d’Achille")}`)).json();
  expect(r.results.some((x) => x.fma === "FMA258847"), "tendine di Achille non trovato");
});
await check("limit fuori intervallo", async () => {
  const r = await (await fetch(`${base}/api/search?q=muscolo&limit=-1`)).json();
  expect(r.count === 20, `attesi 20 risultati, arrivati ${r.count}`);
});
await check("MCP initialize e tools/list", async () => {
  const init = await (await rpc({ jsonrpc: "2.0", id: 1, method: "initialize", params: {} })).json();
  expect(init.result?.protocolVersion, "initialize senza protocolVersion");
  const list = await (await rpc({ jsonrpc: "2.0", id: 2, method: "tools/list" })).json();
  const names = list.result.tools.map((t) => t.name).sort();
  expect(names.join() === "cerca_struttura_anatomica,mostra_pannello_3d,scheda_struttura_anatomica", names.join());
  expect(list.result.tools.every((t) => t.annotations?.readOnlyHint === true), "readOnlyHint mancante");
});
await check("MCP notifiche → 202, corpo non valido → errore JSON-RPC", async () => {
  const n = await rpc({ jsonrpc: "2.0", method: "notifications/cancelled" });
  expect(n.status === 202, `notifica: ${n.status}`);
  const bad = await (await rpc(null)).json();
  expect(bad.error?.code === -32600, JSON.stringify(bad));
});
await check("MCP pannello per nome e risorsa MCP Apps", async () => {
  const r = await (await rpc({ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "mostra_pannello_3d", arguments: { nome: "soleo" } } })).json();
  expect(r.result?.structuredContent?.fma === "FMA22558", "soleo non aperto");
  const res = await (await rpc({ jsonrpc: "2.0", id: 4, method: "resources/read", params: { uri: "ui://anatomia3d/pannello-3d.html" } })).json();
  const c = res.result.contents[0];
  expect(c.mimeType === "text/html;profile=mcp-app", c.mimeType);
  const script = c.text.match(/src="([^"]+)"/)?.[1];
  expect(script, "script del pannello assente");
  const js = await fetch(script);
  expect(js.ok, `pannello.js: ${js.status}`);
});
await check("modelli liberi: pagina, ZIP e licenza nelle schede", async () => {
  for (const p of ["/open-models", "/en/open-models"]) {
    const html = await (await fetch(`${base}${p}`)).text();
    expect(html.includes("CC BY-SA 4.0") && html.includes("Kervyn"), `${p}: licenza o autori assenti`);
  }
  const pack = await (await fetch(`${base}/dl/open-models.json`)).json();
  const zip = await fetch(`${base}/dl/${pack.file}`, { method: "HEAD" });
  expect(zip.ok && Number(zip.headers.get("content-length") ?? pack.bytes) === pack.bytes, "ZIP assente o di peso diverso");
  const card = await (await fetch(`${base}/data/s/ZLE5C7C9.json`)).json();
  expect(card.shareAlike === true, "legamento rotuleo senza licenza share-alike");
});
await check("intestazioni di sicurezza", async () => {
  const r = await fetch(`${base}/`);
  expect(r.headers.get("x-content-type-options") === "nosniff", "nosniff mancante");
});
await check("catalogo firmato con la chiave dell'app", async () => {
  const data = Buffer.from(await (await fetch(`${base}/dl/catalog.json`)).arrayBuffer());
  const sigRes = await fetch(`${base}/dl/catalog.json.sig`);
  expect(sigRes.ok, `catalog.json.sig: ${sigRes.status}`);
  const sig = Buffer.from((await sigRes.text()).trim(), "base64");
  const der = Buffer.concat([Buffer.from("302a300506032b6570032100", "hex"), Buffer.from(CATALOG_PUBLIC_KEY, "base64")]);
  const key = createPublicKey({ key: der, format: "der", type: "spki" });
  expect(verify(null, data, key, sig), "firma non valida");
  const catalog = JSON.parse(data.toString("utf8"));
  for (const d of catalog.datasets) {
    const head = await fetch(d.archive, { method: "HEAD" });
    expect(head.ok, `${d.archive}: ${head.status}`);
  }
});

if (failures) {
  console.error(`\n${failures} controlli falliti su ${base}`);
  process.exit(1);
}
console.log(`\nTutto in ordine su ${base}`);
