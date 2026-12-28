import Foundation

/// I movimenti della sezione Biomeccanica.
///
/// Azioni muscolari, articolazioni, piani e ampiezze seguono le fonti elencate
/// in `sources`; ogni movimento dichiara le proprie semplificazioni. È
/// materiale didattico: non sostituisce una valutazione clinica.
public enum MovementCatalog {

    public static let sources: [MovementSource] = [
        MovementSource(key: "cdc", citation: "Soucie J.M., Wang C., Forsyth A., Funk S., Denney M., Roach K.E., Boone D. e Hemophilia Treatment Center Network. Range of motion measurements: reference values and a database for comparison studies. Haemophilia, 2010 (online 11 novembre 2010). Tabella dei valori di riferimento per adulti consultata sul sito CDC il 25 novembre 2026.", url: "https://archive.cdc.gov/www_cdc_gov/ncbddd/jointrom/index.html"),
        MovementSource(key: "openstax", citation: "Betts J.G. et al. Anatomy and Physiology 2e, §11.5 e §11.6 (muscoli degli arti). OpenStax. Consultato il 25 novembre 2026 per le azioni muscolari; nessun contenuto riprodotto.", url: "https://openstax.org/books/anatomy-and-physiology-2e/pages/11-5-muscles-of-the-pectoral-girdle-and-upper-limbs"),
        MovementSource(key: "aaos", citation: "American Academy of Orthopaedic Surgeons. Joint Motion: Method of Measuring and Recording (1965): ampiezze di riferimento. Valori ripresi da fonti secondarie; l'edizione originale non è stata consultata in questa revisione.", url: nil),
        MovementSource(key: "norkin", citation: "Norkin C.C., White D.J. Measurement of Joint Motion: A Guide to Goniometry, 5ª ed. F.A. Davis, 2016. Riferimento standard, non consultato direttamente in questa revisione.", url: nil),
        MovementSource(key: "gray", citation: "Standring S. (a cura di). Gray's Anatomy, 42ª ed. Elsevier, 2020. Riferimento standard per origini, inserzioni e azioni; non consultato direttamente in questa revisione.", url: nil),
        MovementSource(key: "kapandji", citation: "Kapandji A.I. Anatomia funzionale, 6ª ed., voll. 1-3. Riferimento standard, non consultato direttamente in questa revisione.", url: nil),
        MovementSource(key: "neumann", citation: "Neumann D.A. Kinesiology of the Musculoskeletal System, 3ª ed. Elsevier, 2017. Riferimento standard, non consultato direttamente in questa revisione.", url: nil),
        MovementSource(key: "inman", citation: "Inman V.T., Saunders J.B., Abbott L.C. Observations on the function of the shoulder joint. J Bone Joint Surg, 1944: rapporto 2:1 fra omero e scapola. Citato dalla letteratura secondaria; studi successivi mostrano che il rapporto varia lungo l'arco e fra le persone.", url: nil),
        MovementSource(key: "whitepanjabi", citation: "White A.A., Panjabi M.M. Clinical Biomechanics of the Spine, 2ª ed. Lippincott, 1990: ripartizione del movimento fra i livelli vertebrali. Non consultato direttamente in questa revisione.", url: nil),
        MovementSource(key: "bodyparts3d", citation: "BodyParts3D, © The Database Center for Life Science, CC BY 4.0; impronte di origine e inserzione da Z-Anatomy, CC BY-SA 4.0: geometria e punti di attacco usati per l'animazione.", url: "https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html"),
    ]

    // MARK: Costruttori

    private static func u(_ label: String, _ names: [String], _ role: MuscleRole, _ o: SegmentKind, _ i: SegmentKind,
                          _ note: String, side: MotionSide? = nil, window: ClosedRange<Float> = 0.12...0.88,
                          bulge: Float = 0.5, wraps: Bool? = nil, sheet: Bool? = nil) -> MuscleUnit {
        // Fogli larghi e muscoli che aderiscono all'osso per tutta la
        // lunghezza: riconosciuti dal nome, salvo indicazione contraria.
        let broad = ["latissimus dorsi", "pectoralis major", "serratus anterior", "trapezius", "rhomboid",
                     "external oblique", "internal oblique", "pronator", "supinator"]
        let isSheet = sheet ?? names.contains { n in broad.contains { n.contains($0) } }
        // Nei movimenti scritti per primi (flessione, abduzione…) chi si
        // oppone sta dal lato esterno dell'articolazione e le gira attorno.
        // `flip` conserva la scelta: il tricipite avvolge il gomito anche
        // quando è lui a estenderlo.
        return MuscleUnit(label: label, names: names, role: role, origin: o, insertion: i, side: side,
                          window: window, wraps: wraps ?? (role == .antagonist), sheet: isSheet, bulge: bulge, note: note)
    }

    /// Tutti avvolgenti: polso e caviglia (retinacoli) e le rotazioni
    /// attorno all'asse lungo, dove i muscoli si arrotolano sull'osso.
    private static func wrapped(_ units: [MuscleUnit]) -> [MuscleUnit] {
        units.map { var c = $0; c.wraps = true; return c }
    }

    private static func unwrapped(_ units: [MuscleUnit]) -> [MuscleUnit] {
        units.map { var c = $0; c.wraps = false; return c }
    }

    private static func flip(_ units: [MuscleUnit], notes: [String: String] = [:]) -> [MuscleUnit] {
        units.map { unit in
            var c = unit
            if unit.role == .agonist { c.role = .antagonist } else if unit.role == .antagonist { c.role = .agonist }
            if let n = notes[unit.label] { c.note = n }
            return c
        }
    }

    // MARK: Muscoli ricorrenti

