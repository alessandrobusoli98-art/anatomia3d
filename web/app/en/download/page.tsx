import type { Metadata } from "next";
import DownloadView from "@/components/DownloadView";
import { SITE } from "@/lib/seo";
import { loadCatalog, megabytes } from "@/lib/releases";

export function generateMetadata(): Metadata {
  const c = loadCatalog();
  const size = c.macApp ? megabytes(c.macApp.bytes) : "";
  return {
    title: { absolute: "Download Anatomy 3D · Mac app" },
    description: `Anatomy 3D Pro for Mac, ${size}: offline 3D anatomy atlas with ${c.datasets[0].structureCount} selectable structures. Free, no account.`,
    alternates: {
      canonical: `${SITE}/en/download`,
      languages: { it: `${SITE}/download`, en: `${SITE}/en/download`, "x-default": `${SITE}/en/download` },
    },
  };
}

export default function Page() {
  return <DownloadView lang="en" />;
}
