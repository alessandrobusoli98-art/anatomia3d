"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import dynamic from "next/dynamic";
import { t, num, path, type Lang } from "@/lib/i18n";
import Search from "@/components/Search";
import LogoIntro from "@/components/LogoIntro";
import type { SystemInfo, IndexEntry } from "@/lib/data";

// Il palcoscenico 3D arriva solo nel browser: niente WebGL in fase di build.
const BodyStage = dynamic(() => import("@/components/BodyStage"), { ssr: false });
import type { StageUrls } from "@/components/BodyStage";

type Meta = { structures: number; attribution: string; dataset: string; license: string };

export default function LandingView({
  lang, meta, systems, featured, stage,
}: { lang: Lang; meta: Meta; systems: SystemInfo[]; featured: IndexEntry[]; stage: StageUrls }) {
  const L = t(lang);
  const C = L.landing;

  const scrollyRef = useRef<HTMLDivElement>(null);
  const progressRef = useRef(0);
  const [stageReady, setStageReady] = useState(false);
  const [act, setAct] = useState(0);
  const onStageReady = useCallback(() => setStageReady(true), []);

  // Avanzamento dello scorrimento dentro la sequenza, da 0 a 1. Lo legge il
  // palcoscenico a ogni fotogramma, quindi vive in un ref: aggiornare uno
  // stato React sessanta volte al secondo ridisegnerebbe tutta la pagina.
  useEffect(() => {
    const node = scrollyRef.current;
    if (!node) return;
    let frame = 0;
    const update = () => {
      frame = 0;
      const rect = node.getBoundingClientRect();
      const span = rect.height - window.innerHeight;
      const p = span > 0 ? Math.min(1, Math.max(0, -rect.top / span)) : 0;
      // Posizione espressa in «atti»: vale 0 quando la prima scheda è al
      // centro dello schermo, 1 quando ci arriva la seconda, 2 alla terza.
      // La scena legge lo stesso numero del testo, quindi i due non
      // possono sfasarsi come succedeva con due curve regolate a mano.
      const acts = C.acts.length;
      const sections = acts + 2; // apertura + atti + coda
      const actPos = p * (sections - 1) - 1;
      progressRef.current = actPos;
      setAct(Math.min(acts - 1, Math.max(0, Math.round(actPos))));
    };
    const onScroll = () => { if (!frame) frame = requestAnimationFrame(update); };
    update();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      if (frame) cancelAnimationFrame(frame);
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
    };
  }, [C.acts.length]);

  // Comparsa allo scorrimento, in CSS (globals.css, «.reveal»): prima la
  // faceva una libreria da 41 KB compressi per un'opacità e una traslazione.
  // Gli elementi già a schermo restano visibili subito.
  useEffect(() => {
    const root = document.documentElement;
    const items = [...document.querySelectorAll<HTMLElement>(".reveal")];
    const io = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (!e.isIntersecting) continue;
          const el = e.target as HTMLElement;
          el.classList.add("in");
          el.addEventListener("transitionend", () => el.classList.remove("reveal", "in"), { once: true });
          io.unobserve(el);
        }
      },
      { rootMargin: "0px 0px -8% 0px" }
    );
    for (const el of items) {
      const r = el.getBoundingClientRect();
      if (r.top < window.innerHeight && r.bottom > 0) el.classList.remove("reveal");
      else io.observe(el);
    }
    root.classList.add("reveal-ready");
    return () => {
      io.disconnect();
      root.classList.remove("reveal-ready");
    };
  }, []);

  return (
    <>
      <LogoIntro />

      <header className="topbar landing-bar">
        <a href={path(lang, "/")} className="brand">
          <img src="/icon-192.png" alt="" width={192} height={192} />
          <div>
            <div className="name">{L.siteName}</div>
            <div className="sub">{num(meta.structures, lang)} {L.structures}</div>
          </div>
        </a>
        <nav className="bar-actions">
          <a className="chip" href={lang === "en" ? "/en/districts" : "/distretti"}>{L.navDistricts}</a>
          <a className="btn btn-sm" href={path(lang, "/download")}>↓ {C.downloadMac}</a>
          <a className="chip" href={lang === "en" ? "/" : "/en"}>{L.otherLang}</a>
        </nav>
      </header>

      {/* Sequenza: una scena fissa, il testo che le scorre accanto. */}
      <div className="scrolly" ref={scrollyRef}>
        <div className="scrolly-stage">
          <BodyStage progressRef={progressRef} urls={stage} onReady={onStageReady} />
          <div className={`stage-veil${stageReady ? " gone" : ""}`} />
        </div>

        <section className="act act-hero">
          <div className="act-inner rise">
            <span className="kicker">{C.kicker}</span>
            <h1>{L.heroTitle}</h1>
            <p className="lede">{num(meta.structures, lang)} {L.heroText}</p>
            <div className="hero-actions">
              <a className="btn" href="#atlante">{C.enterAtlas}</a>
              <a className="btn ghost" href={lang === "en" ? "/en/districts" : "/distretti"}>{L.navDistricts}</a>
              <a className="btn ghost" href={path(lang, "/download")}>{C.downloadMac}</a>
            </div>
          </div>
          <div className="scroll-cue" aria-hidden="true">
            <span>{C.scrollCue}</span>
            <i />
          </div>
        </section>

        {C.acts.map((a, i) => (
          <section className="act" key={a.step}>
            <div className={`act-card${act === i ? " live" : ""}`}>
              <span className="act-step">{a.step}</span>
              <h2>{a.title}</h2>
              <p>{a.body}</p>
              <div className="act-stat">
                <strong>{a.stat}</strong>
                <span>{a.statLabel}</span>
              </div>
            </div>
          </section>
        ))}

        {/* Coda: senza, l'ultima scheda non arriverebbe mai al centro dello
            schermo mentre la scena è ancora agganciata, e il testo resterebbe
            sfasato rispetto a ciò che il corpo sta facendo. */}
        <section className="act act-tail" aria-hidden="true" />
      </div>

      {/* Fuori dalla scena fissa: dentro, il riquadro finiva sopra il corpo. */}
      <section className="figures-band">
        <div className="figures">
          {C.figures.map((f) => (
            <div className="figure reveal" key={f.label}>
              <strong>{f.value}</strong>
              <span>{f.label}</span>
            </div>
          ))}
        </div>
      </section>

      {/* Da qui in giù l'atlante vero e proprio. */}
      <main className="wrap" id="atlante">
        <section className="enter reveal">
          <h2>{C.closingTitle}</h2>
          <p>{C.closingBody}</p>
          <Search lang={lang} />
        </section>

        <h3 className="section-title reveal">{L.systems}</h3>
        <div className="grid">
          {systems.map((s, i) => (
            <a
              key={s.key}
              className="tile reveal"
              href={`${path(lang, "/")}#${s.key}`}
              style={{ "--d": `${Math.min(i, 8) * 0.03}s` } as React.CSSProperties}
            >
              <div className="t-name">
                <span className="dot" style={{ background: `rgb(${s.color.map((c) => Math.round(c * 255)).join(",")})` }} />
                {lang === "en" ? s.nameEN ?? s.name : s.name}
              </div>
              <div className="t-meta">{num(s.count, lang)} {L.structures}</div>
            </a>
          ))}
        </div>

        <h3 className="section-title reveal">{L.featured}</h3>
        <div className="grid">
          {featured.map((e, i) => (
            <a
              key={e.fma}
              className="tile reveal"
              href={`${path(lang, "/s/")}${e.fma}`}
              style={{ "--d": `${Math.min(i, 8) * 0.03}s` } as React.CSSProperties}
            >
              <div className="t-name">{lang === "en" ? e.en : e.it ?? e.en}</div>
              <div className="t-meta">{lang === "en" ? e.la ?? e.it ?? "" : e.en}</div>
            </a>
          ))}
        </div>

        <div className="footer">
          {meta.attribution || meta.dataset} — {meta.license}.<br />
          {L.disclaimer}
          <br />
          <span className="foot-links">
            <a href={lang === "en" ? "/en/districts" : "/distretti"}>{L.navDistricts}</a>
            <a href={path(lang, "/download")}>{L.navDownload}</a>
            <a href={path(lang, "/privacy")}>{L.navPrivacy}</a>
            <a href={path(lang, "/open-models")}>{L.navOpenModels}</a>
            <a href={path(lang, "/terms")}>{L.navTerms}</a>
          </span>
        </div>
      </main>
    </>
  );
}
