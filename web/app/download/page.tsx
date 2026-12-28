import type { Metadata } from "next";
import DownloadView from "@/components/DownloadView";
import { SITE } from "@/lib/seo";
import { loadCatalog, megabytes } from "@/lib/releases";

export function generateMetadata(): Metadata {
  const c = loadCatalog();
  const size = c.macApp ? megabytes(c.macApp.bytes) : "";
  return {
    title: { absolute: "Scarica Anatomia 3D · app per Mac" },
    description: `Anatomy 3D Pro per Mac, ${size}: atlante anatomico 3D offline con ${c.datasets[0].structureCount} strutture selezionabili. Gratuito, senza account.`,
    alternates: {
      canonical: `${SITE}/download`,
      languages: { it: `${SITE}/download`, en: `${SITE}/en/download`, "x-default": `${SITE}/en/download` },
    },
  };
}

export default function Page() {
  return <DownloadView lang="it" />;
}
