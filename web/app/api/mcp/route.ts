import { NextRequest, NextResponse } from "next/server";
import { search, searchWithFallback, loadCard, loadSystems, loadMeta, displayName, type Card, type IndexEntry } from "@/lib/data";
import { modelUrl } from "@/lib/models";
import widgetVersion from "@/lib/widget-version.json";

/**
 * Endpoint MCP (Model Context Protocol) su HTTP.
 *
 * È il modo con cui gli assistenti AI chiamano strumenti esterni: collegando
 * questo indirizzo, quando qualcuno chiede di una struttura anatomica
 * l'assistente può cercarla, leggerne la scheda e mostrare il pannello 3D
 * direttamente nella conversazione.
 */

const PROTOCOL_VERSION = "2025-06-18";

/** Una chiamata di strumento dura al massimo qualche decina di millisecondi. */
export const maxDuration = 10;

function siteURL(request: NextRequest): string {
  const configured = process.env.NEXT_PUBLIC_SITE_URL;
  if (configured) return configured.replace(/\/$/, "");
  // In produzione il dominio è fisso: le intestazioni della richiesta finiscono
  // nello script e nella CSP del pannello e non vanno prese per buone.
  if (process.env.NODE_ENV === "production") return "https://anatomia3d.app";
  const host = request.headers.get("x-forwarded-host") ?? request.headers.get("host") ?? "localhost:3000";
  const proto = request.headers.get("x-forwarded-proto") ?? "https";
  return `${proto}://${host}`;
}

/**
 * Il pannello mostrato nella conversazione. Due indirizzi per lo stesso
 * componente: quello MCP Apps, lo standard che Claude segue, e quello che
 * ChatGPT lega a openai/outputTemplate con il proprio tipo di contenuto.
 */
const APP_URI = "ui://anatomia3d/pannello-3d.html";
const WIDGET_URI = "ui://anatomia3d/pannello";
const APP_MIME = "text/html;profile=mcp-app";
const SKYBRIDGE_MIME = "text/html+skybridge";

function widgetHTML(base: string): string {
  // Il modello si disegna dentro il componente: Claude non consente iframe
  // annidati, quindi incorniciare /embed lascerebbe un riquadro vuoto.
  return `<!doctype html>
<html lang="it"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body><script src="${base}/mcp/pannello.js?v=${widgetVersion.pannello}"></script></body></html>`;
}

function widgetMeta(base: string) {
  return {
    // Il componente scarica lo script e i modelli da questo dominio, e niente altro.
    ui: {
      csp: { connectDomains: [base], resourceDomains: [base] },
      prefersBorder: false,
    },
    "openai/widgetCSP": { connect_domains: [base], resource_domains: [base] },
    "openai/widgetPrefersBorder": false,
    "openai/widgetDescription":
      "Modello 3D interattivo della struttura anatomica richiesta, con nomenclatura e collegamento alla scheda completa.",
  };
}

function structureColor(card: Card): number[] | null {
  if (card.color) return card.color.slice(0, 3);
  const system = loadSystems().find((s) => s.key === card.systemKey);
  return system ? system.color.slice(0, 3) : null;
}

/** Ciò che il pannello deve sapere di una struttura per disegnarla. */
function panelStructure(card: Card, base: string) {
  return {
    fma: card.fma,
    name: card.it ?? card.en,
    latin: card.la,
    system: card.system,
    color: structureColor(card),
    model: `${base}${modelUrl(`${card.fma}.glb`)}`,
    page: `${base}/s/${card.fma}`,
    preview: `${base}/preview/${card.fma}.jpg`,
  };
}

