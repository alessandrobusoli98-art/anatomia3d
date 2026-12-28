import { modelUrl } from "@/lib/models";
import LazyViewer from "@/components/LazyViewer";
import Search from "@/components/Search";
import { loadCard, hasCard, loadSystems, loadMeta, localized } from "@/lib/data";
import { t, num, path, type Lang } from "@/lib/i18n";
import { notFound } from "next/navigation";

const SOURCE_LABEL = {
  it: { curated: "scheda", dataset: "dataset", wikidata: "Wikidata", derived: "composto", reconstructed: "ricostruzione" },
  en: { curated: "entry", dataset: "dataset", wikidata: "Wikidata", derived: "composed", reconstructed: "reconstruction" },
} as const;

const SOURCE_TITLE = {
  it: {
    curated: "Scheda redazionale verificata",
    dataset: "Dato del dataset di origine",
    wikidata: "Etichetta italiana di Wikidata (CC0), collegata attraverso l'identificativo FMA",
    derived: "Composto per regola da altri dati dell'atlante, per esempio un nome con il lato aggiunto",
    reconstructed: "Ricostruzione, non un'osservazione del dataset",
  },
  en: {
    curated: "Verified editorial entry",
    dataset: "Data from the source dataset",
    wikidata: "Italian label from Wikidata (CC0), linked through the FMA identifier",
    derived: "Composed by rule from other atlas data, such as a name with the side added",
    reconstructed: "Reconstruction, not an observation from the dataset",
  },
} as const;

/** Etichetta di provenienza di un campo, se l'atlante la registra. */
function SourceBadge({ source, lang }: { source?: keyof typeof SOURCE_LABEL.it; lang: Lang }) {
  if (!source) return null;
  return (
    <span className={`badge${source === "curated" ? "" : " data"}`} title={SOURCE_TITLE[lang][source]}>
      {SOURCE_LABEL[lang][source]}
    </span>
  );
}

function hex(c: number[]): string {
  return `#${c.map((x) => Math.round(Math.max(0, Math.min(1, x)) * 255).toString(16).padStart(2, "0")).join("")}`;
}

