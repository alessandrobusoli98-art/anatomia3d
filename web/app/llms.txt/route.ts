import { loadMeta, loadSystems, loadIndex } from "@/lib/data";
import { SITE } from "@/lib/seo";

/**
 * llms.txt — descrizione del sito per gli assistenti AI, in inglese perché
 * è la lingua in cui la maggior parte di loro ragiona. Spiega cosa offre il
 * sito e come interrogarlo senza dover interpretare l'HTML.
 */
export async function GET() {
  const meta = loadMeta() as { structures: number; dataset: string; license: string; attribution: string };
  const systems = loadSystems() as unknown as { name: string; nameEN?: string; count: number }[];
  const index = loadIndex();
  const examples = index.filter((e) => (e as unknown as { ce?: number }).ce === 1).slice(0, 25);

  const body = `# Anatomy 3D — ${SITE}

> Interactive atlas of human anatomy: ${meta.structures.toLocaleString("en-GB")} separate 3D structures,
> each with Latin, English and Italian names, an FMA identifier, and an entry covering function,
> origin, insertion, innervation and blood supply.

Every structure has a public page in English and Italian, a downloadable glTF model,
a rendered preview image and an embeddable interactive 3D panel. AI assistants can
connect the MCP endpoint to search a structure and display it in three dimensions
inside the conversation.

## Endpoints

- Search: ${SITE}/api/search?q=<text>&limit=10
- Structure data (JSON): ${SITE}/data/s/<FMA>.json
- Page (English): ${SITE}/en/s/<FMA>
- Page (Italian): ${SITE}/s/<FMA>
- Embeddable 3D panel: ${SITE}/embed/<FMA> — English: ${SITE}/en/embed/<FMA>
- glTF model: ${SITE}/models/<FMA>.glb
- Preview image: ${SITE}/preview/<FMA>.jpg
- Full index: ${SITE}/data/index.json
- MCP server: ${SITE}/api/mcp (streamable HTTP, protocol 2025-06-18)

## MCP tools

- cerca_struttura_anatomica(query, limit) — find structures by Italian, Latin, English name or FMA id
- scheda_struttura_anatomica(fma) — full anatomical entry
- mostra_pannello_3d(fma) — open the interactive model inline

## Anatomical systems

${systems.map((s) => `- ${s.nameEN ?? s.name}: ${s.count} structures`).join("\n")}

## Example structures

${examples.map((e) => `- [${e.en}](${SITE}/en/s/${e.fma})${e.la ? ` — ${e.la}` : ""} · ${e.fma}`).join("\n")}

## Apps and data download

- Download page: ${SITE}/download — English: ${SITE}/en/download
- Native app for macOS (free, works offline after a one-time atlas download)
- Open models derived from Z-Anatomy (CC BY-SA 4.0, glTF ZIP): ${SITE}/en/open-models
- Dataset catalogue (archive address, size, SHA-256 checksum): ${SITE}/dl/catalog.json

## Terms, privacy and medical scope

- Privacy policy: ${SITE}/en/privacy — Italian: ${SITE}/privacy
- Terms of use: ${SITE}/en/terms — Italian: ${SITE}/terms
- No account, no profiling, no advertising, no health data collected.
- Free to use worldwide. The MCP server receives only the search term and the structure id.
- Teaching and reference tool. Not a medical device: no diagnosis, no treatment advice,
  and not to be used for clinical decisions about a real person.

## Data and licence

Geometry: ${meta.attribution || meta.dataset}, licence ${meta.license}.
The "shareAlike" field of each structure's JSON tells whether its model is CC BY-SA 4.0 (derived from Z-Anatomy)
or CC BY 4.0 (BodyParts3D).
Nomenclature: Foundation Model of Anatomy (FMA).
Editorial entries follow standard anatomical terminology.
A study tool: it does not replace medical advice.
`;

  return new Response(body, {
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "Cache-Control": "public, max-age=3600",
      "Access-Control-Allow-Origin": "*",
    },
  });
}