function cardText(card: Card, base: string): string {
  const name = card.it ?? card.en;
  const lines: string[] = [];
  lines.push(`## ${name}`);
  const nomenclature = [
    card.la ? `latino: ${card.la}` : null,
    `inglese: ${card.en}`,
    // Solo il dataset di base ha identificativi FMA: le porzioni tendinee e
    // le impronte di inserzione hanno un identificativo nostro, e chiamarlo
    // FMA manderebbe l'assistente a cercarlo in un vocabolario che non lo ha.
    /^FMA\d+$/.test(card.fma) ? `FMA: ${card.fma}` : `identificativo: ${card.fma}`,
  ].filter(Boolean);
  lines.push(nomenclature.join(" · "));
  lines.push(`Sistema: ${card.system} · Regione: ${card.region}${card.side !== "Impari / mediano" ? ` · Lato: ${card.side}` : ""}`);
  lines.push("");
  const fields: [string, string | null][] = [
    ["Descrizione", card.description],
    ["Funzione", card.function],
    ["Origine", card.origin],
    ["Inserzione", card.insertion],
    ["Innervazione", card.innervation],
    ["Vascolarizzazione", card.bloodSupply],
    ["Nota clinica", card.clinical],
  ];
  for (const [label, value] of fields) if (value) lines.push(`**${label}**: ${value}`);
  if (!card.curated && !card.description) {
    lines.push("_Per questa struttura sono disponibili nomenclatura e geometria; la scheda descrittiva non è ancora redatta._");
  }
  if (card.ancestry.length) lines.push(`**Parte di**: ${card.ancestry.map((a) => a.name).join(" → ")}`);
  lines.push("");
  lines.push(`Modello 3D interattivo: ${base}/embed/${card.fma}`);
  lines.push(`Scheda completa: ${base}/s/${card.fma}`);
  lines.push(card.shareAlike
    ? "Modello: da Z-Anatomy (Okubo K., Kervyn G.) e BodyParts3D (DBCLS), modificato, CC BY-SA 4.0"
    : "Modello: BodyParts3D, © The Database Center for Life Science, CC BY 4.0");
  return lines.join("\n");
}

const tools = [
  {
    name: "cerca_struttura_anatomica",
    title: "Cerca una struttura anatomica",
    // Le annotazioni determinano i permessi automatici: uno strumento di sola
    // lettura può essere eseguito senza chiedere conferma a ogni chiamata.
    annotations: { title: "Cerca una struttura anatomica", readOnlyHint: true, openWorldHint: false },
    description:
      "Cerca una struttura del corpo umano per nome italiano, latino, inglese o identificativo FMA. " +
      "Restituisce le corrispondenze con il sistema anatomico di appartenenza e il collegamento al modello 3D. " +
      "Pertinente per domande su un osso, un muscolo, un nervo, un vaso o un organo.",
    inputSchema: {
      type: "object",
      properties: {
        query: { type: "string", description: "Nome della struttura, es. 'grande gluteo', 'femur', 'aorta'" },
        limit: { type: "number", description: "Numero massimo di risultati (predefinito 8)" },
      },
      required: ["query"],
    },
  },
  {
    name: "scheda_struttura_anatomica",
    title: "Leggi la scheda di una struttura",
    annotations: { title: "Leggi la scheda di una struttura", readOnlyHint: true, openWorldHint: false },
    description:
      "Restituisce la scheda anatomica completa di una struttura identificata dal suo codice " +
      "(FMA per il dataset di base, TD e TB per le porzioni tendinee, ZA per le impronte di inserzione, ZL per legamenti e capsule): " +
      "nomi, descrizione, funzione, origine, inserzione, innervazione, vascolarizzazione, note cliniche " +
      "e il collegamento al modello 3D.",
    inputSchema: {
      type: "object",
      properties: { fma: { type: "string", description: "Identificativo della struttura, es. FMA22314, TDCBF39D o ZA28B689" } },
      required: ["fma"],
    },
  },
  {
    name: "mostra_pannello_3d",
    title: "Mostra la struttura in 3D",
    annotations: { title: "Mostra la struttura in 3D", readOnlyHint: true, openWorldHint: false },
    description:
      "Mostra nella conversazione il modello tridimensionale interattivo di una struttura anatomica, " +
      "da ruotare, ingrandire e vedere da cinque viste, con lo scheletro di contesto attivabile. " +
      "Accetta il nome della struttura (italiano, latino o inglese) oppure il suo identificativo; " +
      "con un nome mostra la corrispondenza migliore e le alternative più vicine. " +
      "Pertinente quando serve vedere la forma e i rapporti di una struttura.",
    inputSchema: {
      type: "object",
      properties: {
        nome: { type: "string", description: "Nome della struttura, es. 'soleo', 'musculus soleus', 'aorta addominale'" },
        fma: { type: "string", description: "Identificativo della struttura, es. FMA22558; ha la precedenza sul nome" },
      },
    },
    _meta: {
      ui: { resourceUri: APP_URI },
      // Chiave piatta delle prime versioni di MCP Apps, letta dagli host meno recenti.
      "ui/resourceUri": APP_URI,
      "openai/outputTemplate": WIDGET_URI,
      "openai/toolInvocation/invoking": "Preparo il modello 3D…",
      "openai/toolInvocation/invoked": "Modello 3D pronto",
      "openai/widgetAccessible": true,
    },
  },
];

function rpcResult(id: unknown, result: unknown) {
  return NextResponse.json({ jsonrpc: "2.0", id, result });
}
function rpcError(id: unknown, code: number, message: string) {
  return NextResponse.json({ jsonrpc: "2.0", id, error: { code, message } });
}

