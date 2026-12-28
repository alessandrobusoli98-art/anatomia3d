import fs from "node:fs";
import path from "node:path";
import { num, path as lpath, t, type Lang } from "@/lib/i18n";
import { loadIndex } from "@/lib/data";
import { SITE } from "@/lib/seo";

type OpenModels = { file: string; revision: string; bytes: number; sha256: string; models: number; triangles: number };

const LICENSE = "https://creativecommons.org/licenses/by-sa/4.0/";
const SOURCE = "https://doi.org/10.5281/zenodo.4953712";

const copy = {
  it: {
    h1: "Modelli liberi da Z-Anatomy",
    lede: (n: string) =>
      `${n} modelli tridimensionali dell'atlante derivano da Z-Anatomy. Qui li scarichi tutti, al dettaglio pieno, in glTF: puoi usarli, modificarli e ridistribuirli con licenza CC BY-SA 4.0.`,
    pack: "Pacchetto completo",
    sub: (s: string, r: string) => `ZIP · ${s} MB · revisione ${r}`,
    models: "Modelli", triangles: "Triangoli", format: "Formato", licence: "Licenza",
    download: "Scarica i modelli",
    text: "Testo della licenza",
    inside: "Nello ZIP trovi un file .glb per struttura, il testo della licenza, le istruzioni e l'elenco con nomi, autori e modifiche. Non serve registrarsi.",
    creditTitle: "Autori e fonte",
    credit: `«Open source atlas of human anatomy» (Z-Anatomy), versione 1.0, di <strong>Kousaku Okubo</strong> (BodyParts3D) e <strong>Gauthier Kervyn</strong> (Z-Anatomy): <a href="${SOURCE}">doi:10.5281/zenodo.4953712</a>. Z-Anatomy deriva da BodyParts3D, © The Database Center for Life Science. Gli autori delle fonti non hanno approvato né sponsorizzano Anatomia 3D.`,
    changesTitle: "Che cosa abbiamo modificato",
    changes: [
      "Muscoli, nervi, vasi, legamenti e lobi polmonari: riposizionati, deformati e in parte semplificati per combaciare con lo scheletro di questo atlante; alcune strutture di sinistra sono speculari a quelle di destra.",
      "Impronte di origine e inserzione: riportate sulla superficie delle ossa.",
      "Tendini: separati dai muscoli di BodyParts3D lungo le impronte, o ricostruiti fino al loro contorno.",
      "Aponeurosi plantare e palmare, fascia toracolombare e legamento rotuleo: ricostruiti usando le impronte come guida.",
    ],
    reuseTitle: "Come riutilizzarli",
    reuse: "Cita gli autori, collega la licenza, indica le tue modifiche e distribuisci gli adattamenti con la stessa licenza. Puoi copiare questa riga:",
    creditLine: "Z-Anatomy (Okubo K., Kervyn G.), doi:10.5281/zenodo.4953712, da BodyParts3D, © The Database Center for Life Science; modificati da Anatomia 3D (anatomia3d.app), CC BY-SA 4.0",
    whyTitle: "Perché questa licenza",
    why: `La pagina Zenodo di Z-Anatomy indica CC BY 4.0, il file di licenza dentro l'archivio CC BY-SA 2.1 Giappone e il repository del progetto CC BY-SA 4.0. Applichiamo <a href="${LICENSE}">CC BY-SA 4.0</a> a tutto ciò che ne deriva: è compatibile con tutte e tre.`,
    restTitle: "Gli altri modelli",
    rest: "I modelli che vengono da BodyParts3D restano sotto CC BY 4.0, con l'attribuzione al Database Center for Life Science. Ogni scheda dell'atlante indica la licenza del proprio modello.",
    listTitle: (n: string) => `Elenco dei ${n} modelli`,
    checksum: "SHA-256",
  },
  en: {
    h1: "Open models from Z-Anatomy",
    lede: (n: string) =>
      `${n} of the atlas's three-dimensional models derive from Z-Anatomy. Download them all here, at full detail, as glTF: you may use, modify and redistribute them under CC BY-SA 4.0.`,
    pack: "Complete package",
    sub: (s: string, r: string) => `ZIP · ${s} MB · revision ${r}`,
    models: "Models", triangles: "Triangles", format: "Format", licence: "Licence",
    download: "Download the models",
    text: "Licence text",
    inside: "The ZIP holds one .glb file per structure, the licence text, a guide, and a list with names, authors and changes. No registration needed.",
    creditTitle: "Authors and source",
    credit: `“Open source atlas of human anatomy” (Z-Anatomy), version 1.0, by <strong>Kousaku Okubo</strong> (BodyParts3D) and <strong>Gauthier Kervyn</strong> (Z-Anatomy): <a href="${SOURCE}">doi:10.5281/zenodo.4953712</a>. Z-Anatomy is based on BodyParts3D, © The Database Center for Life Science. The authors of the sources do not endorse or sponsor Anatomy 3D.`,
    changesTitle: "What we changed",
    changes: [
      "Muscles, nerves, vessels, ligaments and lung lobes: repositioned, warped and in part simplified to fit this atlas's skeleton; some left-side structures are mirrored from the right.",
      "Origin and insertion areas: projected onto the bone surfaces.",
      "Tendons: split from the BodyParts3D muscles along those areas, or reconstructed up to their outline.",
      "Plantar and palmar aponeuroses, thoracolumbar fascia and patellar ligament: reconstructed using the attachment areas as guides.",
    ],
    reuseTitle: "How to reuse them",
    reuse: "Credit the authors, link the licence, say what you changed, and share adaptations under the same licence. You can copy this line:",
    creditLine: "Z-Anatomy (Okubo K., Kervyn G.), doi:10.5281/zenodo.4953712, based on BodyParts3D, © The Database Center for Life Science; modified by Anatomy 3D (anatomia3d.app), CC BY-SA 4.0",
    whyTitle: "Why this licence",
    why: `Z-Anatomy's Zenodo page states CC BY 4.0, the licence file inside the archive CC BY-SA 2.1 Japan, and the project repository CC BY-SA 4.0. We apply <a href="${LICENSE}">CC BY-SA 4.0</a> to everything derived from it, which is compatible with all three.`,
    restTitle: "The other models",
    rest: "Models that come from BodyParts3D remain under CC BY 4.0, credited to the Database Center for Life Science. Every atlas entry states the licence of its own model.",
    listTitle: (n: string) => `List of the ${n} models`,
    checksum: "SHA-256",
  },
} as const;

