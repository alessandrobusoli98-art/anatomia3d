import Foundation
import AnatomyCore

/// Classificazione di una struttura in sistema anatomico, regione e lateralità.
///
/// Il metodo segue la grammatica della nomenclatura anatomica invece di cercare
/// una parola qualsiasi nel nome: in un termine come "anterior inferior
/// cerebellar artery" la natura della struttura è data dal sostantivo
/// principale ("artery"), non dai modificatori ("cerebellar"). Per i termini
/// della forma "A di B" il sostantivo principale è A, salvo quando A è una
/// parola generica (branch, part, head, trunk, set…): in quel caso vale B,
/// perché un "ramo dell'arteria radiale" resta un'arteria.
///
/// Tutto si basa sulla terminologia già presente nel dataset: nessuna
/// informazione anatomica viene inventata. Ciò che nessuna regola riconosce
/// resta `unclassified` ed è mostrato come tale in interfaccia.
public enum AnatomyClassifier {

    // MARK: Lessico dei termini

    /// Termini che identificano il tipo di struttura. Le voci composte vanno
    /// prima delle semplici: "maxillary sinus" è un seno paranasale, non un
    /// seno venoso.
    static let lexicon: [(system: AnatomySystem, terms: [String])] = [
        (.respiratory, ["maxillary sinus", "frontal sinus", "ethmoidal sinus", "sphenoidal sinus",
                        "paranasal sinus", "piriform sinus", "nasal cavity", "nasal septum",
                        "lung", "lungs", "bronchus", "bronchi", "bronchiole", "trachea", "larynx",
                        "pleura", "alveolus", "alveoli", "epiglottis", "pharynx", "nasopharynx", "oropharynx", "laryngopharynx", "choana", "nostril",
                        "conus elasticus", "vestibular fold", "vocal fold", "bronchial tree",
                        "bronchial", "lingular bronchial tree", "segmental bronchial tree"]),
        (.venous, ["vena cava", "coronary sinus", "sagittal sinus", "cavernous sinus",
                   "transverse sinus", "sigmoid sinus", "petrosal sinus", "straight sinus",
                   "occipital sinus", "sphenoparietal sinus", "intercavernous sinus",
                   "confluence of sinuses", "venous sinus", "dural venous sinus",
                   "vein", "veins", "venule", "venules", "venous plexus", "venous arch",
                   "venous network", "venous tree", "jugular vein"]),
        (.arterial, ["aorta", "artery", "arteries", "arteriole", "arterioles", "arterial arch",
                     "arterial circle", "arterial tree", "carotid", "brachiocephalic trunk",
                     "celiac trunk", "coeliac trunk", "pulmonary trunk", "thyrocervical trunk",
                     "costocervical trunk", "lumbocostal trunk", "linguofacial trunk",
                     "lingual trunk", "arterial anastomosis"]),
        // Prima dello scheletro, che riconosce «occipital», «parietal»,
        // «lacrimal» e «tarsal» come ossa: nell'atlante r22 un lobo occipitale,
        // un lobulo parietale, i canalicoli lacrimali e i tarsi palpebrali
        // erano finiti fra le ossa.
        (.sense, ["lacrimal canaliculus", "lacrimal lake", "tarsal plate"]),
        (.nervous, ["occipital lobe", "parietal lobe", "parietal lobule", "frontal lobe", "temporal lobe"]),
        (.nervous, ["nerve", "nerves", "nerve trunk", "nervous plexus", "ganglion", "ganglia",
                    "brain", "forebrain", "midbrain", "hindbrain", "cerebrum", "cerebellum",
                    "spinal cord", "medulla oblongata", "pons", "thalamus", "hypothalamus",
                    "epithalamus", "subthalamus", "telencephalon", "diencephalon", "mesencephalon",
                    "metencephalon", "myelencephalon", "cerebral hemisphere", "cerebellar hemisphere",
                    "corpus callosum", "fornix", "commissure", "nucleus", "nuclei", "cortex",
                    "gyrus", "sulcus", "white matter", "gray matter", "grey matter", "dura mater",
                    "arachnoid mater", "pia mater", "choroid plexus", "optic chiasm", "optic tract",
                    "peduncle", "colliculus", "lemniscus", "funiculus", "tegmentum", "habenula",
                    "tuber cinereum", "pituitary gland", "hypophysis", "infundibulum of hypophysis",
                    "septum pellucidum", "septum of telencephalon", "amygdala", "hippocampus",
                    "putamen", "pallidum", "claustrum", "insula", "caudate nucleus",
                    "internal capsule", "external capsule", "ventricle of brain", "central canal",
                    "cauda equina", "filum terminale", "cranial nerve", "spinal nerve",
                    "interpeduncular fossa", "interventricular foramen", "cerebral aqueduct",
                    "fourth ventricle", "third ventricle", "lateral ventricle"]),
        (.cardiac, ["heart", "atrium", "ventricle of heart", "myocardium", "endocardium",
                    "pericardium", "cardiac valve", "valve", "cusp", "leaflet", "papillary muscle",
                    "chordae tendineae", "interatrial septum", "interventricular septum",
                    "trabecula carnea", "sinuatrial node", "atrioventricular node", "ventricle"]),
        // Le aponeurosi stanno con i tendini: sono lamine tendinee, si vedono
        // con i muscoli e se ne vanno con il gradino «senza tendini».
        (.tendon, ["tendon", "tendons", "tendinous intersection", "common tendinous ring",
                   "tendinous ring", "tendinous arch of levator ani", "aponeurosis", "linea alba",
                   "iliotibial tract"]),
        (.ligament, ["ligament", "ligaments", "ligamentum", "retinaculum",
                     "interosseous membrane", "raphe", "vocal ligament",
                     "tendinous arch", "annular ligament", "fascia", "septum intermusculare"]),
        (.cartilage, ["cartilage", "cartilages", "intervertebral disk", "intervertebral disc",
                      "meniscus", "labrum", "costal cartilage", "cricoid", "thyroid cartilage",
                      "arytenoid cartilage", "corniculate cartilage", "cuneiform cartilage",
                      "septal cartilage", "alar cartilage", "tracheal cartilage"]),
        (.skeletal, ["bone", "bones", "vertebra", "vertebrae", "vertebral column", "rib", "ribs",
                     "skull", "cranium", "mandible", "maxilla", "sternum", "manubrium",
                     "xiphoid process", "clavicle", "scapula", "humerus", "radius", "ulna",
                     "carpal", "carpus", "metacarpal", "phalanx", "phalanges", "femur", "tibia",
                     "fibula", "patella", "tarsal", "tarsus", "metatarsal", "ilium", "ischium",
                     "pubis", "hip bone", "sacrum", "coccyx", "occipital", "parietal", "temporal",
                     "frontal", "ethmoid", "sphenoid", "zygomatic", "palatine", "vomer", "nasal",
                     "lacrimal", "hyoid", "calcaneus", "talus", "navicular", "cuboid", "cuneiform",
                     "scaphoid", "lunate", "triquetrum", "pisiform", "trapezium", "trapezoid",
                     "capitate", "hamate", "atlas", "axis", "sesamoid", "ossicle", "malleus",
                     "incus", "stapes", "acetabulum", "glenoid", "olecranon", "sacral canal"]),
        (.muscular, ["muscle", "muscles", "musculus", "diaphragm", "sphincter", "soleus",
                     "gastrocnemius", "biceps", "triceps", "quadriceps", "deltoid", "pectoralis",
                     "trapezius", "latissimus dorsi", "gluteus", "rectus", "vastus", "sartorius",
                     "gracilis", "pectineus", "psoas", "iliacus", "adductor", "abductor", "flexor",
                     "extensor", "supinator", "pronator", "opponens", "lumbrical", "lumbricals",
                     "interosseus", "interossei", "palmaris", "plantaris", "popliteus",
                     "semitendinosus", "semimembranosus", "tibialis", "fibularis", "peroneus",
                     "piriformis", "obturator internus", "obturator externus", "quadratus",
                     "supraspinatus", "infraspinatus", "subscapularis", "teres major", "teres minor",
                     "brachialis", "brachioradialis", "coracobrachialis", "anconeus", "subclavius",
                     "serratus", "rhomboid", "splenius", "longissimus", "iliocostalis", "multifidus",
                     "spinalis", "semispinalis", "rotatores", "levator", "levatores", "depressor",
                     "tensor", "constrictor", "scalenus", "sternocleidomastoid", "omohyoid",
                     "sternohyoid", "sternothyroid", "thyrohyoid", "mylohyoid", "geniohyoid",
                     "stylohyoid", "digastric", "platysma", "masseter", "temporalis", "pterygoid",
                     "buccinator", "orbicularis", "zygomaticus", "occipitofrontalis", "risorius",
                     "mentalis", "procerus", "nasalis", "corrugator", "stapedius", "genioglossus",
                     "hyoglossus", "styloglossus", "palatoglossus", "salpingopharyngeus",
                     "cricothyroid", "arytenoid muscle", "thyroarytenoid", "cricoarytenoid",
                     "coccygeus", "puborectalis", "pubococcygeus", "iliococcygeus", "bulbospongiosus",
                     "ischiocavernosus", "cremaster", "dartos", "obliquus", "transversus",
                     "intercostal", "subcostal", "epicranius", "auricularis", "uvular muscle",
                     "articularis genus", "intertransversarii", "interspinales", "longus colli",
                     "longus capitis", "iliopsoas", "supinator muscle"]),
        (.digestive, ["esophagus", "oesophagus", "stomach", "duodenum", "jejunum", "ileum",
                      "cecum", "caecum", "colon", "rectum", "anus", "anal canal", "appendix",
                      "liver", "gallbladder", "bile duct", "biliary tree", "hepatic duct",
                      "cystic duct", "pancreas", "pancreatic duct", "salivary gland", "parotid gland",
                      "submandibular gland", "sublingual gland", "tongue", "tooth", "teeth",
                      "gingiva", "palate", "lip", "oral cavity", "mesentery", "omentum",
                      "peritoneum", "intestine", "pylorus", "cardia", "fundus of stomach",
                      "uvula", "ileocecal junction", "hepatic flexure", "splenic flexure",
                      "hepatovenous segment", "hepatic segment", "hepatic biliary tree",
                      "sigmoid colon", "duct of liver", "biliary duct"]),
        (.urogenital, ["kidney", "renal pelvis", "ureter", "urinary bladder", "bladder", "urethra",
                       "prostate", "testis", "epididymis", "deferent duct", "vas deferens",
                       "seminal vesicle", "penis", "scrotum", "ovary", "uterus", "uterine tube",
                       "vagina", "cervix of uterus", "endometrium", "clitoris", "perineum",
                       "ejaculatory duct", "spermatic cord", "renal calyx"]),
        (.endocrine, ["thyroid gland", "parathyroid gland", "adrenal gland", "suprarenal gland",
                      "pineal gland", "thymus", "pancreatic islet"]),
        (.lymphatic, ["lymph node", "lymph nodes", "lymphatic vessel", "lymphatic duct",
                      "thoracic duct", "cisterna chyli", "tonsil", "spleen"]),
        (.sense, ["eyeball", "eye", "cornea", "retina", "lens", "iris", "sclera", "choroid",
                  "vitreous body", "conjunctiva", "eyelid", "eyebrow", "lacrimal gland",
                  "lacrimal sac", "nasolacrimal duct", "ear", "auricle of ear", "cochlea",
                  "vestibule of ear", "tympanic membrane", "semicircular canal", "bony labyrinth",
                  "membranous labyrinth", "external acoustic meatus", "auditory tube",
                  "ciliary body", "anterior chamber", "posterior chamber", "optic disc"]),
        (.integument, ["skin", "epidermis", "dermis", "hair", "hairs", "nail", "subcutaneous tissue",
                       "mammary gland", "nipple", "areola", "breast"]),
        (.joint, ["joint", "joints", "articulation", "synovial membrane", "bursa", "symphysis",
                  "suture", "articular capsule", "articular disc"]),
    ]