    private static let cuff: [MuscleUnit] = [
        u("Sovraspinato", ["supraspinatus"], .stabilizer, .scapula, .humerus, "Centra la testa dell'omero nella glenoide."),
        u("Sottospinato", ["infraspinatus muscle"], .stabilizer, .scapula, .humerus, "Trattiene la testa omerale in basso e indietro."),
        u("Sottoscapolare", ["subscapularis"], .stabilizer, .scapula, .humerus, "Stabilizza la testa omerale in avanti."),
    ]
    private static func deltoid(_ part: String, _ label: String, _ role: MuscleRole, _ note: String) -> MuscleUnit {
        u(label, ["\(part) part of deltoid"], role, part == "clavicular" ? .clavicle : .scapula, .humerus, note)
    }
    private static func triceps(_ role: MuscleRole, _ note: String) -> [MuscleUnit] {
        [u("Tricipite brachiale, capo lungo", ["long head of triceps brachii"], role, .scapula, .ulna, note, window: 0.35...0.97),
         u("Tricipite brachiale, capi laterale e mediale", ["lateral head of triceps brachii", "medial head of triceps brachii"],
           role, .humerus, .ulna, note, window: 0.62...0.98, bulge: 0.35)]
    }
    private static func biceps(_ role: MuscleRole, _ note: String) -> MuscleUnit {
        u("Bicipite brachiale", ["long head of biceps brachii", "short head of biceps brachii"], role, .scapula, .radius,
          note, window: 0.30...0.95, bulge: 0.7)
    }
    private static func hamstrings(_ role: MuscleRole, _ note: String) -> [MuscleUnit] {
        [u("Semitendinoso", ["semitendinosus"], role, .pelvis, .shank, note),
         u("Semimembranoso", ["semimembranosus"], role, .pelvis, .shank, note),
         u("Bicipite femorale, capo lungo", ["long head of biceps femoris"], role, .pelvis, .shank, note)]
    }
    private static func quadriceps(_ role: MuscleRole, _ note: String) -> [MuscleUnit] {
        [u("Retto femorale", ["rectus femoris"], role, .pelvis, .patella, note, window: 0.25...0.97),
         u("Vasti (laterale, mediale, intermedio)", ["vastus lateralis", "vastus medialis", "vastus intermedius"],
           role, .femur, .patella, note, window: 0.70...0.99, bulge: 0.35),
         {
            // Teso fra apice della rotula e tuberosità tibiale per tutta la
            // lunghezza: i due capi seguono ciascuno il proprio osso.
            var l = u("Legamento rotuleo", ["patellar ligament"], .passive, .patella, .shank,
                      "Trasmette alla tibia la trazione del quadricipite.", window: 0.10...0.90, bulge: 0)
            l.fixedWindow = true
            return l
         }()]
    }
    private static func tricepsSurae(_ role: MuscleRole, _ note: String) -> MuscleUnit {
        u("Tricipite della sura (gastrocnemio e soleo)",
          ["medial head of gastrocnemius", "lateral head of gastrocnemius", "soleus"], role, .shank, .foot,
          note, window: 0.45...0.97, bulge: 0.45)
    }
    private static func lateralRotators(_ role: MuscleRole) -> [MuscleUnit] {
        [u("Piriforme", ["piriformis"], role, .pelvis, .femur, "Rotatore esterno dell'anca estesa."),
         u("Otturatori e gemelli", ["obturator internus", "obturator externus", "gemellus superior", "gemellus inferior"],
           role, .pelvis, .femur, "Rotatori esterni brevi; tengono la testa del femore nell'acetabolo."),
         u("Quadrato del femore", ["quadratus femoris"], role, .pelvis, .femur, "Rotatore esterno e adduttore.")]
    }
    private static func adductors(_ role: MuscleRole, _ note: String) -> [MuscleUnit] {
        [u("Adduttori lungo e breve", ["adductor longus", "adductor brevis"], role, .pelvis, .femur, note),
         u("Grande adduttore", ["adductor magnus", "adductor minimus"], role, .pelvis, .femur, note),
         u("Gracile", ["gracilis"], role, .pelvis, .shank, note),
         u("Pettineo", ["pectineus"], role, .pelvis, .femur, note)]
    }
    private static func erectors(_ role: MuscleRole, side: MotionSide? = nil, _ note: String) -> [MuscleUnit] {
        [u("Erettori della colonna (ileocostale e lunghissimo)", ["iliocostalis lumborum", "longissimus thoracis"],
           role, .pelvis, .thorax, note, side: side, window: 0.05...0.95, bulge: 0.3),
         u("Multifido lombare", ["multifidus lumborum"], role, .pelvis, .l1, note, side: side, window: 0.05...0.95, bulge: 0.2)]
    }
    private static func abdominals(_ role: MuscleRole, _ note: String) -> [MuscleUnit] {
        [u("Retto dell'addome", ["rectus abdominis"], role, .pelvis, .thorax, note, window: 0.05...0.95, bulge: 0.3),
         u("Obliquo esterno", ["external oblique"], role, .pelvis, .thorax, note, window: 0.05...0.95, bulge: 0.2),
         u("Obliquo interno", ["internal oblique"], role, .pelvis, .thorax, note, window: 0.05...0.95, bulge: 0.2)]
    }
    private static func neckExtensors(_ role: MuscleRole, side: MotionSide? = nil, _ note: String) -> [MuscleUnit] {
        [u("Splenio della testa", ["splenius capitis"], role, .thorax, .skull, note, side: side, window: 0.05...0.95, bulge: 0.25),
         u("Semispinale della testa", ["semispinalis capitis"], role, .thorax, .skull, note, side: side, window: 0.05...0.95, bulge: 0.25)]
    }
    private static func scm(_ role: MuscleRole, side: MotionSide? = nil, _ note: String) -> MuscleUnit {
        u("Sternocleidomastoideo", ["sternocleidomastoid"], role, .thorax, .skull, note, side: side, window: 0.05...0.95, bulge: 0.3)
    }

    // MARK: Movimenti

    public static let movements: [Movement] = shoulder + elbow + wrist + hip + knee + ankle + trunk + neck + planned

    private static let rhythm = "Il ritmo scapolo-omerale è reso con un rapporto costante 2:1 fra omero e scapola; la clavicola resta ferma."

