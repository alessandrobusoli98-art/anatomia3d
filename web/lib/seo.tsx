import type { Metadata } from "next";
import { loadCard, localized, type Card } from "@/lib/data";
import type { Lang } from "@/lib/i18n";

export const SITE = (process.env.NEXT_PUBLIC_SITE_URL ?? "https://anatomia3d.app").replace(/\/$/, "");

function pagePath(lang: Lang, fma: string) {
  return lang === "en" ? `/en/s/${fma}` : `/s/${fma}`;
}

/**
 * Metadati di una pagina struttura. Il collegamento `alternates.languages`
 * dice ai motori che le due versioni sono la stessa pagina in lingue diverse:
 * senza, verrebbero trattate come contenuto duplicato.
 */
export function buildMetadata(fma: string, lang: Lang): Metadata {
  const card = loadCard(fma);
  if (!card) return { title: lang === "en" ? "Structure not found" : "Struttura non trovata" };
  const c = localized(card, lang);
  const description =
    c.description ??
    (lang === "en"
      ? `${c.name}${c.la ? ` (${c.la})` : ""}: anatomical structure of the ${c.system.toLowerCase()}, explorable in 3D. FMA identifier ${card.fma}.`
      : `${c.name}${c.la ? ` (${c.la})` : ""}: struttura anatomica del sistema ${c.system.toLowerCase()}, esplorabile in 3D. Identificativo FMA ${card.fma}.`);
  const title = lang === "en" ? `${c.name} — 3D model` : `${c.name} — modello 3D`;

  return {
    // Titolo assoluto: ogni lingua porta il proprio nome del sito.
    title: { absolute: lang === "en" ? `${c.name} · Anatomy 3D` : `${c.name} · Anatomia 3D` },
    description,
    alternates: {
      canonical: `${SITE}${pagePath(lang, card.fma)}`,
      languages: {
        it: `${SITE}/s/${card.fma}`,
        en: `${SITE}/en/s/${card.fma}`,
        "x-default": `${SITE}/en/s/${card.fma}`,
      },
    },
    openGraph: {
      title,
      description,
      url: `${SITE}${pagePath(lang, card.fma)}`,
      type: "article",
      locale: lang === "en" ? "en_GB" : "it_IT",
      images: [{ url: `${SITE}/preview/${card.fma}.jpg`, width: 640, height: 480, alt: c.name }],
    },
    twitter: {
      card: "summary_large_image",
      title,
      description,
      images: [`${SITE}/preview/${card.fma}.jpg`],
    },
  };
}

/** Dati strutturati: così i motori e gli assistenti sanno di cosa parla la pagina. */
export function structuredData(card: Card, lang: Lang) {
  const c = localized(card, lang);
  return {
    "@context": "https://schema.org",
    "@type": "AnatomicalStructure",
    inLanguage: lang,
    name: c.name,
    alternateName: [c.la, c.other, ...card.synonyms].filter(Boolean),
    description: c.description ?? undefined,
    // Solo le strutture del dataset di base hanno un identificativo FMA.
    // Le porzioni tendinee e le impronte di inserzione hanno un identificativo
    // nostro, e dichiararlo come FMA sarebbe falso.
    identifier: {
      "@type": "PropertyValue",
      propertyID: /^FMA\d+$/.test(card.fma) ? "FMA" : "anatomia3d",
      value: card.fma,
    },
    url: `${SITE}${pagePath(lang, card.fma)}`,
    image: `${SITE}/preview/${card.fma}.jpg`,
    associatedPathophysiology: c.clinical ?? undefined,
    partOfSystem: c.system,
    subStructure: card.related.slice(0, 8).map((r) => ({ "@type": "AnatomicalStructure", name: r.name })),
    potentialAction: {
      "@type": "ViewAction",
      name: lang === "en" ? "Explore in 3D" : "Esplora in 3D",
      target: `${SITE}/embed/${card.fma}`,
    },
  };
}

export function StructuredDataScript({ data }: { data: unknown }) {
  return (
    <script
      type="application/ld+json"
      // «<» escapato: un nome importato che contenesse «</script>» chiuderebbe
      // il blocco e il resto verrebbe eseguito come HTML.
      dangerouslySetInnerHTML={{ __html: JSON.stringify(data).replace(/</g, "\\u003c") }}
    />
  );
}
