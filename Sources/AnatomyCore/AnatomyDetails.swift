import simd

/// Strutture che restano in scena anche quando il loro sistema è spento,
/// perché senza di loro il modello appare incompleto, e il colore proprio da
/// dare loro.
///
/// Stanno qui, e non nell'interfaccia, perché le usano sia l'applicazione sia
/// la riga di comando: un'immagine resa da `a3dtool render` deve mostrare
/// quello che l'utente vede davvero nella finestra.
public enum AnatomyDetails {

    /// La dentatura appartiene al cranio e si vede sempre: un teschio senza
    /// denti è sbagliato.
    public static let dentition = ["%tooth"]

    /// Tessuto molle del volto. Compare solo insieme ad altro tessuto molle:
    /// bulbi oculari e gengive dentro un cranio altrimenti nudo fanno un
    /// effetto sgradevole che nessuno cerca aprendo un atlante.
    public static let softTissue = [
        "%sclera", "%cornea", "%iris", "%lens", "gingiva of%",
        // Orecchie e sopracciglia il dataset le mette fra gli organi di senso:
        // con la cute accesa e quel sistema spento la testa restava senza.
        "external ear", "eyebrow",
    ]

    /// Cartilagini del naso. Sullo scheletro nudo sporgono dall'apertura
    /// piriforme come un becco azzurro: senza muscoli o cute intorno non
    /// hanno niente che le spieghi, quindi seguono la stessa regola degli occhi
    /// ma al contrario — restano nascoste finché manca il volto.
    public static let nasalCartilage = ["%nasal cartilage", "%alar cartilage"]

    /// Ciò che resta visibile attraverso la cute opaca.
    public static let skinSurface = [
        "%sclera", "%cornea", "%iris", "external ear", "eyebrow", "lip", "hair of head", "pubic hair",
    ]

    public static var all: [String] { dentition + softTissue }

    /// Colore proprio di queste strutture: prendere quello del sistema di
    /// appartenenza darebbe occhi azzurrognoli e denti bruni.
    public static let colors: [(pattern: String, color: SIMD3<Float>)] = [
        ("%sclera", SIMD3(0.948, 0.936, 0.906)),       // bianco dell'occhio, appena caldo
        ("%cornea", SIMD3(0.820, 0.868, 0.906)),       // velo trasparente azzurrino
        ("%iris", SIMD3(0.329, 0.396, 0.451)),         // iride grigio-azzurra
        ("%lens", SIMD3(0.878, 0.906, 0.933)),         // cristallino chiaro
        ("%tooth", SIMD3(0.953, 0.937, 0.886)),        // smalto avorio
        ("gingiva of%", SIMD3(0.796, 0.467, 0.455)),   // gengiva rosa
        // Capelli, sopracciglia e peli hanno un colore loro: con quello della
        // cute la testa sembrava calva e liscia come un casco.
        ("hair of head", hairColor),
        ("pubic hair", hairColor),
        ("eyebrow", hairColor),
        // L'orecchio esterno il dataset lo mette fra gli organi di senso, che
        // sono azzurri: sulla testa era un orecchio di plastica blu.
        ("external ear", SIMD3(0.890, 0.757, 0.667)),
    ] + digestiveColors

    /// Castano scuro.
    public static let hairColor = SIMD3<Float>(0.235, 0.165, 0.114)

    /// Materiale proprio (ruvidità, speculare, sheen, traslucenza) dove quello
    /// del sistema non va: i capelli non sono pelle, opachi e con un riflesso
    /// largo e morbido invece della lucentezza cutanea.
    public static let materials: [(pattern: String, material: SIMD4<Float>)] = [
        ("hair of head", SIMD4(0.78, 0.22, 0.55, 0.10)),
        ("pubic hair", SIMD4(0.82, 0.18, 0.50, 0.10)),
        ("eyebrow", SIMD4(0.82, 0.18, 0.50, 0.10)),
        ("external ear", SIMD4(0.62, 0.26, 0.26, 0.55)),
    ]