    private static let shoulder: [Movement] = {
        let flexors = [
            deltoid("clavicular", "Deltoide, parte clavicolare", .agonist, "Flette il braccio in avanti."),
            u("Grande pettorale, parte clavicolare", ["clavicular part of pectoralis major"], .agonist, .clavicle, .humerus, "Flette il braccio, soprattutto nei primi gradi."),
            u("Coracobrachiale", ["coracobrachialis"], .stabilizer, .scapula, .humerus, "Aiuta la flessione nei primi gradi e adduce il braccio."),
            u("Gran dorsale", ["latissimus dorsi"], .antagonist, .thorax, .humerus, "Estensore: si allunga e frena la flessione."),
            deltoid("spinal", "Deltoide, parte spinale", .antagonist, "Estende il braccio."),
            u("Grande rotondo", ["teres major"], .antagonist, .scapula, .humerus, "Estende e adduce."),
            u("Dentato anteriore", ["serratus anterior"], .stabilizer, .thorax, .scapula, "Ruota la scapola verso l'alto e la tiene contro il torace.", window: 0.05...0.95, bulge: 0.2),
        ] + cuff
        let abductors = [
            deltoid("acromial", "Deltoide, parte acromiale", .agonist, "Motore principale dell'abduzione."),
            u("Sovraspinato", ["supraspinatus"], .agonist, .scapula, .humerus, "Avvia l'abduzione e centra la testa omerale."),
            u("Gran dorsale", ["latissimus dorsi"], .antagonist, .thorax, .humerus, "Adduttore: si allunga."),
            u("Grande pettorale, parte sternocostale", ["sternocostal part of pectoralis major"], .antagonist, .thorax, .humerus, "Adduttore: si allunga."),
            u("Grande rotondo", ["teres major"], .antagonist, .scapula, .humerus, "Adduttore: si allunga."),
            u("Dentato anteriore", ["serratus anterior"], .stabilizer, .thorax, .scapula, "Con il trapezio ruota la scapola verso l'alto.", window: 0.05...0.95, bulge: 0.2),
            u("Trapezio, parti discendente e ascendente", ["descending part of trapezius", "ascending part of trapezius"], .stabilizer, .thorax, .scapula, "Coppia di forze che ruota la scapola verso l'alto.", window: 0.05...0.95, bulge: 0.2),
            u("Sottospinato", ["infraspinatus muscle"], .stabilizer, .scapula, .humerus, "Abbassa la testa omerale contro la trazione del deltoide."),
            u("Sottoscapolare", ["subscapularis"], .stabilizer, .scapula, .humerus, "Abbassa e stabilizza la testa omerale."),
        ]
        // Rotatori a corda: l'inserzione gira con l'omero e la distanza
        // dall'origine dice chi si accorcia e chi si allunga.
        let externals = unwrapped([
            u("Sottospinato", ["infraspinatus muscle"], .agonist, .scapula, .humerus, "Principale rotatore esterno."),
            u("Piccolo rotondo", ["teres minor"], .agonist, .scapula, .humerus, "Rotatore esterno."),
            deltoid("spinal", "Deltoide, parte spinale", .agonist, "Aiuta la rotazione esterna."),
            u("Sottoscapolare", ["subscapularis"], .antagonist, .scapula, .humerus, "Rotatore interno: si allunga."),
            u("Grande pettorale", ["clavicular part of pectoralis major", "sternocostal part of pectoralis major"], .antagonist, .thorax, .humerus, "Rotatore interno: si allunga."),
            u("Gran dorsale", ["latissimus dorsi"], .antagonist, .thorax, .humerus, "Rotatore interno: si allunga."),
            u("Grande rotondo", ["teres major"], .antagonist, .scapula, .humerus, "Rotatore interno: si allunga."),
            u("Sovraspinato", ["supraspinatus"], .stabilizer, .scapula, .humerus, "Centra la testa omerale."),
        ])
        let elbow90 = [JointStep(.elbow, .flexion, 90)]
        return [
            Movement(id: "shoulder-flexion", district: .shoulder, name: "Flessione della spalla",
                     summary: "Il braccio sale in avanti fino sopra la testa. I primi 60° sono quasi solo gleno-omerali; poi la scapola ruota verso l'alto.",
                     joints: "Gleno-omerale e scapolo-toracica (con sterno-clavicolare e acromion-clavicolare).",
                     plane: .sagittal, range: "0–180° (riferimento AAOS). Medie misurate negli adulti: 164–172° (CDC).",
                     sources: ["aaos", "cdc", "inman", "openstax", "neumann"],
                     simplifications: rhythm + " Il braccio sale di 170° rispetto al tronco, restando nel piano sagittale.",
                     steps: [JointStep(.scapulothoracic, .abduction, 55),
                             JointStep(.glenohumeral, .flexion, 170, fixedInSpace: true)],
                     units: flexors, camera: .lateral),
            Movement(id: "shoulder-extension", district: .shoulder, name: "Estensione della spalla",
                     summary: "Il braccio va all'indietro oltre il tronco.",
                     joints: "Gleno-omerale, con lieve inclinazione anteriore della scapola.",
                     plane: .sagittal, range: "0–60° (AAOS); circa 50° negli adulti (Norkin e White).",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "La scapola resta ferma.",
                     steps: [JointStep(.glenohumeral, .flexion, -50)],
                     units: flip(flexors.filter { $0.label != "Dentato anteriore" }, notes: [
                        "Gran dorsale": "Estende, adduce e ruota all'interno il braccio.",
                        "Deltoide, parte spinale": "Estende il braccio.",
                        "Grande rotondo": "Estende il braccio insieme al gran dorsale.",
                        "Deltoide, parte clavicolare": "Flessore: si allunga.",
                        "Grande pettorale, parte clavicolare": "Flessore: si allunga.",
                        "Coracobrachiale": "Flessore: si allunga."]) + triceps(.agonist, "Il capo lungo estende la spalla."),
                     camera: .lateral),
            Movement(id: "shoulder-abduction", district: .shoulder, name: "Abduzione della spalla",
                     summary: "Il braccio si allontana dal fianco e sale di lato. Ogni 3° di movimento, circa 2 sono gleno-omerali e 1 della scapola.",
                     joints: "Gleno-omerale e scapolo-toracica.",
                     plane: .frontal, range: "0–180° (AAOS); 120° circa gleno-omerali, 60° della scapola.",
                     sources: ["aaos", "inman", "kapandji", "openstax"], simplifications: rhythm + " La rotazione esterna dell'omero che libera il trochite sotto l'acromion non è animata.",
                     steps: [JointStep(.scapulothoracic, .abduction, 55), JointStep(.glenohumeral, .abduction, 115)],
                     units: abductors, camera: .anterior),
            Movement(id: "shoulder-adduction", district: .shoulder, name: "Adduzione della spalla",
                     summary: "Dal braccio sollevato di lato a 90° si torna lungo il fianco, contro resistenza.",
                     joints: "Gleno-omerale e scapolo-toracica.",
                     plane: .frontal, range: "Ritorno da 90° a 0°; oltre la linea mediana 30–45° con il braccio davanti al tronco (Kapandji).",
                     sources: ["kapandji", "openstax", "gray"], simplifications: rhythm,
                     base: [JointStep(.scapulothoracic, .abduction, 30), JointStep(.glenohumeral, .abduction, 60)],
                     steps: [JointStep(.scapulothoracic, .abduction, -30), JointStep(.glenohumeral, .abduction, -60)],
                     units: flip(abductors.filter { $0.role != .stabilizer }, notes: [
                        "Gran dorsale": "Adduce con forza il braccio (trazioni, remata).",
                        "Grande pettorale, parte sternocostale": "Adduce e ruota all'interno.",
                        "Grande rotondo": "Adduce insieme al gran dorsale.",
                        "Deltoide, parte acromiale": "Abduttore: si allunga e controlla la discesa.",
                        "Sovraspinato": "Abduttore: si allunga."]) + [
                        u("Romboidi", ["rhomboid major", "rhomboid minor"], .stabilizer, .thorax, .scapula, "Ruotano la scapola verso il basso e la fissano.", window: 0.05...0.95, bulge: 0.2)],
                     camera: .anterior),
            Movement(id: "shoulder-external-rotation", district: .shoulder, name: "Rotazione esterna della spalla",
                     summary: "Con il gomito a 90° lungo il fianco, l'avambraccio si apre verso l'esterno: l'omero ruota sul proprio asse.",
                     joints: "Gleno-omerale.", plane: .transverse, range: "0–90° (AAOS); 60–70° con il braccio lungo il fianco.",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "La scapola resta ferma; nella realtà si adduce a fine corsa.",
                     base: elbow90, steps: [JointStep(.glenohumeral, .rotation, 70)], units: externals, camera: .anterior),
            Movement(id: "shoulder-internal-rotation", district: .shoulder, name: "Rotazione interna della spalla",
                     summary: "Con il gomito a 90°, l'avambraccio si chiude verso l'addome.",
                     joints: "Gleno-omerale.", plane: .transverse, range: "0–70° (AAOS).",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "La scapola resta ferma; l'avambraccio si ferma prima di toccare il tronco.",
                     base: elbow90, steps: [JointStep(.glenohumeral, .rotation, -55)],
                     units: flip(externals, notes: [
                        "Sottoscapolare": "Principale rotatore interno.",
                        "Grande pettorale": "Rotatore interno e adduttore.",
                        "Gran dorsale": "Rotatore interno ed estensore.",
                        "Grande rotondo": "Rotatore interno.",
                        "Sottospinato": "Rotatore esterno: si allunga.",
                        "Piccolo rotondo": "Rotatore esterno: si allunga.",
                        "Deltoide, parte spinale": "Si allunga."]),
                     camera: .anterior),
        ]
    }()

