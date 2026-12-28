import EmbedView from "@/components/EmbedView";
import type { Metadata } from "next";
import { loadCard, localized } from "@/lib/data";

type Params = { params: Promise<{ fma: string }> };

// Nessuna pagina in fase di build: ognuna si genera alla prima visita e da lì
// resta statica. Prima ogni apertura del pannello eseguiva la pagina sul server.
export async function generateStaticParams() {
  return [];
}

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  const { fma } = await params;
  const card = loadCard(fma);
  const name = card ? localized(card, "it").name : "Pannello 3D";
  return { title: `${name} — pannello 3D`, robots: { index: false } };
}

export default async function Page({ params }: Params) {
  const { fma } = await params;
  return <EmbedView fma={fma} lang="it" />;
}
