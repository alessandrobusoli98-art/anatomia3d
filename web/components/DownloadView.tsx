import { t, num, path as lpath, type Lang } from "@/lib/i18n";
import { loadCatalog, megabytes } from "@/lib/releases";
import { loadMeta } from "@/lib/data";
import CopyCommand from "@/components/CopyCommand";

/** Vero quando il DMG pubblicato è firmato con Developer ID e autenticato da
 *  Apple: allora Gatekeeper lo apre con un doppio clic e il passaggio da
 *  Terminale sparisce dalla pagina. Si alza qui, una riga sola, quando
 *  `Scripts/make-dmg.sh` gira con ANATOMY_SIGN_ID e ANATOMY_NOTARY_PROFILE. */
const NOTARIZED = true;

const copy = {
  it: {
    h1: "Scarica Anatomia 3D",
    lede:
      "L'atlante gira nel browser senza installare niente. Per lavorare offline, con il rendering nativo e tutte le strutture in scena insieme, c'è l'applicazione per Mac.",
    macTitle: "Anatomy 3D Pro per Mac",
    macSub: (v: string, s: string) => `versione ${v} · ${s} · richiede ${"macOS 15"}`,
    macBody:
      "Rendering Metal a 60 fps, selezione per singola struttura, isolamento, trasparenze, piani di taglio, esplosione, misurazione, modalità studio ed esportazione glTF. Dopo l'installazione dell'atlante funziona senza connessione.",
    download: (s: string) => `Scarica per Mac · ${s}`,
    requires: "Requisiti",
    requiresV: "macOS 15 Sequoia o successivo, Apple Silicon o Intel con Metal",
    size: "Dimensione",
    atlas: "Atlante",
    atlasV: (s: string) => `${s} scaricati al primo avvio`,
    stepsTitle: "Primo avvio",
    steps: [
      "Apri il file scaricato e trascina <strong>Anatomy 3D Pro</strong> nella cartella Applicazioni.",
      ...(NOTARIZED
        ? []
        : ["Apri <strong>Terminale</strong> e incolla il comando qui sotto. Serve a togliere la quarantena che macOS applica a tutto ciò che arriva dal web: l'app non è ancora autenticata da Apple, quindi senza questo passaggio Gatekeeper la rifiuta."]),
      "Avvia l'app e premi <strong>Scarica l'atlante</strong>. Il download parte una volta sola; da quel momento tutto resta sul tuo Mac.",
    ],
    mobileTitle: "iPhone e iPad",
    mobileBody:
      "La versione per iOS e iPadOS è pronta e in attesa di pubblicazione sull'App Store: appena approvata la trovi qui. Nel frattempo l'atlante web funziona a schermo pieno anche su iPhone e iPad, con rotazione a un dito e zoom a due dita.",
    openWeb: "Apri l'atlante nel browser",
    otherTitle: "Windows, Linux, Android",
    otherBody:
      "L'applicazione nativa usa Metal, la grafica di Apple, quindi esiste solo per Mac, iPhone e iPad. Su ogni altro sistema l'atlante web dà le stesse schede e lo stesso modello tridimensionale, struttura per struttura, senza installare niente.",
    devTitle: "Dati e integrazioni",
    devBody:
      "I modelli di ogni struttura si scaricano in glTF dalla sua scheda. L'archivio completo dell'atlante e il server MCP per gli assistenti AI sono pubblici: indirizzi, firme e licenze stanno nel catalogo.",
    catalogBtn: "Catalogo dei dataset",
    mcpBtn: "Server MCP",
    licenseNote: (a: string) => `Geometria: ${a}. Nomenclatura: Foundation Model of Anatomy.`,
    privacyNote:
      "Nessun account, nessuna telemetria: l'applicazione non invia niente a nessuno. Scarica l'atlante dal nostro sito e poi lavora in locale.",
    privacy: "Privacy",
    terms: "Termini",
  },
  en: {
    h1: "Download Anatomy 3D",
    lede:
      "The atlas runs in the browser with nothing to install. For offline work, native rendering and every structure on screen at once, there is the Mac app.",
    macTitle: "Anatomy 3D Pro for Mac",
    macSub: (v: string, s: string) => `version ${v} · ${s} · requires macOS 15`,
    macBody:
      "Metal rendering at 60 fps, per-structure selection, isolation, transparency, clipping planes, explode, measurement, study mode and glTF export. Once the atlas is installed it works with no connection.",
    download: (s: string) => `Download for Mac · ${s}`,
    requires: "Requirements",
    requiresV: "macOS 15 Sequoia or later, Apple Silicon or Intel with Metal",
    size: "Size",
    atlas: "Atlas",
    atlasV: (s: string) => `${s} downloaded on first launch`,
    stepsTitle: "First launch",
    steps: [
      "Open the downloaded file and drag <strong>Anatomy 3D Pro</strong> into your Applications folder.",
      ...(NOTARIZED
        ? []
        : ["Open <strong>Terminal</strong> and paste the command below. It clears the quarantine macOS puts on anything that arrives from the web: the app is not notarised by Apple yet, so without this step Gatekeeper refuses it."]),
      "Launch the app and press <strong>Download the atlas</strong>. The download happens once; from then on everything stays on your Mac.",
    ],
    mobileTitle: "iPhone and iPad",
    mobileBody:
      "The iOS and iPadOS build is ready and awaiting App Store publication: it will appear here as soon as it is approved. Meanwhile the web atlas runs full screen on iPhone and iPad too, with one-finger rotation and two-finger zoom.",
    openWeb: "Open the atlas in your browser",
    otherTitle: "Windows, Linux, Android",
    otherBody:
      "The native app uses Metal, Apple's graphics layer, so it exists for Mac, iPhone and iPad only. On every other system the web atlas gives you the same entries and the same three-dimensional model, structure by structure, with nothing to install.",
    devTitle: "Data and integrations",
    devBody:
      "Each structure's model downloads as glTF from its own entry. The complete atlas archive and the MCP server for AI assistants are public: addresses, checksums and licences live in the catalogue.",
    catalogBtn: "Dataset catalogue",
    mcpBtn: "MCP server",
    licenseNote: (a: string) => `Geometry: ${a}. Nomenclature: Foundation Model of Anatomy.`,
    privacyNote:
      "No account, no telemetry: the app sends nothing to anyone. It downloads the atlas from our site, then works locally.",
    privacy: "Privacy",
    terms: "Terms",
  },
} as const;