    private static let elbow: [Movement] = {
        let flexion = [
            u("Brachiale", ["brachialis"], .agonist, .humerus, .ulna, "Flessore puro del gomito, in ogni posizione dell'avambraccio.", window: 0.45...0.98),
            biceps(.agonist, "Flette il gomito e supina; più efficace ad avambraccio supinato."),
            u("Brachioradiale", ["brachioradialis"], .agonist, .humerus, .radius, "Flette soprattutto ad avambraccio in posizione intermedia.", window: 0.10...0.80),
        ] + triceps(.antagonist, "Estensore: si allunga e controlla la flessione.")
        let pronation = [
            u("Pronatore rotondo", ["humeral head of pronator teres", "ulnar head of pronator teres"], .agonist, .humerus, .radius, "Prona e aiuta la flessione del gomito.", window: 0.20...0.95),
            u("Pronatore quadrato", ["pronator quadratus"], .agonist, .ulna, .radius, "Avvia la pronazione e tiene unite radio e ulna.", window: 0.05...0.95, bulge: 0.2, wraps: true),
            { var b = biceps(.antagonist, "Il più potente supinatore a gomito flesso: si allunga."); b.wraps = false; return b }(),
            u("Supinatore", ["supinator"], .antagonist, .ulna, .radius, "Supinatore: si allunga.", window: 0.05...0.95, bulge: 0.2, wraps: true),
            u("Brachiale", ["brachialis"], .stabilizer, .humerus, .ulna, "Mantiene il gomito a 90°.", window: 0.45...0.98),
        ]
        let elbow90 = [JointStep(.elbow, .flexion, 90)]
        return [
            Movement(id: "elbow-flexion", district: .elbow, name: "Flessione del gomito",
                     summary: "L'avambraccio si avvicina al braccio attorno all'asse che passa per troclea e capitello omerale.",
                     joints: "Omero-ulnare e omero-radiale.", plane: .sagittal, range: "0–150° (riferimento AAOS). Medie misurate negli adulti: 144–150° (CDC).",
                     sources: ["aaos", "cdc", "openstax", "kapandji"],
                     simplifications: "Asse fisso: la lieve variazione dell'angolo di carico durante la flessione non è resa.",
                     steps: [JointStep(.elbow, .flexion, 145)], units: flexion, camera: .lateral),
            Movement(id: "elbow-extension", district: .elbow, name: "Estensione del gomito",
                     summary: "Dal gomito flesso si torna al braccio disteso: il tricipite tira l'olecrano.",
                     joints: "Omero-ulnare e omero-radiale.", plane: .sagittal, range: "Da 150° a 0° (AAOS); fino a 5–10° di iperestensione in alcune persone.",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "Asse fisso.",
                     base: [JointStep(.elbow, .flexion, 140)], steps: [JointStep(.elbow, .flexion, -140)],
                     units: flip(flexion, notes: [
                        "Tricipite brachiale, capo lungo": "Estende il gomito; attraversa anche la spalla.",
                        "Tricipite brachiale, capi laterale e mediale": "Il capo mediale lavora sempre, il laterale contro resistenza.",
                        "Brachiale": "Flessore: si allunga.", "Bicipite brachiale": "Flessore: si allunga.",
                        "Brachioradiale": "Flessore: si allunga."]) + [
                        u("Anconeo", ["anconeus"], .agonist, .humerus, .ulna, "Aiuta l'estensione e stabilizza il gomito.", window: 0.05...0.95, bulge: 0.2)],
                     camera: .lateral),
            Movement(id: "forearm-pronation", district: .elbow, name: "Pronazione dell'avambraccio",
                     summary: "Il radio ruota attorno all'ulna e la incrocia: il palmo, che guardava in alto, si volta verso il basso.",
                     joints: "Radio-ulnare prossimale e distale.", plane: .transverse, range: "0–80° dalla posizione intermedia (riferimento AAOS). Medie misurate negli adulti: 77–82° (CDC).",
                     sources: ["aaos", "cdc", "kapandji", "openstax"],
                     simplifications: "L'ulna resta ferma; nella realtà la sua testa si sposta di poco lateralmente.",
                     base: elbow90, steps: [JointStep(.radioulnar, .rotation, -150)], units: pronation, camera: .anterolateral),
            Movement(id: "forearm-supination", district: .elbow, name: "Supinazione dell'avambraccio",
                     summary: "Dal palmo in basso si torna al palmo in alto: il radio si rimette parallelo all'ulna.",
                     joints: "Radio-ulnare prossimale e distale.", plane: .transverse, range: "0–80° dalla posizione intermedia (riferimento AAOS). Medie misurate negli adulti: 82–91° (CDC).",
                     sources: ["aaos", "cdc", "kapandji", "openstax"], simplifications: "L'ulna resta ferma.",
                     base: elbow90 + [JointStep(.radioulnar, .rotation, -150)], steps: [JointStep(.radioulnar, .rotation, 150)],
                     units: flip(pronation, notes: [
                        "Bicipite brachiale": "Supinatore potente a gomito flesso (avvitare, girare una chiave).",
                        "Supinatore": "Supina in ogni posizione del gomito.",
                        "Pronatore rotondo": "Pronatore: si allunga.", "Pronatore quadrato": "Pronatore: si allunga."]),
                     camera: .anterolateral),
        ]
    }()

