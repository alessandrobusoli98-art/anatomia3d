"use client";

import { useEffect, useRef, useState } from "react";
import { t, path, type Lang } from "@/lib/i18n";

type Hit = { fma: string; name: string; sub: string; color: string };

/** Ricerca con risultati immediati: il campo è l'ingresso principale al sito. */
export default function Search({ autoFocus = false, lang = "it" }: { autoFocus?: boolean; lang?: Lang }) {
  const L = t(lang);
  const [q, setQ] = useState("");
  const [hits, setHits] = useState<Hit[]>([]);
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (q.trim().length < 2) { setHits([]); return; }
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      try {
        const r = await fetch(`/api/search?q=${encodeURIComponent(q)}&limit=12&lang=${lang}`, { signal: controller.signal });
        const json = await r.json();
        setHits(json.results ?? []);
        setOpen(true);
      } catch { /* richiesta annullata */ }
    }, 110);
    return () => { clearTimeout(timer); controller.abort(); };
  }, [q, lang]);

  useEffect(() => {
    function onClick(e: MouseEvent) {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false);
    }
    document.addEventListener("mousedown", onClick);
    return () => document.removeEventListener("mousedown", onClick);
  }, []);

  return (
    <div className="search" ref={box}>
      <input
        value={q}
        autoFocus={autoFocus}
        placeholder={L.searchPlaceholder}
        onChange={(e) => setQ(e.target.value)}
        onFocus={() => hits.length && setOpen(true)}
        aria-label={L.searchLabel}
      />
      {open && hits.length > 0 && (
        <div className="results">
          {hits.map((h) => (
            <a key={h.fma} href={path(lang, `/s/${h.fma}`)}>
              <div className="r-name">
                <span className="dot" style={{ background: h.color }} />
                {h.name}
              </div>
              <div className="r-meta">{h.sub}</div>
            </a>
          ))}
        </div>
      )}
    </div>
  );
}
