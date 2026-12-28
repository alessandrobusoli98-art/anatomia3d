import type { Metadata } from "next";
import { notFound } from "next/navigation";
import DistrictView from "@/components/DistrictView";
import { DISTRICTS, districtBySlug } from "@/lib/districts";
import { SITE } from "@/lib/seo";

export const dynamicParams = false;

export function generateStaticParams() {
  return DISTRICTS.map((d) => ({ slug: d.slug.it }));
}

export async function generateMetadata({ params }: { params: Promise<{ slug: string }> }): Promise<Metadata> {
  const d = districtBySlug("it", (await params).slug);
  if (!d) return {};
  return {
    title: { absolute: `${d.name.it} in 3D · tavola anatomica interattiva` },
    description: `${d.name.it} isolato in 3D, visto di fronte come in una tavola: ossa, muscoli, vasi, nervi e organi da accendere strato per strato.`,
    alternates: {
      canonical: `${SITE}/distretti/${d.slug.it}`,
      languages: { it: `${SITE}/distretti/${d.slug.it}`, en: `${SITE}/en/districts/${d.slug.en}`,
                   "x-default": `${SITE}/en/districts/${d.slug.en}` },
    },
  };
}

export default async function Page({ params }: { params: Promise<{ slug: string }> }) {
  const d = districtBySlug("it", (await params).slug);
  if (!d) notFound();
  return <DistrictView lang="it" district={d} />;
}