    private static let wrist: [Movement] = {
        let flexion = wrapped([
            u("Flessore radiale del carpo", ["flexor carpi radialis"], .agonist, .humerus, .hand, "Flette il polso e lo inclina verso il radio."),
            u("Flessore ulnare del carpo", ["humeral head of flexor carpi ulnaris", "ulnar head of flexor carpi ulnaris"], .agonist, .humerus, .hand, "Flette il polso e lo inclina verso l'ulna."),
            u("Palmare lungo", ["palmaris longus"], .agonist, .humerus, .hand, "Flessore debole; tende l'aponeurosi palmare."),
            u("Estensori radiali del carpo", ["extensor carpi radialis longus", "extensor carpi radialis brevis"], .antagonist, .humerus, .hand, "Estensori: si allungano."),
            u("Estensore ulnare del carpo", ["extensor carpi ulnaris"], .antagonist, .humerus, .hand, "Estensore: si allunga."),
        ])
        return [
            Movement(id: "wrist-flexion", district: .wrist, name: "Flessione del polso",
                     summary: "Il palmo si piega verso l'avambraccio.",
                     joints: "Radio-carpica e medio-carpica.", plane: .sagittal, range: "0–80° (AAOS).",
                     sources: ["aaos", "norkin", "openstax"],
                     simplifications: "La mano si muove come un blocco unico attorno alla testa del capitato; le dita non si muovono.",
                     steps: [JointStep(.wrist, .flexion, 75)], units: flexion, camera: .lateral),
            Movement(id: "wrist-extension", district: .wrist, name: "Estensione del polso",
                     summary: "Il dorso della mano si piega verso l'avambraccio.",
                     joints: "Radio-carpica e medio-carpica.", plane: .sagittal, range: "0–70° (AAOS).",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "La mano si muove come un blocco unico.",
                     steps: [JointStep(.wrist, .flexion, -65)],
                     units: flip(flexion, notes: [
                        "Estensori radiali del carpo": "Estendono il polso; il breve è il più attivo nella presa.",
                        "Estensore ulnare del carpo": "Estende e inclina verso l'ulna.",
                        "Flessore radiale del carpo": "Flessore: si allunga.", "Flessore ulnare del carpo": "Flessore: si allunga.",
                        "Palmare lungo": "Flessore: si allunga."]),
                     camera: .lateral),
        ]
    }()

    private static let hip: [Movement] = {
        let flexion = [
            u("Ileopsoas (iliaco e grande psoas)", ["iliacus", "psoas major"], .agonist, .pelvis, .femur, "Il più potente flessore dell'anca.", window: 0.35...0.97),
            u("Retto femorale", ["rectus femoris"], .agonist, .pelvis, .patella, "Flette l'anca; è l'unico capo del quadricipite che la attraversa.", window: 0.10...0.90),
            u("Sartorio", ["sartorius"], .agonist, .pelvis, .shank, "Flette, abduce e ruota all'esterno l'anca."),
            u("Tensore della fascia lata", ["tensor fasciae latae"], .agonist, .pelvis, .femur, "Flette e ruota all'interno."),
            u("Grande gluteo", ["gluteus maximus"], .antagonist, .pelvis, .femur, "Estensore: si allunga."),
        ] + hamstrings(.antagonist, "Estensori dell'anca: si allungano; a ginocchio flesso limitano meno.")
        let abduction = [
            u("Medio gluteo", ["gluteus medius"], .agonist, .pelvis, .femur, "Principale abduttore; in appoggio su un piede tiene il bacino orizzontale."),
            u("Piccolo gluteo", ["gluteus minimus"], .agonist, .pelvis, .femur, "Abduce e ruota all'interno."),
            u("Tensore della fascia lata", ["tensor fasciae latae"], .agonist, .pelvis, .femur, "Abduce ad anca flessa."),
        ] + adductors(.antagonist, "Adduttore: si allunga.")
        let external = unwrapped(lateralRotators(.agonist) + [
            u("Grande gluteo", ["gluteus maximus"], .agonist, .pelvis, .femur, "Potente rotatore esterno."),
            u("Piccolo gluteo", ["gluteus minimus"], .antagonist, .pelvis, .femur, "Rotatore interno: si allunga."),
            u("Medio gluteo", ["gluteus medius"], .antagonist, .pelvis, .femur, "Le fibre anteriori ruotano all'interno: si allungano.", bulge: 0.2),
            u("Tensore della fascia lata", ["tensor fasciae latae"], .antagonist, .pelvis, .femur, "Rotatore interno: si allunga."),
        ])
        let knee90 = [JointStep(.knee, .flexion, 90)]
        return [
            Movement(id: "hip-flexion", district: .hip, name: "Flessione dell'anca",
                     summary: "La coscia sale verso il tronco. A ginocchio flesso gli ischiocrurali sono detesi e il movimento è più ampio.",
                     joints: "Coxo-femorale; il ginocchio si flette insieme.", plane: .sagittal,
                     range: "0–120° a ginocchio flesso (riferimento AAOS). Medie misurate negli adulti: 127–134° (CDC).",
                     sources: ["aaos", "cdc", "kapandji", "openstax"],
                     simplifications: "Il bacino resta fermo: la retroversione che accompagna gli ultimi gradi non è animata.",
                     steps: [JointStep(.hip, .flexion, 115), JointStep(.knee, .flexion, 100)], units: flexion, camera: .lateral),
            Movement(id: "hip-extension", district: .hip, name: "Estensione dell'anca",
                     summary: "La coscia va all'indietro oltre la verticale.",
                     joints: "Coxo-femorale.", plane: .sagittal, range: "0–30° (riferimento AAOS). Medie misurate negli adulti: 14–18° (CDC).",
                     sources: ["aaos", "cdc", "norkin", "openstax"], simplifications: "Il bacino resta fermo.",
                     steps: [JointStep(.hip, .flexion, -20)],
                     units: flip(flexion.filter { $0.label != "Sartorio" && $0.label != "Tensore della fascia lata" }, notes: [
                        "Grande gluteo": "Estensore potente: salire le scale, alzarsi, correre.",
                        "Semitendinoso": "Estende l'anca nel cammino.", "Semimembranoso": "Estende l'anca nel cammino.",
                        "Bicipite femorale, capo lungo": "Estende l'anca nel cammino.",
                        "Ileopsoas (iliaco e grande psoas)": "Flessore: si allunga e limita l'estensione.",
                        "Retto femorale": "Flessore: si allunga."]) + [
                        u("Grande adduttore", ["adductor magnus"], .agonist, .pelvis, .femur, "La parte posteriore estende l'anca.")],
                     camera: .lateral),
            Movement(id: "hip-abduction", district: .hip, name: "Abduzione dell'anca",
                     summary: "La coscia si allontana dalla linea mediana.",
                     joints: "Coxo-femorale.", plane: .frontal, range: "0–45° (AAOS).",
                     sources: ["aaos", "norkin", "openstax", "neumann"],
                     simplifications: "Il bacino resta fermo: oltre i 30° nella realtà si inclina.",
                     steps: [JointStep(.hip, .abduction, 42)], units: abduction, camera: .anterior),
            Movement(id: "hip-adduction", district: .hip, name: "Adduzione dell'anca",
                     summary: "Dalla coscia divaricata si torna verso la linea mediana e, con l'anca un po' flessa, la si oltrepassa.",
                     joints: "Coxo-femorale.", plane: .frontal, range: "0–30° oltre la linea mediana (AAOS).",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "Il bacino resta fermo.",
                     base: [JointStep(.hip, .flexion, 20), JointStep(.hip, .abduction, 30)], steps: [JointStep(.hip, .abduction, -50)],
                     units: flip(abduction.filter { $0.label != "Tensore della fascia lata" }, notes: [
                        "Adduttori lungo e breve": "Adducono e aiutano la flessione.",
                        "Grande adduttore": "Il più voluminoso degli adduttori.",
                        "Gracile": "Adduce l'anca e flette il ginocchio.", "Pettineo": "Adduce e flette.",
                        "Medio gluteo": "Abduttore: si allunga.", "Piccolo gluteo": "Abduttore: si allunga."]),
                     camera: .anterior),
            Movement(id: "hip-external-rotation", district: .hip, name: "Rotazione esterna dell'anca",
                     summary: "Il femore ruota verso l'esterno sul proprio asse meccanico: a ginocchio flesso, il piede si sposta verso l'interno.",
                     joints: "Coxo-femorale.", plane: .transverse, range: "0–45° (AAOS).",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "Il bacino resta fermo.",
                     base: knee90, steps: [JointStep(.hip, .rotation, 42)], units: external, camera: .anterior),
            Movement(id: "hip-internal-rotation", district: .hip, name: "Rotazione interna dell'anca",
                     summary: "Il femore ruota verso l'interno: a ginocchio flesso, il piede si sposta verso l'esterno.",
                     joints: "Coxo-femorale.", plane: .transverse, range: "0–45° (AAOS); 35–40° negli adulti.",
                     sources: ["aaos", "cdc", "openstax"], simplifications: "Il bacino resta fermo.",
                     base: knee90, steps: [JointStep(.hip, .rotation, -38)],
                     units: flip(external, notes: [
                        "Piccolo gluteo": "Principale rotatore interno.", "Medio gluteo": "Le fibre anteriori ruotano all'interno.",
                        "Tensore della fascia lata": "Ruota all'interno e flette.",
                        "Grande gluteo": "Rotatore esterno: si allunga.", "Piriforme": "Rotatore esterno: si allunga.",
                        "Otturatori e gemelli": "Rotatori esterni: si allungano.", "Quadrato del femore": "Rotatore esterno: si allunga."]),
                     camera: .anterior),
        ]
    }()

