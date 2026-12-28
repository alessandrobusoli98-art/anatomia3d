export type Lang = "it" | "en";

/** Stringhe dell'interfaccia. Il sito serve entrambe le lingue dalla stessa base dati. */
export const strings = {
  it: {
    siteName: "Anatomia 3D",
    tagline: "atlante interattivo",
    heroTitle: "Ogni struttura del corpo umano, in tre dimensioni",
    heroText:
      "strutture anatomiche separate e selezionabili, con nome italiano, latino e inglese, origine, inserzione, innervazione e vascolarizzazione. Ruota, ingrandisci e isola quello che ti interessa.",
    searchPlaceholder: "Cerca una struttura: femore, soleo, aorta…",
    searchLabel: "Cerca una struttura anatomica",
    systems: "Sistemi anatomici",
    featured: "Schede complete",
    structures: "strutture",
    nomenclature: "Nomenclatura",
    italian: "italiano",
    latin: "latino",
    datasetName: "dataset",
    description: "Descrizione",
    function: "Funzione",
    origin: "Origine",
    insertion: "Inserzione",
    innervation: "Innervazione",
    bloodSupply: "Vascolarizzazione",
    clinical: "Note cliniche",
    partOf: "Parte di",
    related: "Strutture correlate",
    model: "Modello",
    triangles: "triangoli",
    downloadGltf: "Scarica glTF",
    embedPanel: "Pannello incorporabile",
    fullCard: "Scheda completa",
    noCard:
      "Per questa struttura il dataset fornisce nomenclatura e geometria. La scheda descrittiva non è ancora disponibile.",
    hint: "Trascina per ruotare · rotella per lo zoom · due dita per spostare",
    loading: "Caricamento del modello…",
    unavailable: "Modello non disponibile",
    context: "Contesto",
    reset: "Reset",
    disclaimer:
      "Nomenclatura dalla Foundation Model of Anatomy. Schede redazionali secondo la terminologia anatomica standard. Strumento di studio: non sostituisce il parere medico.",
    views: ["Anteriore", "Posteriore", "Sinistra", "Destra", "Superiore"],
    otherLang: "English",
    navDownload: "App per Mac",
    navDistricts: "Distretti",
    navPrivacy: "Privacy",
    navTerms: "Termini",
    navOpenModels: "Modelli liberi",
    modelLicence: "Licenza del modello",
    shareAlikeCredit: "da Z-Anatomy (Okubo K., Kervyn G.) e BodyParts3D (DBCLS), modificato.",
    landing: {
      kicker: "Atlante anatomico tridimensionale",
      scrollCue: "Scorri",
      enterAtlas: "Entra nell'atlante",
      downloadMac: "Scarica per Mac",
      acts: [
        {
          step: "01",
          title: "Duecentoquindici ossa, una per una",
          body:
            "Nessun blocco unico da guardare e basta: ogni osso è una mesh a sé, con il suo nome, il suo codice e la sua scheda. Puoi isolarlo, renderlo trasparente, misurarlo.",
          stat: "215",
          statLabel: "ossa separate",
        },
        {
          step: "02",
          title: "Sopra, quattrocento muscoli",
          body:
            "Di ciascuno trovi origine, inserzione, il nervo che lo comanda e l'arteria che lo nutre. Accendi e spegni i sistemi per vedere come stanno insieme.",
          stat: "404",
          statLabel: "muscoli",
        },
        {
          step: "03",
          title: "E ogni pezzo ha un nome in tre lingue",
          body:
            "Italiano, latino e inglese, più l'identificativo della Foundation Model of Anatomy. La geometria viene da BodyParts3D e Z-Anatomy con licenze aperte, e ogni campo dichiara da dove arriva: niente è inventato per riempire un vuoto.",
          stat: "FMA",
          statLabel: "nomenclatura di riferimento",
        },
      ],
      figures: [
        { value: "2.655", label: "strutture selezionabili" },
        { value: "6,8 mln", label: "triangoli nel modello" },
        { value: "5.310", label: "pagine, in due lingue" },
      ],
      closingTitle: "Aprilo e cercaci dentro",
      closingBody:
        "L'atlante funziona nel browser senza installare niente. Per lavorare offline, con il rendering nativo e tutte le strutture in scena insieme, c'è l'applicazione per Mac.",
    },
  },
  en: {
    siteName: "Anatomy 3D",
    tagline: "interactive atlas",
    heroTitle: "Every structure of the human body, in three dimensions",
    heroText:
      "separate, selectable anatomical structures with Latin, English and Italian names, origin, insertion, innervation and blood supply. Rotate, zoom and isolate whatever you need.",
    searchPlaceholder: "Search a structure: femur, soleus, aorta…",
    searchLabel: "Search an anatomical structure",
    systems: "Anatomical systems",
    featured: "Full entries",
    structures: "structures",
    nomenclature: "Nomenclature",
    italian: "Italian",
    latin: "Latin",
    datasetName: "dataset",
    description: "Description",
    function: "Function",
    origin: "Origin",
    insertion: "Insertion",
    innervation: "Innervation",
    bloodSupply: "Blood supply",
    clinical: "Clinical notes",
    partOf: "Part of",
    related: "Related structures",
    model: "Model",
    triangles: "triangles",
    downloadGltf: "Download glTF",
    embedPanel: "Embeddable panel",
    fullCard: "Full entry",
    noCard:
      "For this structure the dataset provides nomenclature and geometry. The descriptive entry is not available yet.",
    hint: "Drag to rotate · scroll to zoom · two fingers to pan",
    loading: "Loading the model…",
    unavailable: "Model unavailable",
    context: "Context",
    reset: "Reset",
    disclaimer:
      "Nomenclature from the Foundation Model of Anatomy. Editorial entries follow standard anatomical terminology. A study tool: it does not replace medical advice.",
    views: ["Anterior", "Posterior", "Left", "Right", "Superior"],
    otherLang: "Italiano",
    navDownload: "Mac app",
    navDistricts: "Body regions",
    navPrivacy: "Privacy",
    navTerms: "Terms",
    navOpenModels: "Open models",
    modelLicence: "Model licence",
    shareAlikeCredit: "from Z-Anatomy (Okubo K., Kervyn G.) and BodyParts3D (DBCLS), modified.",
    landing: {
      kicker: "Three-dimensional anatomy atlas",
      scrollCue: "Scroll",
      enterAtlas: "Enter the atlas",
      downloadMac: "Download for Mac",
      acts: [
        {
          step: "01",
          title: "Two hundred and fifteen bones, one by one",
          body:
            "No single block to look at and nothing more: every bone is its own mesh, with its name, its identifier and its entry. Isolate it, make it transparent, measure it.",
          stat: "215",
          statLabel: "separate bones",
        },
        {
          step: "02",
          title: "Over them, four hundred muscles",
          body:
            "For each one: origin, insertion, the nerve that drives it and the artery that feeds it. Switch systems on and off to see how they fit together.",
          stat: "404",
          statLabel: "muscles",
        },
        {
          step: "03",
          title: "And every part is named in three languages",
          body:
            "English, Latin and Italian, plus the Foundation Model of Anatomy identifier. The geometry comes from BodyParts3D and Z-Anatomy under open licences, and every field states its source: nothing is invented to fill a gap.",
          stat: "FMA",
          statLabel: "reference nomenclature",
        },
      ],
      figures: [
        { value: "2,655", label: "selectable structures" },
        { value: "6.8M", label: "triangles in the model" },
        { value: "5,310", label: "pages, in two languages" },
      ],
      closingTitle: "Open it and search inside",
      closingBody:
        "The atlas runs in your browser with nothing to install. For offline work, native rendering and every structure on screen at once, there is the Mac app.",
    },
  },
} as const;

export function t(lang: Lang) {
  return strings[lang];
}

/** Prefisso dei percorsi: l'italiano sta alla radice, l'inglese sotto /en. */
export function path(lang: Lang, rest: string): string {
  return lang === "en" ? `/en${rest}` : rest;
}

/**
 * Raggruppamento delle migliaia scritto a mano: `toLocaleString` dipende dai
 * dati ICU presenti nell'ambiente di build, che non sono garantiti, e un
 * numero formattato in modo diverso da pagina a pagina si nota.
 * Italiano: punto. Inglese: virgola.
 */
export function num(value: number, lang: Lang): string {
  const sep = lang === "it" ? "." : ",";
  return Math.round(value).toString().replace(/\B(?=(\d{3})+(?!\d))/g, sep);
}
