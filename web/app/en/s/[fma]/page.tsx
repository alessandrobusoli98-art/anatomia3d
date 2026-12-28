import type { Metadata } from "next";
import StructureView from "@/components/StructureView";
import { buildMetadata, structuredData, StructuredDataScript } from "@/lib/seo";
import { loadIndex, loadCard } from "@/lib/data";

type Params = { params: Promise<{ fma: string }> };

// Ogni struttura è pre-renderizzata: un id fuori elenco risponde 404 senza
// eseguire la pagina sul server.
export const dynamicParams = false;

export async function generateStaticParams() {
  return loadIndex().map((e) => ({ fma: e.fma }));
}

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  const { fma } = await params;
  return buildMetadata(fma, "en");
}

export default async function Page({ params }: Params) {
  const { fma } = await params;
  const card = loadCard(fma);
  return (
    <>
      {card && <StructuredDataScript data={structuredData(card, "en")} />}
      <StructureView fma={fma} lang="en" />
    </>
  );
}
