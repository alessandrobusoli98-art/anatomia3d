import type { MetadataRoute } from "next";
import { loadIndex } from "@/lib/data";
import { SITE } from "@/lib/seo";
import { DISTRICTS, districtPath, districtsIndexPath } from "@/lib/districts";

/**
 * Mappa del sito nelle due lingue, con i rimandi incrociati: i motori
 * capiscono che /s/FMA… e /en/s/FMA… sono la stessa pagina in lingue diverse.
 */
export default function sitemap(): MetadataRoute.Sitemap {
  const now = new Date();
  const entries: MetadataRoute.Sitemap = [
    {
      url: SITE,
      lastModified: now,
      changeFrequency: "monthly",
      priority: 1,
      alternates: { languages: { it: SITE, en: `${SITE}/en` } },
    },
    {
      url: `${SITE}/en`,
      lastModified: now,
      changeFrequency: "monthly",
      priority: 1,
      alternates: { languages: { it: SITE, en: `${SITE}/en` } },
    },
  ];

  // Pagine di servizio, nelle due lingue: la pagina di download conta per la
  // ricerca ("app anatomia 3D mac"), privacy e termini servono alle directory.
  const pages: { path: string; priority: number; freq: "monthly" | "yearly" }[] = [
    { path: "/download", priority: 0.9, freq: "monthly" },
    { path: "/open-models", priority: 0.6, freq: "monthly" },
    { path: "/privacy", priority: 0.3, freq: "yearly" },
    { path: "/terms", priority: 0.3, freq: "yearly" },
  ];
  for (const p of pages) {
    const languages = { it: `${SITE}${p.path}`, en: `${SITE}/en${p.path}` };
    for (const url of [languages.it, languages.en]) {
      entries.push({
        url,
        lastModified: now,
        changeFrequency: p.freq,
        priority: p.priority,
        alternates: { languages },
      });
    }
  }

  // Tavole per distretto: l'indirizzo cambia lingua anche nel percorso.
  for (const d of [undefined, ...DISTRICTS]) {
    const languages = {
      it: `${SITE}${d ? districtPath("it", d) : districtsIndexPath("it")}`,
      en: `${SITE}${d ? districtPath("en", d) : districtsIndexPath("en")}`,
    };
    for (const url of [languages.it, languages.en]) {
      entries.push({ url, lastModified: now, changeFrequency: "monthly", priority: 0.8, alternates: { languages } });
    }
  }

  for (const e of loadIndex()) {
    const languages = { it: `${SITE}/s/${e.fma}`, en: `${SITE}/en/s/${e.fma}` };
    const priority = e.c === 1 ? 0.8 : 0.5;
    entries.push({ url: languages.it, lastModified: now, changeFrequency: "yearly", priority, alternates: { languages } });
    entries.push({ url: languages.en, lastModified: now, changeFrequency: "yearly", priority, alternates: { languages } });
  }
  return entries;
}
