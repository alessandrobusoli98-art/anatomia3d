import type { Metadata } from "next";
import OpenModelsView from "@/components/OpenModelsView";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Open 3D models from Z-Anatomy · Anatomy 3D" },
  description: "Download the anatomical models derived from Z-Anatomy as glTF, under CC BY-SA 4.0: muscles, nerves, vessels, ligaments and tendons.",
  alternates: {
    canonical: `${SITE}/en/open-models`,
    languages: { it: `${SITE}/open-models`, en: `${SITE}/en/open-models`, "x-default": `${SITE}/en/open-models` },
  },
};

export default function Page() {
  return <OpenModelsView lang="en" />;
}