    private static let knee: [Movement] = {
        let flexion = hamstrings(.agonist, "Flette il ginocchio; attraversa anche l'anca.") + [
            u("Bicipite femorale, capo breve", ["short head of biceps femoris"], .agonist, .femur, .shank, "L'unico ischiocrurale che agisce solo sul ginocchio.", window: 0.45...0.97),
            u("Gastrocnemio", ["medial head of gastrocnemius", "lateral head of gastrocnemius"], .stabilizer, .femur, .foot, "Aiuta la flessione del ginocchio.", window: 0.02...0.30, bulge: 0.2),
            u("Gracile e sartorio", ["gracilis", "sartorius"], .stabilizer, .pelvis, .shank, "Flessori accessori (zampa d'oca)."),
            u("Popliteo", ["popliteus"], .stabilizer, .femur, .shank, "Sblocca il ginocchio esteso ruotando la tibia.", window: 0.05...0.95, bulge: 0.2),
        ] + quadriceps(.antagonist, "Estensore: si allunga e controlla la flessione.")
        return [
            Movement(id: "knee-flexion", district: .knee, name: "Flessione del ginocchio",
                     summary: "La gamba si piega all'indietro; la rotula scende nella gola fra i condili femorali.",
                     joints: "Femoro-tibiale e femoro-rotulea.", plane: .sagittal, range: "0–135° (riferimento AAOS). Medie misurate negli adulti: 133–142° (CDC).",
                     sources: ["aaos", "cdc", "kapandji", "openstax"],
                     simplifications: "Asse fisso fra i condili: rotolamento, scivolamento e rotazione automatica della tibia non sono resi.",
                     steps: [JointStep(.knee, .flexion, 130)], units: flexion, camera: .lateral),
            Movement(id: "knee-extension", district: .knee, name: "Estensione del ginocchio",
                     summary: "Dalla gamba piegata si torna alla gamba distesa: il quadricipite tira la tibia attraverso rotula e legamento rotuleo.",
                     joints: "Femoro-tibiale e femoro-rotulea.", plane: .sagittal, range: "Da 135° a 0° (AAOS).",
                     sources: ["aaos", "norkin", "openstax"], simplifications: "Asse fisso fra i condili.",
                     base: [JointStep(.knee, .flexion, 125)], steps: [JointStep(.knee, .flexion, -125)],
                     units: flip(flexion.filter { $0.role != .stabilizer }, notes: [
                        "Retto femorale": "Estende il ginocchio e flette l'anca.",
                        "Vasti (laterale, mediale, intermedio)": "Estensori puri del ginocchio.",
                        "Semitendinoso": "Flessore: si allunga.", "Semimembranoso": "Flessore: si allunga.",
                        "Bicipite femorale, capo lungo": "Flessore: si allunga.", "Bicipite femorale, capo breve": "Flessore: si allunga."]),
                     camera: .lateral),
        ]
    }()