/** Pagina di una struttura, identica nelle due lingue. */
export default function StructureView({ fma, lang }: { fma: string; lang: Lang }) {
  const card = loadCard(fma);
  if (!card) notFound();
  const L = t(lang);
  const c = localized(card, lang);
  const system = loadSystems().find((s) => s.key === card.systemKey);
  const meta = loadMeta() as { attribution: string; license: string; dataset: string };

  // In inglese i campi vengono dalla scheda inglese curata; in italiano la
  // provenienza è quella registrata dall'atlante per ogni campo.
  const src = (key: string) =>
    lang === "en" ? (c.curated ? "curated" : undefined) : card.sources?.[key] ?? (card.curated ? "curated" : undefined);
  const fields: [string, string | null, string][] = [
    [L.description, c.description, "description"],
    [L.function, c.function, "function"],
    [L.origin, c.origin, "origin"],
    [L.insertion, c.insertion, "insertion"],
    [L.innervation, c.innervation, "innervation"],
    [L.bloodSupply, c.bloodSupply, "blood_supply"],
  ];

  return (
    <>
      <header className="topbar">
        <a href={path(lang, "/")} style={{ display: "flex", gap: 12, alignItems: "center" }}>
          <img src="/icon-192.png" alt="" width={192} height={192} />
          <div>
            <div className="name">{L.siteName}</div>
            <div className="sub">{L.tagline}</div>
          </div>
        </a>
        <Search lang={lang} />
        <a className="chip" href={lang === "en" ? `/s/${card.fma}` : `/en/s/${card.fma}`}>
          {L.otherLang}
        </a>
      </header>

      <main className="wrap">
        <div className="layout">
          <div className="stage">
            <LazyViewer
              fma={card.fma}
              preview={`/preview/${card.fma}.jpg`}
              alt={c.name}
              src={modelUrl(`${card.fma}.glb`)}
              contextSrc={modelUrl("context/scheletro.glb")}
              lang={lang}
              color={card.color ? [card.color[0], card.color[1], card.color[2]]
                : system ? [system.color[0], system.color[1], system.color[2]] : undefined}
            />
          </div>

          <article className="card">
            <h1>{c.name}</h1>
            <div className="chips">
              {system && (
                <span className="chip sys" style={{ background: hex(system.color) + "33", color: hex(system.color) }}>
                  {c.system}
                </span>
              )}
              <span className="chip">{c.region}</span>
                {card.reconstructed && (
                  <span className="chip" style={{ color: "#f0c070", borderColor: "rgba(240,192,112,0.4)" }}
                        title={lang === "en" ? "Reconstructed geometry, not dataset data" : "Geometria ricostruita, non dato del dataset"}>
                    {lang === "en" ? "reconstructed" : "ricostruita"}
                  </span>
                )}
              {c.side !== c.unpairedLabel && <span className="chip">{c.side}</span>}
              <span className="chip">{card.fma}</span>
            </div>

            <div className="field">
              <div className="k">{L.nomenclature}</div>
              <div className="v">
                <div>
                  {c.name}{" "}
                  {lang === "it" && card.it && <SourceBadge source={card.sources?.name_it} lang={lang} />}
                </div>
                {c.la && (
                  <div style={{ fontStyle: "italic" }}>
                    {c.la} <span style={{ color: "var(--faint)", fontStyle: "normal" }}>({L.latin})</span>{" "}
                    <SourceBadge source={card.sources?.name_la} lang={lang} />
                  </div>
                )}
                {c.other && c.other !== c.name && (
                  <div>
                    {c.other}{" "}
                    <span style={{ color: "var(--faint)" }}>
                      ({lang === "en" ? L.italian : L.datasetName})
                    </span>
                  </div>
                )}
              </div>
            </div>

            {fields.map(([label, value, key]) =>
              value ? (
                <div className="field" key={label}>
                  <div className="k">
                    {label}
                    <SourceBadge source={src(key) as keyof typeof SOURCE_LABEL.it | undefined} lang={lang} />
                  </div>
                  <div className="v">{value}</div>
                </div>
              ) : null
            )}

            {c.clinical && (
              <div className="field">
                <div className="k">{L.clinical}</div>
                <div className="clinical">{c.clinical}</div>
              </div>
            )}

            {/* L'avviso vale solo dove non c'è davvero niente da leggere: le
                porzioni tendinee e le impronte di inserzione portano una
                descrizione generata dal dataset, e dirle prive di scheda
                proprio sotto quella descrizione si contraddiceva. */}
            {!c.curated && !c.description && (
              <div className="field">
                <div className="v" style={{ color: "var(--muted)", fontSize: 13 }}>{L.noCard}</div>
              </div>
            )}

            {card.ancestry.length > 0 && (
              <div className="field">
                <div className="k">{L.partOf}</div>
                <div className="related">
                  {card.ancestry.map((a) =>
                    hasCard(a.id) ? (
                      <a key={a.id} href={path(lang, `/s/${a.id}`)}>{a.name}</a>
                    ) : (
                      <span key={a.id}>{a.name}</span>
                    ),
                  )}
                </div>
              </div>
            )}

            {card.related.length > 0 && (
              <div className="field">
                <div className="k">{L.related}</div>
                <div className="related">
                  {card.related.slice(0, 10).map((r) =>
                    hasCard(r.id) ? (
                      <a key={r.id + r.kind} href={path(lang, `/s/${r.id}`)}>{r.name}</a>
                    ) : (
                      <span key={r.id + r.kind}>{r.name}</span>
                    ),
                  )}
                </div>
              </div>
            )}

            <div className="field" style={{ marginTop: 18 }}>
              <div className="k">{L.model}</div>
              <div className="v" style={{ fontSize: 12.5, color: "var(--muted)" }}>
                {num(card.triangles, lang)} {L.triangles} ·{" "}
                {card.sizeMM.map((v) => Math.round(v)).join(" × ")} mm
                <br />
                {card.shareAlike ? (
                  <>
                    {L.modelLicence}:{" "}
                    <a href="https://creativecommons.org/licenses/by-sa/4.0/" rel="license noopener" style={{ color: "var(--accent)" }}>CC BY-SA 4.0</a>
                    {" · "}{L.shareAlikeCredit}{" "}
                    <a href={path(lang, "/open-models")} style={{ color: "var(--accent)" }}>{L.navOpenModels}</a>
                  </>
                ) : (
                  <>
                    {L.modelLicence}:{" "}
                    <a href="https://creativecommons.org/licenses/by/4.0/" rel="license noopener" style={{ color: "var(--accent)" }}>CC BY 4.0</a>
                  </>
                )}
                <br />
                <a href={modelUrl(`${card.fma}.glb`)} style={{ color: "var(--accent)" }}>{L.downloadGltf}</a>
                {" · "}
                <a href={path(lang, `/embed/${card.fma}`)} style={{ color: "var(--accent)" }}>{L.embedPanel}</a>
              </div>
            </div>
          </article>
        </div>

        <div className="footer">
          {meta.attribution || meta.dataset} — {meta.license}. {L.disclaimer}
          <br />
          <span className="foot-links">
            <a href={path(lang, "/download")}>{L.navDownload}</a>
            <a href={path(lang, "/privacy")}>{L.navPrivacy}</a>
            <a href={path(lang, "/open-models")}>{L.navOpenModels}</a>
            <a href={path(lang, "/terms")}>{L.navTerms}</a>
          </span>
        </div>
      </main>
    </>
  );
}
