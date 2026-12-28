import DistrictFigure from "@/components/DistrictFigure";
import DistrictViewer from "@/components/DistrictViewer";
import { districtLayers, districtPath, districtsIndexPath, LAYER_NAMES, type District } from "@/lib/districts";
import { t, path as lpath, type Lang } from "@/lib/i18n";

const copy = {
  it: {
    title: "Distretti",
    lede: "Scegli una parte del corpo: la vedi isolata e di fronte, come in una tavola, e accendi gli strati che ti servono — ossa, muscoli, vasi, nervi, organi.",
    pick: "Tocca una parte della figura.",
    hint: "Trascina per ruotare, pizzica o usa la rotella per lo zoom. Un clic su una struttura ne mostra il nome.",
    noNerves: "BodyParts3D non contiene i nervi periferici degli arti: lo strato Nervi compare solo dove il dataset li ha.",
  },
  en: {
    title: "Body regions",
    lede: "Pick a part of the body: you see it isolated and from the front, like a plate, and switch on the layers you need — bones, muscles, vessels, nerves, organs.",
    pick: "Tap a part of the figure.",
    hint: "Drag to rotate, pinch or scroll to zoom. Click a structure to see its name.",
    noNerves: "BodyParts3D has no peripheral nerves of the limbs: the Nerves layer appears only where the dataset has them.",
  },
} as const;

export default function DistrictView({ lang, district }: { lang: Lang; district?: District }) {
  const L = t(lang);
  const C = copy[lang];
  const other: Lang = lang === "it" ? "en" : "it";
  const otherHref = district ? districtPath(other, district) : districtsIndexPath(other);
  const limb = district?.id.includes("Limb");
  return (
    <>
      <header className="topbar">
        <a href={lpath(lang, "/")} style={{ display: "flex", gap: 12, alignItems: "center" }}>
          <img src="/icon-192.png" alt="" width={192} height={192} />
          <div>
            <div className="name">{L.siteName}</div>
            <div className="sub">{L.tagline}</div>
          </div>
        </a>
        <nav className="nav-links">
          <a href={otherHref}>{L.otherLang}</a>
        </nav>
      </header>

      <main className="wrap district-page">
        <aside className="district-side">
          <h1>{district ? district.name[lang] : C.title}</h1>
          <p className="lede">{C.lede}</p>
          <DistrictFigure lang={lang} current={district} />
          {limb && <p className="district-note">{C.noNerves}</p>}
          <p className="district-note">
            {lang === "it" ? "Modelli: " : "Models: "}BodyParts3D, © DBCLS, CC BY 4.0;{" "}
            <a href={lpath(lang, "/open-models")}>Z-Anatomy (Okubo K., Kervyn G.), {lang === "it" ? "modificati" : "modified"}, CC BY-SA 4.0</a>.
          </p>
        </aside>
        <section className="district-stage">
          {district ? (
            <>
              <DistrictViewer
                key={district.id}
                layers={districtLayers(district)}
                layerNames={LAYER_NAMES[lang]}
                initial={["ossa", "muscoli"]}
                lang={lang}
              />
              <p className="district-hint">{C.hint}</p>
            </>
          ) : (
            <div className="district-empty">{C.pick}</div>
          )}
        </section>
      </main>
    </>
  );
}