    /// Organi dell'apparato digerente, ciascuno con il proprio colore come
    /// nelle tavole: con il solo colore del sistema stomaco, fegato e anse
    /// intestinali diventavano un'unica massa marrone. L'ordine conta: le
    /// voci successive prevalgono, così il mesocolon trasverso, che finisce
    /// in «colon», prende il colore dei mesi e non quello del colon.
    public static let digestiveColors: [(pattern: String, color: SIMD3<Float>)] = [
        ("hepatovenous segment%", SIMD3(0.470, 0.180, 0.150)),   // fegato, bruno rossastro lucido
        ("caudate lobe of liver", SIMD3(0.470, 0.180, 0.150)),
        ("gallbladder", SIMD3(0.560, 0.620, 0.380)),             // cistifellea, verde oliva pallido
        ("%biliary tree", SIMD3(0.600, 0.660, 0.380)),
        ("%hepatic duct", SIMD3(0.600, 0.660, 0.380)),
        ("cystic duct", SIMD3(0.600, 0.660, 0.380)),
        ("left duct of caudate lobe of liver", SIMD3(0.600, 0.660, 0.380)),
        ("esophagus", SIMD3(0.800, 0.560, 0.560)),               // esofago, rosa
        ("stomach", SIMD3(0.850, 0.640, 0.640)),                 // stomaco, rosa pallido con vasi
        ("duodenum", SIMD3(0.820, 0.560, 0.540)),
        ("%jejunum", SIMD3(0.800, 0.500, 0.500)),                // tenue, corallo
        ("%ileum", SIMD3(0.800, 0.500, 0.500)),
        ("ileocecal junction", SIMD3(0.800, 0.500, 0.500)),
        ("%colon", SIMD3(0.790, 0.580, 0.540)),                  // crasso, rosa carnoso
        ("appendix", SIMD3(0.790, 0.580, 0.540)),
        ("rectum", SIMD3(0.740, 0.520, 0.500)),
        ("pancreas", SIMD3(0.870, 0.740, 0.600)),                // pancreas, rosa sabbia
        ("parenchyma of pancreas", SIMD3(0.870, 0.740, 0.600)),
        ("pancreatic duct%", SIMD3(0.820, 0.700, 0.520)),
        ("mesentery of small intestine", SIMD3(0.930, 0.840, 0.700)), // mesi, giallo grasso
        ("transverse mesocolon", SIMD3(0.930, 0.840, 0.700)),
        ("mesoappendix", SIMD3(0.930, 0.840, 0.700)),
        ("%submandibular gland", SIMD3(0.880, 0.740, 0.620)),
        ("%sublingual gland", SIMD3(0.880, 0.740, 0.620)),
        ("tongue", SIMD3(0.780, 0.420, 0.430)),
        ("lip", SIMD3(0.780, 0.420, 0.430)),
        ("spleen", SIMD3(0.460, 0.190, 0.270)),                  // milza, porpora scuro
        ("trachea", SIMD3(0.840, 0.660, 0.640)),                 // vie aeree, rosa pallido con anelli
        ("%bronch%", SIMD3(0.820, 0.620, 0.610)),
        ("%kidney", SIMD3(0.560, 0.230, 0.210)),                 // rene, bruno rosso
        ("%ureter", SIMD3(0.820, 0.660, 0.660)),
        ("urinary bladder", SIMD3(0.820, 0.660, 0.660)),
        ("%adrenal gland", SIMD3(0.840, 0.700, 0.500)),          // surrene, giallo ocra
        ("%suprarenal gland", SIMD3(0.840, 0.700, 0.500)),
        ("thyroid gland", SIMD3(0.700, 0.350, 0.380)),
        ("%lobe of thymus", SIMD3(0.820, 0.640, 0.640)),
    ]

    /// Grana degli organi, per struttura: (chiazze del parenchima, rete
    /// vascolare della sierosa), da 0 a 1. Generata nello shader: è resa,
    /// come la vernice di un modello, non un dato. Fegato e polmoni hanno la
    /// grana fine e pochi vasi; stomaco e intestino la sierosa liscia con i
    /// vasi in vista.
    public static let organGrain: [(pattern: String, speckle: Float, vessel: Float)] = [
        ("hepatovenous segment%", 1.0, 0.2), ("caudate lobe of liver", 1.0, 0.2),
        ("%lobe of % lung", 1.0, 0.3), ("%kidney", 0.8, 0.3), ("spleen", 0.7, 0.2),
        ("stomach", 0.4, 0.9), ("%colon", 0.45, 0.7), ("%ileum", 0.45, 0.7), ("%jejunum", 0.45, 0.7),
        ("duodenum", 0.45, 0.7), ("esophagus", 0.4, 0.5), ("trachea", 0.3, 0.15), ("%bronch%", 0.3, 0.15),
        ("pancreas", 0.6, 0.3), ("urinary bladder", 0.3, 0.8),
    ]
    /// Grana di base per sistema, dove non c'è una voce per struttura.
    public static func organGrain(for system: AnatomySystem) -> SIMD2<Float> {
        switch system {
        case .cardiac: return SIMD2(0.6, 0.8)        // coronarie in vista
        case .respiratory, .digestive: return SIMD2(0.5, 0.5)
        case .urogenital, .endocrine, .lymphatic: return SIMD2(0.45, 0.4)
        default: return .zero
        }
    }

    /// La cornea è un velo: semitrasparente lascia vedere iride e pupilla.
    public static let corneaOpacity: Float = 0.42

    /// Quali gruppi mostrare, dati i sistemi accesi.
    public static func patterns(forVisible systems: Set<AnatomySystem>) -> [String] {
        systems.isDisjoint(with: AnatomySystem.facialContext) ? dentition : all
    }
}
