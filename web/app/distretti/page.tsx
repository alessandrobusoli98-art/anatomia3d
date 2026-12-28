import type { Metadata } from "next";
import DistrictView from "@/components/DistrictView";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Distretti del corpo in 3D · Anatomia 3D" },
  description: "Testa, collo, tronco e arti isolati in 3D come nelle tavole anatomiche, con ossa, muscoli, vasi, nervi e organi da accendere strato per strato.",
  alternates: {
    canonical: `${SITE}/distretti`,
    languages: { it: `${SITE}/distretti`, en: `${SITE}/en/districts`, "x-default": `${SITE}/en/districts` },
  },
};

export default function Page() {
  return <DistrictView lang="it" />;
}
