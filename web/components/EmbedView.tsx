import { modelUrl } from "@/lib/models";
import { notFound } from "next/navigation";
import LazyViewer from "@/components/LazyViewer";
import { loadCard, loadSystems, localized } from "@/lib/data";
import { t, path, type Lang } from "@/lib/i18n";

/**
 * Pannello essenziale, pensato per essere incorporato: è questo che gli
 * assistenti AI mostrano in linea quando qualcuno chiede di una struttura.
 */
export default function EmbedView({ fma, lang }: { fma: string; lang: Lang }) {
  const card = loadCard(fma);
  if (!card) notFound();
  const L = t(lang);
  const c = localized(card, lang);
  const system = loadSystems().find((s) => s.key === card.systemKey);

  return (
    <div className="embed">
      <div className="stage">
        <LazyViewer
          fma={card.fma}
          preview={`/preview/${card.fma}.jpg`}
          alt={c.name}
          src={modelUrl(`${card.fma}.glb`)}
          contextSrc={modelUrl("context/scheletro.glb")}
          compact
          lang={lang}
          color={card.color ? [card.color[0], card.color[1], card.color[2]]
                : system ? [system.color[0], system.color[1], system.color[2]] : undefined}
        />
      </div>
      <div className="bar">
        <div>
          <div className="nm">{c.name}</div>
          <div className="mt">
            {c.la ? `${c.la} · ` : ""}{c.system} · {card.fma}
            {" · "}
            <a href={card.shareAlike ? path(lang, "/open-models") : "https://creativecommons.org/licenses/by/4.0/"}
               target="_blank" rel="noopener">
              {card.shareAlike ? "Z-Anatomy, BodyParts3D · CC BY-SA 4.0" : "BodyParts3D · CC BY 4.0"}
            </a>
          </div>
        </div>
        <a className="open" href={path(lang, `/s/${card.fma}`)} target="_blank" rel="noopener">
          {L.fullCard}
        </a>
      </div>
    </div>
  );
}
