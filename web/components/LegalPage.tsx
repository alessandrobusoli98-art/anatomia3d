import { t, path, type Lang } from "@/lib/i18n";
import { loadMeta } from "@/lib/data";

type Section = { heading: string; body: string[] };

export default function LegalPage({
  lang, title, updated, sections,
}: { lang: Lang; title: string; updated: string; sections: Section[] }) {
  const L = t(lang);
  const meta = loadMeta() as { attribution: string; license: string };
  return (
    <>
      <header className="topbar">
        <a href={path(lang, "/")} style={{ display: "flex", gap: 12, alignItems: "center" }}>
          <img src="/icon-192.png" alt="" width={192} height={192} />
          <div>
            <div className="name">{L.siteName}</div>
            <div className="sub">{L.tagline}</div>
          </div>
        </a>
      </header>
      <main className="wrap" style={{ maxWidth: 760 }}>
        <article className="legal">
          <h1>{title}</h1>
          <p className="updated">{updated}</p>
          {sections.map((s) => (
            <section key={s.heading}>
              <h2>{s.heading}</h2>
              {s.body.map((p, i) => (
                <p key={i} dangerouslySetInnerHTML={{ __html: p }} />
              ))}
            </section>
          ))}
        </article>
        <div className="footer">{meta.attribution} — {meta.license}. {L.disclaimer}</div>
      </main>
    </>
  );
}
