import type { Metadata } from "next";
import { notFound } from "next/navigation";
import DistrictView from "@/components/DistrictView";
import { DISTRICTS, districtBySlug } from "@/lib/districts";
import { SITE } from "@/lib/seo";

export const dynamicParams = false;

export function generateStaticParams() {
  return DISTRICTS.map((d) => ({ slug: d.slug.en }));
}

export async function generateMetadata({ params }: { params: Promise<{ slug: string }> }): Promise<Metadata> {
  const d = districtBySlug("en", (await params).slug);
  if (!d) return {};
  return {
    title: { absolute: `${d.name.en} in 3D · interactive anatomy plate` },
    description: `${d.name.en} isolated in 3D, seen from the front like a plate: bones, muscles, vessels, nerves and organs to switch on layer by layer.`,
    alternates: {
      canonical: `${SITE}/en/districts/${d.slug.en}`,
      languages: { it: `${SITE}/distretti/${d.slug.it}`, en: `${SITE}/en/districts/${d.slug.en}`,
                   "x-default": `${SITE}/en/districts/${d.slug.en}` },
    },
  };
}

export default async function Page({ params }: { params: Promise<{ slug: string }> }) {
  const d = districtBySlug("en", (await params).slug);
  if (!d) notFound();
  return <DistrictView lang="en" district={d} />;
}
