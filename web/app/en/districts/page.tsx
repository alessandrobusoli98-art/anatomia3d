import type { Metadata } from "next";
import DistrictView from "@/components/DistrictView";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Body regions in 3D · Anatomy 3D" },
  description: "Head, neck, trunk and limbs isolated in 3D like anatomy plates, with bones, muscles, vessels, nerves and organs to switch on layer by layer.",
  alternates: {
    canonical: `${SITE}/en/districts`,
    languages: { it: `${SITE}/distretti`, en: `${SITE}/en/districts`, "x-default": `${SITE}/en/districts` },
  },
};

export default function Page() {
  return <DistrictView lang="en" />;
}
