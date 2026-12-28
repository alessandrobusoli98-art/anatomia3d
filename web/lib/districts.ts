import { existsSync } from "node:fs";
import { join } from "node:path";
import { modelUrl } from "@/lib/models";
import type { Lang } from "@/lib/i18n";

/**
 * Distretti del corpo come nelle tavole: una parte isolata, vista di fronte,
 * con gli strati da accendere uno per uno. Le stesse scelte della figura
 * nelle app; i modelli li scrive `Scripts/export-districts.sh`.
 */
export type LayerKey = "ossa" | "muscoli" | "vasi" | "nervi" | "organi";

export type District = {
  /** Identificativo dei file e delle app (upperLimb.R …). */
  id: string;
  slug: { it: string; en: string };
  name: { it: string; en: string };
  /** Cartelle dei modelli: il tronco riunisce torace, addome e pelvi. */
  parts: string[];
};

export const DISTRICTS: District[] = [
  { id: "head", slug: { it: "testa", en: "head" }, name: { it: "Testa", en: "Head" }, parts: ["head"] },
  { id: "neck", slug: { it: "collo", en: "neck" }, name: { it: "Collo", en: "Neck" }, parts: ["neck"] },
  {
    id: "trunk", slug: { it: "tronco", en: "trunk" }, name: { it: "Tronco", en: "Trunk" },
    parts: ["thorax", "abdomen", "pelvis"],
  },
  { id: "thorax", slug: { it: "torace", en: "thorax" }, name: { it: "Torace", en: "Thorax" }, parts: ["thorax"] },
  { id: "abdomen", slug: { it: "addome", en: "abdomen" }, name: { it: "Addome", en: "Abdomen" }, parts: ["abdomen"] },
  { id: "pelvis", slug: { it: "pelvi", en: "pelvis" }, name: { it: "Pelvi", en: "Pelvis" }, parts: ["pelvis"] },
  {
    id: "upperLimb.R", slug: { it: "arto-superiore-destro", en: "right-upper-limb" },
    name: { it: "Arto superiore destro", en: "Right upper limb" }, parts: ["upperLimb.R"],
  },
  {
    id: "upperLimb.L", slug: { it: "arto-superiore-sinistro", en: "left-upper-limb" },
    name: { it: "Arto superiore sinistro", en: "Left upper limb" }, parts: ["upperLimb.L"],
  },
  {
    id: "lowerLimb.R", slug: { it: "arto-inferiore-destro", en: "right-lower-limb" },
    name: { it: "Arto inferiore destro", en: "Right lower limb" }, parts: ["lowerLimb.R"],
  },
  {
    id: "lowerLimb.L", slug: { it: "arto-inferiore-sinistro", en: "left-lower-limb" },
    name: { it: "Arto inferiore sinistro", en: "Left lower limb" }, parts: ["lowerLimb.L"],
  },
];

export const LAYER_ORDER: LayerKey[] = ["ossa", "muscoli", "vasi", "nervi", "organi"];

export const LAYER_NAMES: Record<Lang, Record<LayerKey, string>> = {
  it: { ossa: "Ossa", muscoli: "Muscoli", vasi: "Vasi", nervi: "Nervi", organi: "Organi" },
  en: { ossa: "Bones", muscoli: "Muscles", vasi: "Vessels", nervi: "Nerves", organi: "Organs" },
};

export type DistrictLayer = { key: LayerKey; urls: string[] };

/** Strati che esistono davvero per il distretto, con gli indirizzi versionati. */
export function districtLayers(d: District): DistrictLayer[] {
  const root = join(process.cwd(), "public", "models", "districts");
  const out: DistrictLayer[] = [];
  for (const key of LAYER_ORDER) {
    const urls = d.parts
      .filter((p) => existsSync(join(root, p, `${key}.glb`)))
      .map((p) => modelUrl(`districts/${p}/${key}.glb`));
    if (urls.length) out.push({ key, urls });
  }
  return out;
}

export function districtBySlug(lang: Lang, slug: string): District | undefined {
  return DISTRICTS.find((d) => d.slug[lang] === slug);
}

export function districtPath(lang: Lang, d: District): string {
  return lang === "en" ? `/en/districts/${d.slug.en}` : `/distretti/${d.slug.it}`;
}

export function districtsIndexPath(lang: Lang): string {
  return lang === "en" ? "/en/districts" : "/distretti";
}
