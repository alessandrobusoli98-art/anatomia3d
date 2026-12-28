import type { Metadata } from "next";
import OpenModelsView from "@/components/OpenModelsView";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Modelli 3D liberi da Z-Anatomy · Anatomia 3D" },
  description: "Scarica in glTF i modelli anatomici derivati da Z-Anatomy, con licenza CC BY-SA 4.0: muscoli, nervi, vasi, legamenti e tendini.",
  alternates: {
    canonical: `${SITE}/open-models`,
    languages: { it: `${SITE}/open-models`, en: `${SITE}/en/open-models`, "x-default": `${SITE}/en/open-models` },
  },
};

export default function Page() {
  return <OpenModelsView lang="it" />;
}