export default function DownloadView({ lang }: { lang: Lang }) {
  const L = t(lang);
  const C = copy[lang];
  const catalog = loadCatalog();
  const mac = catalog.macApp;
  const dataset = catalog.datasets[0];
  const meta = loadMeta() as { attribution: string; license: string };
  const quarantine = "xattr -dr com.apple.quarantine /Applications/Anatomy3DPro.app";

  return (
    <>
      <header className="topbar">
        <a href={lpath(lang, "/")} style={{ display: "flex", gap: 12, alignItems: "center" }}>
          <img src="/icon-192.png" alt="" width={192} height={192} />
          <div>
            <div className="name">{L.siteName}</div>
            <div className="sub">{L.tagline}</div>
          </div>
        </a>
        <nav className="nav-links">
          <a href={lpath(lang === "it" ? "en" : "it", "/download")}>{L.otherLang}</a>
        </nav>
      </header>

      <main className="wrap" style={{ maxWidth: 780 }}>
        <div className="dl">
          <h1>{C.h1}</h1>
          <p className="lede">{C.lede}</p>

          {mac && (
            <section className="dl-card primary">
              <div className="dl-head">
                <div className="pic">
                  <img src="/icon-192.png" alt="" style={{ width: 46, height: 46, borderRadius: 11 }} />
                </div>
                <div>
                  <h2>{C.macTitle}</h2>
                  <div className="sub">{C.macSub(mac.version, megabytes(mac.bytes))}</div>
                </div>
              </div>
              <p>{C.macBody}</p>
              <div className="dl-facts">
                <div>
                  <span className="k">{C.size}</span>
                  <span className="v">{megabytes(mac.bytes)}</span>
                </div>
                <div>
                  <span className="k">{C.atlas}</span>
                  <span className="v">{C.atlasV(megabytes(dataset.archiveBytes))}</span>
                </div>
                <div>
                  <span className="k">{C.requires}</span>
                  <span className="v" style={{ fontSize: 13 }}>{C.requiresV}</span>
                </div>
              </div>
              <div className="dl-actions">
                <a className="btn" href={mac.download} download>
                  ↓ {C.download(megabytes(mac.bytes))}
                </a>
              </div>

              <h3
                style={{
                  fontSize: 12,
                  letterSpacing: "0.05em",
                  textTransform: "uppercase",
                  color: "var(--faint)",
                  margin: "22px 0 0",
                }}
              >
                {C.stepsTitle}
              </h3>
              <ol className="dl-steps">
                {C.steps.map((s, i) => (
                  <li key={i}>
                    <span dangerouslySetInnerHTML={{ __html: s }} />
                    {!NOTARIZED && i === 1 && <CopyCommand command={quarantine} lang={lang} />}
                  </li>
                ))}
              </ol>
              <p className="dl-note">{C.privacyNote}</p>
            </section>
          )}

          <section className="dl-card">
            <div className="dl-head">
              <div className="pic">📱</div>
              <div>
                <h2>{C.mobileTitle}</h2>
                <div className="sub">iOS · iPadOS</div>
              </div>
            </div>
            <p>{C.mobileBody}</p>
            <div className="dl-actions">
              <a className="btn ghost" href={lpath(lang, "/")}>
                {C.openWeb}
              </a>
            </div>
          </section>

          <section className="dl-card">
            <div className="dl-head">
              <div className="pic">🌐</div>
              <div>
                <h2>{C.otherTitle}</h2>
                <div className="sub">{lang === "it" ? "atlante web" : "web atlas"}</div>
              </div>
            </div>
            <p>{C.otherBody}</p>
            <div className="dl-actions">
              <a className="btn ghost" href={lpath(lang, "/")}>
                {C.openWeb}
              </a>
            </div>
          </section>

          <section className="dl-card">
            <div className="dl-head">
              <div className="pic">{"{ }"}</div>
              <div>
                <h2>{C.devTitle}</h2>
                <div className="sub">
                  {num(dataset.structureCount, lang)}{" "}
                  {L.structures} · {dataset.license}
                </div>
              </div>
            </div>
            <p>{C.devBody}</p>
            <div className="dl-actions">
              <a className="btn ghost" href="/dl/catalog.json">
                {C.catalogBtn}
              </a>
              <a className="btn ghost" href="/.well-known/mcp.json">
                {C.mcpBtn}
              </a>
              <a className="btn ghost" href={lpath(lang, "/open-models")}>
                {L.navOpenModels}
              </a>
            </div>
            <p className="dl-note">{C.licenseNote(dataset.attribution)}</p>
          </section>
        </div>

        <div className="footer">
          {meta.attribution} — {meta.license}. {L.disclaimer}
          <br />
          <a href={lpath(lang, "/privacy")}>{C.privacy}</a> ·{" "}
          <a href={lpath(lang, "/terms")}>{C.terms}</a>
        </div>
      </main>
    </>
  );
}