export async function GET(request: NextRequest) {
  const base = siteURL(request);
  const meta = loadMeta() as Record<string, unknown>;
  return NextResponse.json({
    name: "anatomia-3d",
    description: "Atlante anatomico 3D: ricerca, schede e pannello tridimensionale interattivo.",
    protocol: "mcp",
    protocolVersion: PROTOCOL_VERSION,
    endpoint: `${base}/api/mcp`,
    transport: "streamable-http",
    tools: tools.map((t) => ({ name: t.name, description: t.description })),
    dataset: meta,
  });
}

export async function POST(request: NextRequest) {
  const base = siteURL(request);
  let body: { jsonrpc?: string; id?: unknown; method?: string; params?: Record<string, unknown> };
  try {
    body = await request.json();
  } catch {
    return rpcError(null, -32700, "JSON non valido");
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return rpcError(null, -32600, "Richiesta non valida: serve un singolo oggetto JSON-RPC");
  }
  const { id, method, params } = body;

  // Le notifiche (senza id) non hanno risposta: il client attende solo 202.
  if (id === undefined && typeof method === "string" && method.startsWith("notifications/")) {
    return new NextResponse(null, { status: 202 });
  }

  switch (method) {
    case "initialize":
      return rpcResult(id, {
        protocolVersion: PROTOCOL_VERSION,
        capabilities: { tools: { listChanged: false }, resources: { listChanged: false } },
        serverInfo: { name: "anatomia-3d", version: "1.0.0", title: "Anatomia 3D" },
        instructions:
          "Atlante dell'anatomia umana: 2.655 strutture separate del corpo, ciascuna con nomenclatura " +
          "italiana, latina e inglese, scheda anatomica e modello tridimensionale. " +
          "La ricerca accetta un nome o un identificativo FMA e restituisce il codice che gli altri due " +
          "strumenti richiedono. Fonti dei modelli: BodyParts3D (DBCLS), licenza CC BY 4.0, e Z-Anatomy " +
          "(Okubo K., Kervyn G.), modificati, licenza CC BY-SA 4.0. " +
          "Strumento didattico e di riferimento, non un dispositivo medico: non fornisce diagnosi " +
          "né indicazioni terapeutiche.",
      });

    case "notifications/initialized":
      return new NextResponse(null, { status: 202 });

    case "ping":
      return rpcResult(id, {});

    case "tools/list":
      return rpcResult(id, { tools });

    case "resources/list":
      return rpcResult(id, {
        resources: [
          {
            uri: APP_URI,
            name: "Pannello anatomico 3D",
            description: "Componente interattivo che mostra una struttura in tre dimensioni.",
            mimeType: APP_MIME,
            _meta: widgetMeta(base),
          },
          {
            uri: WIDGET_URI,
            name: "Pannello anatomico 3D (ChatGPT)",
            description: "Lo stesso componente, nel formato dell'Apps SDK di ChatGPT.",
            mimeType: SKYBRIDGE_MIME,
            _meta: widgetMeta(base),
          },
        ],
      });

    case "resources/read": {
      const uri = (params?.uri as string) ?? "";
      if (uri !== APP_URI && uri !== WIDGET_URI) return rpcError(id, -32602, `Risorsa sconosciuta: ${uri}`);
      return rpcResult(id, {
        contents: [{
          uri,
          mimeType: uri === APP_URI ? APP_MIME : SKYBRIDGE_MIME,
          text: widgetHTML(base),
          _meta: widgetMeta(base),
        }],
      });
    }

    case "tools/call": {
      const name = params?.name as string;
      const args = (params?.arguments ?? {}) as Record<string, unknown>;

      if (name === "cerca_struttura_anatomica") {
        const query = String(args.query ?? "").trim();
        if (!query) {
          return rpcResult(id, {
            content: [{
              type: "text",
              text: "Il parametro «query» è obbligatorio: indica il nome della struttura da cercare, "
                  + "in italiano, latino o inglese, oppure il suo identificativo FMA (es. «soleo», "
                  + "«musculus soleus», «soleus», «FMA22558»).",
            }],
            isError: true,
          });
        }
        const requested = Number(args.limit ?? 8);
        const limit = Number.isFinite(requested) && requested > 0 ? Math.min(Math.floor(requested), 25) : 8;
        const systems = new Map(loadSystems().map((s) => [s.key, s.name]));
        const outcome = searchWithFallback(query, limit);
        const hits = outcome.exact;

        // Nessuna corrispondenza piena: si risponde con le strutture vicine e
        // si dice quale parte della domanda l'atlante non copre, invece di
        // restituire un elenco vuoto che sembra un guasto.
        if (hits.length === 0) {
          const missing = outcome.unmatchedTerms.length
            ? `L'atlante non contiene nessuna struttura chiamata «${outcome.unmatchedTerms.join("», «")}». `
            : `Nessuna struttura corrisponde a «${query}». `;
          if (outcome.near.length === 0) {
            return rpcResult(id, {
              content: [{
                type: "text",
                text: missing
                    + "L'atlante indicizza 2.655 strutture con nomenclatura italiana, latina e "
                    + "inglese: prova con il nome latino, con un termine più generale (per esempio "
                    + "«femore» invece di «collo del femore»), oppure con l'identificativo FMA.",
              }],
              structuredContent: { query, results: [], nearMatches: [], unmatchedTerms: outcome.unmatchedTerms },
            });
          }
          const nearLines = outcome.near.map(
            (e: IndexEntry) =>
              `- **${displayName(e)}** — ${systems.get(e.sys) ?? ""}${e.la ? ` · ${e.la}` : ""} · ${e.fma}\n  3D: ${base}/embed/${e.fma}`
          );
          return rpcResult(id, {
            content: [{
              type: "text",
              text: missing
                  + "La copertura varia per sistema: la geometria viene da BodyParts3D, che include "
                  + "alcune strutture e non altre, e niente viene aggiunto per colmare un vuoto.\n\n"
                  + `Strutture vicine presenti nell'atlante:\n\n${nearLines.join("\n")}`,
            }],
            structuredContent: {
              query,
              results: [],
              unmatchedTerms: outcome.unmatchedTerms,
              nearMatches: outcome.near.map((e: IndexEntry) => ({
                fma: e.fma,
                name: displayName(e),
                latin: e.la,
                english: e.en,
                system: systems.get(e.sys) ?? null,
                panel: `${base}/embed/${e.fma}`,
                page: `${base}/s/${e.fma}`,
              })),
            },
          });
        }
        const lines = hits.map(
          (e) =>
            `- **${displayName(e)}** — ${systems.get(e.sys) ?? ""}${e.la ? ` · ${e.la}` : ""} · ${e.fma}\n  3D: ${base}/embed/${e.fma}`
        );
        return rpcResult(id, {
          content: [{
            type: "text",
            text: hits.length === 1
              ? `Una struttura corrisponde a «${query}»:\n\n${lines.join("\n")}`
              : `Trovate ${hits.length} strutture per «${query}»:\n\n${lines.join("\n")}`,
          }],
          structuredContent: {
            query,
            results: hits.map((e) => ({
              fma: e.fma,
              name: displayName(e),
              latin: e.la,
              english: e.en,
              system: systems.get(e.sys) ?? null,
              panel: `${base}/embed/${e.fma}`,
              page: `${base}/s/${e.fma}`,
            })),
          },
        });
      }

      // Il pannello si apre anche dal nome: chi chiede «mostrami il soleo»
      // vede il modello con una sola chiamata, senza passare dalla ricerca.
      let alternatives: IndexEntry[] = [];
      if (name === "mostra_pannello_3d" && !String(args.fma ?? "").trim() && String(args.nome ?? "").trim()) {
        const query = String(args.nome).trim();
        const outcome = searchWithFallback(query, 12);
        const hits = outcome.exact;
        // Senza una corrispondenza piena il pannello non apre niente: mostrare
        // una struttura presa da un solo termine della domanda («osso di
        // Smith» → un'inserzione qualsiasi su un osso) sembrerebbe la risposta.
        if (hits.length === 0) {
          const near = outcome.near.slice(0, 5).map((e) => `${displayName(e)} (${e.fma})`);
          return rpcResult(id, {
            content: [{
              type: "text",
              text: `L'atlante non contiene nessuna struttura chiamata «${query}». `
                  + (near.length ? `Strutture vicine presenti: ${near.join(", ")}. ` : "")
                  + "Prova con il nome latino, con un termine più generale (per esempio «femore» "
                  + "invece di «collo del femore»), oppure con l'identificativo FMA.",
            }],
            isError: true,
          });
        }
        args.fma = hits[0].fma;
        // Le impronte di inserzione (ZA) affollano le alternative di ogni
        // muscolo: restano solo quando è un'impronta ciò che si cerca.
        const isZone = (e: IndexEntry) => e.fma.startsWith("ZA");
        alternatives = hits.slice(1).filter((e) => isZone(hits[0]) || !isZone(e)).slice(0, 5);
      }

      if (name === "scheda_struttura_anatomica" || name === "mostra_pannello_3d") {
        const fma = String(args.fma ?? "").trim();
        if (!fma) {
          return rpcResult(id, {
            content: [{
              type: "text",
              text: (name === "mostra_pannello_3d"
                  ? "Serve il nome della struttura («nome») oppure il suo identificativo («fma»). "
                  : "Il parametro «fma» è obbligatorio. ")
                  + "L'identificativo della struttura è "
                  + "FMA seguita da cifre per il dataset di base (es. FMA22558), "
                  + "TD e TB per le porzioni tendinee, ZA per le impronte di inserzione e ZL per legamenti e capsule. "
                  + "Lo restituisce cerca_struttura_anatomica.",
            }],
            isError: true,
          });
        }
        const card = loadCard(fma);
        if (!card) return rpcResult(id, {
          content: [{
            type: "text",
            text: `Nessuna struttura con identificativo «${fma}». Gli identificativi sono `
                + "FMA seguita da cifre per le strutture del dataset, TD e TB per le porzioni "
                + "tendinee, ZA per le impronte di inserzione e ZL per legamenti e capsule; per ottenere quello giusto "
                + "cerca la struttura per nome con cerca_struttura_anatomica.",
          }],
          isError: true,
        });
        // La scheda strutturata porta gli stessi campi del testo. Prometterne
        // sette e restituire solo la nomenclatura lascia a mani vuote ogni
        // client che legge i dati invece della prosa.
        const structured = {
          fma: card.fma,
          name: card.it ?? card.en,
          latin: card.la,
          english: card.en,
          synonyms: card.synonyms,
          system: card.system,
          region: card.region,
          side: card.side,
          description: card.description,
          function: card.function,
          origin: card.origin,
          insertion: card.insertion,
          innervation: card.innervation,
          bloodSupply: card.bloodSupply,
          clinical: card.clinical,
          /// Vero quando i campi qui sopra sono una scheda redazionale scritta
          /// da noi; falso quando la struttura ha solo nomenclatura e geometria.
          curated: card.curated,
          reconstructed: card.reconstructed ?? false,
          /// Licenza e autori del modello 3D di questa struttura.
          modelLicense: card.shareAlike ? "CC BY-SA 4.0" : "CC BY 4.0",
          modelAttribution: card.shareAlike
            ? "Z-Anatomy (Okubo K., Kervyn G.), doi:10.5281/zenodo.4953712, da BodyParts3D, © The Database Center for Life Science; modificato"
            : "BodyParts3D, © The Database Center for Life Science",
          /// Provenienza di ogni campo: curated, dataset, wikidata, derived
          /// (composto per regola), reconstructed.
          sources: card.sources ?? null,
          triangles: card.triangles,
          sizeMM: card.sizeMM,
          related: card.related,
          panel: `${base}/embed/${card.fma}`,
          page: `${base}/s/${card.fma}`,
          model: `${base}${modelUrl(`${card.fma}.glb`)}`,
          preview: `${base}/preview/${card.fma}.jpg`,
        };
        const result: Record<string, unknown> = {
          content: [
            { type: "text", text: cardText(card, base) },
            {
              type: "resource_link",
              uri: `${base}/preview/${card.fma}.jpg`,
              name: `${card.it ?? card.en} — anteprima`,
              mimeType: "image/jpeg",
            },
          ],
          structuredContent: structured,
        };
        if (name === "mostra_pannello_3d") {
          // Il pannello legge gli stessi campi della scheda, più ciò che serve
          // per disegnare: colore, scheletro di contesto e le alternative.
          result.structuredContent = {
            ...structured,
            ...panelStructure(card, base),
            context: `${base}${modelUrl("context/scheletro.glb")}`,
            alternatives: alternatives
              .map((e) => loadCard(e.fma))
              .filter((c): c is Card => c !== null)
              .map((c) => panelStructure(c, base)),
          };
          if (alternatives.length) {
            (result.content as { type: string; text?: string }[])[0].text +=
              "\n\nAltre strutture vicine al nome cercato, selezionabili nel pannello: "
              + alternatives.map((e) => `${displayName(e)} (${e.fma})`).join(", ") + ".";
          }
          result._meta = { "openai/outputTemplate": WIDGET_URI };
        }
        return rpcResult(id, result);
      }

      return rpcError(id, -32602, `Strumento sconosciuto: ${name}`);
    }

    default:
      return rpcError(id, -32601, `Metodo non supportato: ${method}`);
  }
}

export async function OPTIONS() {
  return new NextResponse(null, { status: 204 });
}
