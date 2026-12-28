import { NextRequest, NextResponse } from "next/server";
import { search, loadSystems, displayName } from "@/lib/data";

function hex(c: number[]): string {
  const v = c.map((x) => Math.round(Math.max(0, Math.min(1, x)) * 255).toString(16).padStart(2, "0"));
  return `#${v.join("")}`;
}

/** Una ricerca dura millisecondi: un tetto basso ferma le richieste abusive. */
export const maxDuration = 10;

/** Ricerca pubblica: usata dal sito e dagli assistenti AI. */
export async function GET(request: NextRequest) {
  const q = (request.nextUrl.searchParams.get("q") ?? "").slice(0, 200);
  const requested = parseInt(request.nextUrl.searchParams.get("limit") ?? "", 10);
  const limit = requested > 0 ? Math.min(requested, 50) : 20;
  const lang = request.nextUrl.searchParams.get("lang") === "en" ? "en" : "it";
  const systems = new Map(loadSystems().map((s) => [s.key, s]));
  const results = search(q, limit).map((e) => {
    const system = systems.get(e.sys) as unknown as { name: string; nameEN?: string; color: number[] } | undefined;
    const systemName = lang === "en" ? system?.nameEN ?? system?.name : system?.name;
    return {
      fma: e.fma,
      name: lang === "en" ? e.en : displayName(e),
      it: e.it,
      la: e.la,
      en: e.en,
      system: systemName ?? "—",
      color: system ? hex(system.color) : "#888",
      sub: [systemName, lang === "en" ? e.la : e.it ? e.en : null].filter(Boolean).join(" · "),
      url: lang === "en" ? `/en/s/${e.fma}` : `/s/${e.fma}`,
    };
  });
  // I dati cambiano solo con un deploy, che svuota la cache della CDN.
  return NextResponse.json(
    { query: q, count: results.length, results },
    { headers: { "Cache-Control": "public, max-age=300, s-maxage=86400, stale-while-revalidate=604800" } }
  );
}