    private static let ankle: [Movement] = {
        let dorsiflexion = wrapped([
            u("Tibiale anteriore", ["tibialis anterior"], .agonist, .shank, .foot, "Principale dorsiflessore; solleva la punta nel passo.", window: 0.45...0.97),
            u("Estensore lungo delle dita", ["extensor digitorum longus"], .agonist, .shank, .foot, "Dorsiflette ed estende le dita.", window: 0.45...0.97),
            u("Estensore lungo dell'alluce", ["extensor hallucis longus"], .agonist, .shank, .foot, "Dorsiflette ed estende l'alluce.", window: 0.45...0.97),
            tricepsSurae(.antagonist, "Flessore plantare: si allunga e limita la dorsiflessione."),
            u("Tibiale posteriore", ["tibialis posterior"], .antagonist, .shank, .foot, "Flessore plantare: si allunga.", window: 0.45...0.97, bulge: 0.15),
        ])
        return [
            Movement(id: "ankle-dorsiflexion", district: .ankle, name: "Dorsiflessione della caviglia",
                     summary: "Il dorso del piede si avvicina alla gamba.",
                     joints: "Tibio-tarsica (talo-crurale).", plane: .sagittal, range: "0–20° (riferimento AAOS). Medie misurate negli adulti: 12–14° (CDC).",
                     sources: ["aaos", "cdc", "openstax"],
                     simplifications: "Asse fisso fra i malleoli; il piede si muove come un blocco unico.",
                     steps: [JointStep(.ankle, .flexion, 20)], units: dorsiflexion, camera: .lateral),
            Movement(id: "ankle-plantarflexion", district: .ankle, name: "Flessione plantare della caviglia",
                     summary: "La punta del piede si abbassa: è la spinta del passo e il sollevarsi sulle punte.",
                     joints: "Tibio-tarsica (talo-crurale).", plane: .sagittal, range: "0–50° (riferimento AAOS). Medie misurate negli adulti: 49–62° (CDC).",
                     sources: ["aaos", "cdc", "openstax"],
                     simplifications: "Asse fisso fra i malleoli; il piede si muove come un blocco unico.",
                     steps: [JointStep(.ankle, .flexion, -45)],
                     units: flip(dorsiflexion, notes: [
                        "Tricipite della sura (gastrocnemio e soleo)": "Motore della flessione plantare, attraverso il tendine di Achille.",
                        "Tibiale posteriore": "Flette e inverte il piede.",
                        "Tibiale anteriore": "Dorsiflessore: si allunga.", "Estensore lungo delle dita": "Si allunga.",
                        "Estensore lungo dell'alluce": "Si allunga."]) + [
                        u("Fibulari lungo e breve", ["fibularis longus", "fibularis brevis"], .stabilizer, .shank, .foot, "Flessori plantari deboli; stabilizzano il piede di lato.", window: 0.45...0.97, bulge: 0.15, wraps: true)],
                     camera: .lateral),
        ]
    }()

    private static let trunk: [Movement] = {
        let flexion = abdominals(.agonist, "Avvicina il torace al bacino.")
            + erectors(.antagonist, "Estensori: si allungano e controllano la discesa del tronco.")
            + [u("Quadrato dei lombi", ["quadratus lumborum"], .stabilizer, .pelvis, .thorax, "Fissa la dodicesima costa e la colonna lombare.", window: 0.05...0.95, bulge: 0.2)]
        return [
            Movement(id: "trunk-flexion", district: .trunk, name: "Flessione del tronco",
                     summary: "Il tronco si piega in avanti: la curva lombare si appiana e si inverte.",
                     joints: "Articolazioni intervertebrali lombari e toraco-lombare.", plane: .sagittal,
                     range: "Colonna toraco-lombare 0–80° (AAOS); lombare circa 60°.",
                     sources: ["aaos", "norkin", "whitepanjabi", "openstax"],
                     simplifications: "Il torace si muove come un blocco: il movimento è ripartito fra le cinque vertebre lombari e la giunzione toraco-lombare. Il bacino resta fermo.",
                     steps: [JointStep(.lumbar, .flexion, 60)], units: flexion, side: nil, camera: .lateral),
            Movement(id: "trunk-extension", district: .trunk, name: "Estensione del tronco",
                     summary: "Il tronco si inarca all'indietro.",
                     joints: "Articolazioni intervertebrali lombari e toraco-lombare.", plane: .sagittal,
                     range: "Colonna toraco-lombare 0–25° (AAOS).",
                     sources: ["aaos", "norkin", "whitepanjabi", "openstax"],
                     simplifications: "Il torace si muove come un blocco; il bacino resta fermo.",
                     steps: [JointStep(.lumbar, .flexion, -25)],
                     units: flip(flexion, notes: [
                        "Erettori della colonna (ileocostale e lunghissimo)": "Estendono la colonna e la sostengono contro la gravità.",
                        "Multifido lombare": "Estende e stabilizza i singoli segmenti.",
                        "Retto dell'addome": "Flessore: si allunga.", "Obliquo esterno": "Si allunga.", "Obliquo interno": "Si allunga."]),
                     side: nil, camera: .lateral),
            Movement(id: "trunk-lateral-flexion", district: .trunk, name: "Inclinazione laterale del tronco (a destra)",
                     summary: "Il tronco si piega di lato: lavorano i muscoli del lato verso cui ci si inclina, quelli opposti si allungano.",
                     joints: "Articolazioni intervertebrali lombari e toraco-lombare.", plane: .frontal,
                     range: "Colonna toraco-lombare 0–35° per lato (AAOS).",
                     sources: ["aaos", "norkin", "openstax"],
                     simplifications: "Il torace si muove come un blocco; la rotazione vertebrale associata non è resa.",
                     steps: [JointStep(.lumbar, .abduction, 30)],
                     units: [
                        u("Quadrato dei lombi destro", ["quadratus lumborum"], .agonist, .pelvis, .thorax, "Inclina la colonna dal proprio lato.", side: .right, window: 0.05...0.95, bulge: 0.3),
                        u("Obliqui dell'addome destri", ["external oblique", "internal oblique"], .agonist, .pelvis, .thorax, "Inclinano il tronco dal proprio lato.", side: .right, window: 0.05...0.95, bulge: 0.2),
                     ] + erectors(.agonist, side: .right, "Contraendosi da un solo lato inclinano la colonna.") + [
                        u("Quadrato dei lombi sinistro", ["quadratus lumborum"], .antagonist, .pelvis, .thorax, "Si allunga.", side: .left, window: 0.05...0.95, bulge: 0.3),
                        u("Obliqui dell'addome sinistri", ["external oblique", "internal oblique"], .antagonist, .pelvis, .thorax, "Si allungano.", side: .left, window: 0.05...0.95, bulge: 0.2),
                     ] + erectors(.antagonist, side: .left, "Si allungano e frenano l'inclinazione."),
                     side: nil, camera: .anterior),
            Movement(id: "trunk-rotation", district: .trunk, name: "Rotazione del tronco (a sinistra)",
                     summary: "Il torace ruota sul bacino. Lavorano in coppia l'obliquo esterno di un lato e l'obliquo interno dell'altro.",
                     joints: "Soprattutto articolazioni intervertebrali toraciche; poco le lombari.", plane: .transverse,
                     range: "Colonna toraco-lombare 0–45° per lato (AAOS); solo 5–10° nel tratto lombare.",
                     sources: ["aaos", "whitepanjabi", "kapandji", "openstax"],
                     simplifications: "Il torace si muove come un blocco: la rotazione, che nella realtà è distribuita fra le dodici vertebre toraciche, qui si concentra alla giunzione toraco-lombare.",
                     steps: [JointStep(.lumbar, .rotation, 38)],
                     units: [
                        u("Obliquo esterno destro", ["external oblique"], .agonist, .pelvis, .thorax, "Ruota il torace verso il lato opposto.", side: .right, window: 0.05...0.95, bulge: 0.2),
                        u("Obliquo interno sinistro", ["internal oblique"], .agonist, .pelvis, .thorax, "Ruota il torace verso il proprio lato.", side: .left, window: 0.05...0.95, bulge: 0.2),
                        u("Obliquo esterno sinistro", ["external oblique"], .antagonist, .pelvis, .thorax, "Si allunga.", side: .left, window: 0.05...0.95, bulge: 0.2),
                        u("Obliquo interno destro", ["internal oblique"], .antagonist, .pelvis, .thorax, "Si allunga.", side: .right, window: 0.05...0.95, bulge: 0.2),
                        u("Multifido lombare", ["multifidus lumborum"], .stabilizer, .pelvis, .l1, "Stabilizza i segmenti lombari durante la rotazione.", window: 0.05...0.95, bulge: 0.2),
                     ],
                     side: nil, camera: .anterior),
        ]
    }()