const dir = path.join(process.cwd(), "public");

export default function OpenModelsView({ lang }: { lang: Lang }) {
  const C = copy[lang];
  const L = t(lang);
  const pack = JSON.parse(fs.readFileSync(path.join(dir, "dl", "open-models.json"), "utf8")) as OpenModels;
  const derived = loadIndex()
    .filter((e) => (JSON.parse(fs.readFileSync(path.join(dir, "data", "s", `${e.fma}.json`), "utf8")) as { shareAlike?: boolean }).shareAlike)
    .map((e) => ({ id: e.fma, name: lang === "it" ? e.it ?? e.en : e.en }))
    .sort((a, b) => a.name.localeCompare(b.name, lang));
  // L'elenco e il pacchetto devono dire la stessa cosa: se no, la build si ferma.
  if (derived.length !== pack.models) {
    throw new Error(`open-models.json dichiara ${pack.models} modelli, le schede share-alike sono ${derived.length}`);
  }
  const n = num(pack.models, lang);
  const size = num(Math.round(pack.bytes / 1_048_576), lang);
  const data = {
    "@context": "https://schema.org",
    "@type": "Dataset",
    name: C.h1,
    description: C.lede(n),
    url: `${SITE}${lpath(lang, "/open-models")}`,
    license: LICENSE,
    isAccessibleForFree: true,
    isBasedOn: SOURCE,
    creator: [{ "@type": "Person", name: "Kousaku Okubo" }, { "@type": "Person", name: "Gauthier Kervyn" }],
    distribution: { "@type": "DataDownload", encodingFormat: "application/zip", contentUrl: `${SITE}/dl/${pack.file}` },
  };

  return (
    <>
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(data).replace(/</g, "\\u003c") }} />
      <header className="topbar">
        <a href={lpath(lang, "/")} style={{ display: "flex", gap: 12, alignItems: "center" }}>
          <img src="/icon-192.png" alt="" width={192} height={192} />
          <div>
            <div className="name">{L.siteName}</div>
            <div className="sub">{L.tagline}</div>
          </div>
        </a>
        <nav className="nav-links">
          <a href={lpath(lang === "it" ? "en" : "it", "/open-models")}>{L.otherLang}</a>
        </nav>
      </header>
      <main className="wrap" style={{ maxWidth: 780 }}>
        <div className="dl">
          <h1>{C.h1}</h1>
          <p className="lede">{C.lede(n)}</p>
          <section className="dl-card primary">
            <div className="dl-head">
              <div>
                <h2>{C.pack}</h2>
                <div className="sub">{C.sub(size, pack.revision)}</div>
              </div>
            </div>
            <div className="dl-facts">
              <div><span className="k">{C.models}</span><span className="v">{n}</span></div>
              <div><span className="k">{C.triangles}</span><span className="v">{num(pack.triangles, lang)}</span></div>
              <div><span className="k">{C.format}</span><span className="v">glTF 2.0 (.glb)</span></div>
              <div><span className="k">{C.licence}</span><span className="v">CC BY-SA 4.0</span></div>
            </div>
            <p>{C.inside}</p>
            <div className="dl-actions">
              <a className="btn" href={`/dl/${pack.file}`} download>↓ {C.download}</a>
              <a className="btn ghost" href={LICENSE} rel="license noopener">{C.text}</a>
            </div>
            <p className="dl-note" style={{ overflowWrap: "anywhere", margin: "14px 0 0", fontSize: 12, color: "var(--faint)" }}>{C.checksum}: {pack.sha256}</p>
          </section>
        </div>
        <article className="legal">
          <section><h2>{C.creditTitle}</h2><p dangerouslySetInnerHTML={{ __html: C.credit }} /></section>
          <section>
            <h2>{C.changesTitle}</h2>
            {C.changes.map((c) => <p key={c}>{c}</p>)}
          </section>
          <section><h2>{C.reuseTitle}</h2><p>{C.reuse}</p><p><strong>{C.creditLine}</strong></p></section>
          <section><h2>{C.whyTitle}</h2><p dangerouslySetInnerHTML={{ __html: C.why }} /></section>
          <section><h2>{C.restTitle}</h2><p>{C.rest}</p></section>
          <details>
            <summary style={{ cursor: "pointer", fontSize: 15, fontWeight: 600, padding: "8px 0" }}>{C.listTitle(n)}</summary>
            <ul style={{ paddingLeft: 18, fontSize: 13.5, lineHeight: 1.7, columns: "280px" }}>
              {derived.map((d) => <li key={d.id}><a href={lpath(lang, `/s/${d.id}`)}>{d.name}</a></li>)}
            </ul>
          </details>
        </article>
        <div className="footer">
          {L.disclaimer}
          <br />
          <span className="foot-links">
            <a href={lpath(lang, "/download")}>{L.navDownload}</a>
            <a href={lpath(lang, "/privacy")}>{L.navPrivacy}</a>
            <a href={lpath(lang, "/terms")}>{L.navTerms}</a>
            <a href="https://www.raiseyouraudience.com" target="_blank" rel="noopener">{lang === "it" ? "Sito web di RYA" : "Website by RYA"}</a>
          </span>
        </div>
      </main>
    </>
  );
}