    /// Parole che non indicano il tipo di struttura: in "A di B" fanno
    /// ricadere la decisione su B.
    static let genericHeads: Set<String> = [
        "branch", "branches", "part", "parts", "portion", "segment", "segments", "head", "heads",
        "belly", "bellies", "tributary", "tributaries", "root", "roots", "division", "divisions",
        "set", "group", "zone", "region", "body", "arch", "lobe", "lobes", "apex", "base", "wall",
        "cavity", "surface", "margin", "border", "angle", "neck", "shaft", "trunk", "ramus",
        "rami", "layer", "sheath", "fold", "process", "tip", "end", "half", "third", "quarter",
        "side", "side of", "anastomosis", "network", "plexus", "bed", "field", "space", "canal",
        "foramen", "opening", "orifice", "recess", "junction", "node", "crus", "horn", "cornu",
        "segment of", "cusp of",
    ]

    // MARK: Normalizzazione

    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
        for w in ["right ", "left "] {
            t = t.replacingOccurrences(of: w, with: "")
        }
        t = t.replacingOccurrences(of: "-", with: " ")
        return t.split(separator: " ").joined(separator: " ")
    }

    /// Cerca un termine del lessico nella frase, dando la precedenza ai termini
    /// composti e poi al sostantivo più a destra (il principale in inglese).
    /// Tronca i complementi di destinazione: in "ramo dell'arteria X al giro Y"
    /// la struttura è l'arteria, non il giro.
    static func trimComplements(_ phrase: String) -> String {
        var out = phrase
        for sep in [" to ", " from ", " into ", " toward ", " towards ", " for ", " with ", " through "] {
            if let r = out.range(of: sep) { out = String(out[out.startIndex..<r.lowerBound]) }
        }
        return out
    }

    static func lexicalSystem(ofPhrase rawPhrase: String) -> AnatomySystem? {
        let phrase = trimComplements(rawPhrase)
        let words = phrase.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return nil }

        // 1. termini composti presenti nella frase
        for entry in lexicon {
            for term in entry.terms where term.contains(" ") {
                if phrase.contains(term) { return entry.system }
            }
        }
        // 2. sostantivo principale: si scorre da destra verso sinistra
        for word in words.reversed() {
            if genericHeads.contains(word) { continue }
            for entry in lexicon {
                if entry.terms.contains(word) { return entry.system }
            }
        }
        return nil
    }

    /// Risolve un termine della forma "A of B" scegliendo il sostantivo che
    /// determina davvero la natura della struttura.
    static func resolve(_ rawPhrase: String, depth: Int = 0) -> AnatomySystem? {
        guard depth < 6 else { return nil }
        let phrase = trimComplements(rawPhrase)
        if let range = phrase.range(of: " of ") {
            let head = String(phrase[phrase.startIndex..<range.lowerBound])
            let rest = String(phrase[range.upperBound...])
            let headWords = head.split(separator: " ").map(String.init)
            let headIsGeneric = headWords.last.map { genericHeads.contains($0) } ?? true
            if !headIsGeneric, let s = lexicalSystem(ofPhrase: head) { return s }
            if let s = resolve(rest, depth: depth + 1) { return s }
            return lexicalSystem(ofPhrase: head)
        }
        return lexicalSystem(ofPhrase: phrase)
    }

    /// `name` è il nome della struttura, `ancestorNames` i nomi dei concetti
    /// genitori, usati solo quando il nome non basta.
    public static func system(name: String, ancestorNames: [String] = []) -> AnatomySystem {
        if let s = resolve(normalize(name)) { return s }
        for a in ancestorNames {
            if let s = resolve(normalize(a)) { return s }
        }
        return .unclassified
    }

    // MARK: Regione corporea

    struct RegionRule {
        let region: BodyRegion
        let pattern: NSRegularExpression
        init(_ r: BodyRegion, _ p: String) {
            region = r
            pattern = try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
        }
    }

    static let regionRules: [RegionRule] = [
        RegionRule(.upperLimb, #"shoulder|axilla|axillary|\barm\b|brachi|forearm|antebrachi|\bhand\b|humerus|humeral|\bradius\b|radial|ulna|ulnar|carpal|carpus|metacarp|digit of hand|finger|thumb|pollicis|palmar|palm of|deltoid|biceps brachii|triceps brachii|scapula|scapular|clavicle|clavicular|supraspinatus|infraspinatus|subscapularis|olecranon|cubital|interossei of hand|lumbricals of hand"#),
        RegionRule(.lowerLimb, #"\bhip\b|thigh|\bleg\b|\bfoot\b|femur|femoral|tibia|tibial|fibula|fibular|patella|tarsal|tarsus|metatars|\btoe\b|hallucis|hallux|plantar|popliteal|crural|gastrocnemius|soleus|quadriceps|hamstring|gluteus|gluteal|calcaneus|calcaneal|talus|navicular|cuboid|sural|saphenous|obturator|digit of foot"#),
        RegionRule(.head,      #"\bhead\b|skull|cranial|cranium|\bface\b|facial|orbit|orbital|nasal|\boral\b|mandib|maxilla|temporal|occipital|parietal|frontal|brain|cerebr|cerebell|\beye\b|eyeball|\bear\b|tongue|palate|tooth|teeth|scalp|zygomat|pterygo|masseter|temporalis|sphenoid|ethmoid|vomer|pharyn|tympan|cochlea|lacrimal|pituitary|hypophysis|meninx|dura|auricul|buccal|labial|lingual|mental|submental|thalam|pons|midbrain|medulla oblongata"#),
        RegionRule(.neck,      #"\bneck\b|cervic|thyroid|larynx|laryngeal|hyoid|carotid|jugular|sternocleidomastoid|scalene|scalenus|trachea|platysma|omohyoid|suprahyoid|infrahyoid|subclavian|vertebral artery"#),
        RegionRule(.thorax,    #"thorax|thoracic|\brib\b|sternum|sternal|lung|pleura|heart|cardiac|atrium|ventricle of heart|mediastin|bronch|intercostal|pectoral|breast|mammary|azygos|aorta|esophagus|oesophagus|diaphragm|internal thoracic|latissimus|serratus|coronary|pulmonary"#),
        RegionRule(.abdomen,   #"abdomen|abdominal|stomach|liver|hepatic|spleen|splenic|pancrea|kidney|renal|duoden|jejun|ileum|cecum|caecum|colon|lumbar|psoas|mesenter|omentum|periton|suprarenal|adrenal|gastric|celiac|coeliac|portal|biliary|gallbladder|appendix"#),
        RegionRule(.pelvis,    #"pelvi|sacrum|sacral|ilium|iliac|ischium|ischial|pubis|pubic|bladder|rectum|anal|uter|ovar|prostat|perineum|vagina|testis|scrotum|penis|coccyx|piriformis|hypogastric|deferent|seminal"#),
        RegionRule(.back,      #"\bback\b|vertebra|vertebral column|spinal|erector spinae|multifidus|semispinalis|longissimus|iliocostalis|interspinal|intertransvers|trapezius|rhomboid|levator scapulae|splenius|serratus posterior|nuchal|intervertebral"#),
        RegionRule(.wholeBody, #"\bbody\b|whole|\bskin\b|integument|skeleton|systemic"#),
    ]

    private static func matches(_ rx: NSRegularExpression, _ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        return rx.firstMatch(in: s, options: [], range: NSRange(s.startIndex..., in: s)) != nil
    }

    public static func region(name: String, ancestorNames: [String] = []) -> BodyRegion {
        for rule in regionRules where matches(rule.pattern, name) { return rule.region }
        for rule in regionRules {
            for a in ancestorNames where matches(rule.pattern, a) { return rule.region }
        }
        return .unknown
    }

    private static let rightRX = try! NSRegularExpression(pattern: #"(^|\W)right(\W|$)"#, options: [.caseInsensitive])
    private static let leftRX = try! NSRegularExpression(pattern: #"(^|\W)left(\W|$)"#, options: [.caseInsensitive])

    public static func laterality(name: String) -> Laterality {
        if matches(rightRX, name) { return .right }
        if matches(leftRX, name) { return .left }
        return .unpaired
    }
}