    private static let neck: [Movement] = {
        let flexion = [
            scm(.agonist, "Contraendosi insieme i due lati flettono il collo."),
            u("Scaleni", ["scalenus anterior", "scalenus medius"], .agonist, .thorax, .c4, "Flettono la colonna cervicale.", window: 0.05...0.95, bulge: 0.2),
            u("Lungo del collo", ["longus colli"], .agonist, .thorax, .c2, "Flessore profondo; appiana la lordosi cervicale.", window: 0.05...0.95, bulge: 0.2),
        ] + neckExtensors(.antagonist, "Estensori: si allungano e sostengono il peso della testa.")
        return [
            Movement(id: "neck-flexion", district: .neck, name: "Flessione del collo",
                     summary: "Il mento scende verso lo sterno.",
                     joints: "Atlanto-occipitale e articolazioni intervertebrali cervicali.", plane: .sagittal,
                     range: "0–45° (AAOS); 40–60° negli adulti.",
                     sources: ["aaos", "norkin", "whitepanjabi", "openstax"],
                     simplifications: "Il movimento è ripartito su otto livelli (occipite–C7) con quote fisse.",
                     steps: [JointStep(.cervical, .flexion, 45)], units: flexion, side: nil, camera: .lateral),
            Movement(id: "neck-extension", district: .neck, name: "Estensione del collo",
                     summary: "La testa si piega all'indietro, lo sguardo sale.",
                     joints: "Atlanto-occipitale e articolazioni intervertebrali cervicali.", plane: .sagittal,
                     range: "0–45° (AAOS); fino a 75° negli adulti giovani.",
                     sources: ["aaos", "norkin", "whitepanjabi", "openstax"],
                     simplifications: "Il movimento è ripartito su otto livelli con quote fisse.",
                     steps: [JointStep(.cervical, .flexion, -45)],
                     units: flip(flexion, notes: [
                        "Splenio della testa": "Estende testa e collo.", "Semispinale della testa": "Il più potente estensore della testa.",
                        "Sternocleidomastoideo": "Flessore del collo: si allunga.", "Scaleni": "Si allungano.", "Lungo del collo": "Si allunga."]) + [
                        u("Trapezio, parte discendente", ["descending part of trapezius"], .agonist, .clavicle, .skull, "A scapola fissa estende testa e collo.", window: 0.05...0.95, bulge: 0.2)],
                     side: nil, camera: .lateral),
            Movement(id: "neck-rotation", district: .neck, name: "Rotazione del collo (a sinistra)",
                     summary: "La testa si volta di lato. Metà del movimento avviene fra atlante ed epistrofeo, attorno al dente.",
                     joints: "Atlanto-assiale e articolazioni intervertebrali cervicali.", plane: .transverse,
                     range: "0–60° per lato (AAOS); fino a 80° negli adulti giovani.",
                     sources: ["aaos", "whitepanjabi", "kapandji", "openstax"],
                     simplifications: "L'inclinazione laterale che accompagna la rotazione nel tratto cervicale basso non è resa.",
                     steps: [JointStep(.cervical, .rotation, 60)],
                     units: [
                        scm(.agonist, side: .right, "Ruota la testa verso il lato opposto."),
                        u("Splenio della testa sinistro", ["splenius capitis"], .agonist, .thorax, .skull, "Ruota la testa verso il proprio lato.", side: .left, window: 0.05...0.95, bulge: 0.25),
                        scm(.antagonist, side: .left, "Si allunga."),
                        u("Splenio della testa destro", ["splenius capitis"], .antagonist, .thorax, .skull, "Si allunga.", side: .right, window: 0.05...0.95, bulge: 0.25),
                        u("Semispinale della testa", ["semispinalis capitis"], .stabilizer, .thorax, .skull, "Sostiene la testa durante la rotazione.", window: 0.05...0.95, bulge: 0.2),
                     ],
                     side: nil, camera: .anterior),
        ]
    }()

    /// Movimenti previsti e non ancora animati: compaiono in elenco come tali.
    private static let plannedItems: [(String, Movement.District, String)] = [
        ("scapula-elevation", .shoulder, "Elevazione e depressione della scapola"),
        ("scapula-protraction", .shoulder, "Protrazione e retrazione della scapola"),
        ("wrist-deviation", .wrist, "Inclinazione radiale e ulnare del polso"),
        ("fingers", .wrist, "Flessione ed estensione delle dita; opposizione del pollice"),
        ("ankle-inversion", .ankle, "Inversione ed eversione del piede (sottoastragalica)"),
        ("toes", .ankle, "Flessione ed estensione delle dita del piede"),
        ("neck-lateral-flexion", .neck, "Inclinazione laterale del collo"),
        ("jaw", .other, "Apertura e chiusura della bocca (temporo-mandibolare)"),
        ("breathing", .other, "Inspirazione ed espirazione (diaframma e intercostali)"),
        ("pelvic-tilt", .other, "Antiversione e retroversione del bacino"),
    ]
    private static let planned: [Movement] = plannedItems.map {
        Movement(id: $0.0, district: $0.1, name: $0.2, status: .planned)
    }

    public static func movement(id: String) -> Movement? { movements.first { $0.id == id } }

    public static var complete: [Movement] { movements.filter { $0.status == .complete } }
}
