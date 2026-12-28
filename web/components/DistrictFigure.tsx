import { DISTRICTS, districtPath, districtsIndexPath, type District } from "@/lib/districts";
import type { Lang } from "@/lib/i18n";

/**
 * Figura umana da cliccare, la stessa delle app: ogni parte porta alla
 * tavola del proprio distretto. Il corpo è visto di fronte, quindi il lato
 * destro del soggetto sta a sinistra di chi guarda.
 */
const PARTS: { id: string; x: number; y: number; w: number; h: number; r: number; a?: number }[] = [
  { id: "head", x: 60, y: 20, w: 30, h: 36, r: 15 },
  { id: "neck", x: 60, y: 44, w: 14, h: 12, r: 3 },
  { id: "thorax", x: 60, y: 73, w: 46, h: 44, r: 11 },
  { id: "abdomen", x: 60, y: 109, w: 40, h: 26, r: 6 },
  { id: "pelvis", x: 60, y: 133, w: 46, h: 20, r: 8 },
  { id: "upperLimb.R", x: 23, y: 104, w: 14, h: 104, r: 7, a: 7 },
  { id: "upperLimb.L", x: 97, y: 104, w: 14, h: 104, r: 7, a: -7 },
  { id: "lowerLimb.R", x: 48, y: 196, w: 19, h: 104, r: 9 },
  { id: "lowerLimb.L", x: 72, y: 196, w: 19, h: 104, r: 9 },
];

export default function DistrictFigure({
  lang,
  current,
  height = 260,
}: {
  lang: Lang;
  current?: District;
  height?: number;
}) {
  const byId = new Map(DISTRICTS.map((d) => [d.id, d]));
  const lit = (id: string) =>
    !!current && (current.id === id || current.parts.includes(id));
  const trunk = byId.get("trunk")!;
  return (
    <div className="district-figure">
      <svg viewBox="0 0 120 250" height={height} role="list" aria-label={lang === "en" ? "Body regions" : "Distretti del corpo"}>
        {PARTS.map((p) => {
          const d = byId.get(p.id)!;
          return (
            <a key={p.id} href={districtPath(lang, d)} role="listitem" aria-label={d.name[lang]}
               className={lit(p.id) ? "on" : undefined}
               aria-current={current?.id === p.id ? "page" : undefined}>
              <title>{d.name[lang]}</title>
              <rect
                x={p.x - p.w / 2} y={p.y - p.h / 2} width={p.w} height={p.h} rx={p.r}
                transform={p.a ? `rotate(${p.a} ${p.x} ${p.y})` : undefined}
              />
            </a>
          );
        })}
        <text x="14" y="170" textAnchor="middle">{lang === "en" ? "R" : "dx"}</text>
        <text x="106" y="170" textAnchor="middle">{lang === "en" ? "L" : "sx"}</text>
      </svg>
      <div className="district-chips">
        <a className={`chip${!current ? " on" : ""}`} href={districtsIndexPath(lang)}>
          {lang === "en" ? "All regions" : "Tutti i distretti"}
        </a>
        <a className={`chip${current?.id === "trunk" ? " on" : ""}`} href={districtPath(lang, trunk)}>
          {trunk.name[lang]}
        </a>
      </div>
    </div>
  );
}
