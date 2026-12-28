import Foundation

/// Distretto corporeo, come lo dividono le tavole: testa, collo, i tre piani
/// del tronco e i due arti. Serve a isolare una parte del corpo con tutti i
/// sistemi che le appartengono, invece di una struttura alla volta.
///
/// È distinto da `BodyRegion`, che viene dal nome inglese e sbaglia dove il
/// nome inganna ("long head of biceps femoris" non sta nella testa, "maxilla"
/// non sta nell'ascella). I distretti si calcolano dalla geometria con
/// `a3dtool districts` e si leggono da `districts.json`.
public enum BodyDistrict: String, CaseIterable, Codable, Sendable, Identifiable {
    case head, neck, thorax, abdomen, pelvis, upperLimb, lowerLimb

    public var id: String { rawValue }

    public var italianName: String {
        switch self {
        case .head:      return "Testa"
        case .neck:      return "Collo"
        case .thorax:    return "Torace"
        case .abdomen:   return "Addome"
        case .pelvis:    return "Pelvi"
        case .upperLimb: return "Arto superiore"
        case .lowerLimb: return "Arto inferiore"
        }
    }

    public var englishName: String {
        switch self {
        case .head:      return "Head"
        case .neck:      return "Neck"
        case .thorax:    return "Thorax"
        case .abdomen:   return "Abdomen"
        case .pelvis:    return "Pelvis"
        case .upperLimb: return "Upper limb"
        case .lowerLimb: return "Lower limb"
        }
    }

    public var isLimb: Bool { self == .upperLimb || self == .lowerLimb }

    /// Il tronco come gruppo: torace, addome e pelvi insieme.
    public static let trunk: Set<BodyDistrict> = [.thorax, .abdomen, .pelvis]

    /// Distretto di un osso dal suo nome inglese nel dataset. Solo nomi
    /// d'osso veri: ciò che il dataset mette nello scheletro senza esserlo
    /// (lobi cerebrali, tarsi palpebrali, vie lacrimali) restituisce nil e
    /// non fa da riferimento. I cingoli stanno con ciò che si guarda insieme
    /// nelle tavole: scapola e clavicola con l'arto superiore, le ossa
    /// dell'anca con la pelvi.
    public static func bone(named name: String) -> BodyDistrict? {
        let n = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        if has("lobe", "lobule", "lacrimal lake", "lacrimal canaliculus", "tarsal plate") { return nil }
        if has("cervical vertebra") || n == "atlas" || n == "axis" || n == "hyoid bone" { return .neck }
        if has("thoracic vertebra", " rib", "sternum", "manubrium", "xiphoid", "costal cartilage") || n.hasSuffix("rib") {
            return .thorax
        }
        if has("lumbar vertebra") { return .abdomen }
        if has("sacrum", "coccyx", "hip bone") { return .pelvis }
        if has("clavicle", "scapula", "humerus", "radius", "ulna", "capitate", "hamate", "lunate",
               "pisiform", "scaphoid", "trapezium", "trapezoid", "triquetral", "metacarpal", "finger",
               "thumb", "sesamoid bone of left hand", "sesamoid bone of right hand") {
            return .upperLimb
        }
        if has("femur", "patella", "tibia", "fibula", "talus", "calcaneus", "cuboid", "cuneiform",
               "navicular", "metatarsal", "toe", "sesamoid bone of left foot", "sesamoid bone of right foot") {
            return .lowerLimb
        }
        if has("frontal bone", "parietal bone", "occipital bone", "temporal bone", "sphenoid", "ethmoid",
               "zygomatic", "maxilla", "mandible", "nasal bone", "nasal concha", "lacrimal bone",
               "palatine bone", "vomer", "malleus", "incus", "stapes") {
            return .head
        }
        return nil
    }
}

public enum BodySide: String, Codable, Sendable, Hashable {
    case left = "L", right = "R", both = ""
}

/// Distretto e lato di ogni struttura, per identificativo. Il lato conta
/// negli arti: si isola un braccio, non due.
public struct DistrictMap: Codable, Sendable {
    public struct Entry: Codable, Sendable, Hashable {
        public var district: BodyDistrict
        public var side: BodySide
        public init(district: BodyDistrict, side: BodySide) {
            self.district = district; self.side = side
        }
    }

    public var dataset: String
    /// Distretto principale: quello della scheda e del conteggio.
    public var entries: [String: Entry]
    /// Altri distretti in cui la struttura compare. Un muscolo che passa da
    /// una parte del corpo all'altra (gran pettorale fra torace e braccio,
    /// trapezio fra collo, dorso e spalla, erettori fra torace e addome) si
    /// vede intero in ognuna, come nelle tavole, invece di mancare da una e
    /// lasciare nell'altra tendini che finiscono nel vuoto. Facoltativo: le
    /// mappe e le app precedenti non lo conoscono.
    public var extra: [String: [Entry]]?

    public init(dataset: String, entries: [String: Entry], extra: [String: [Entry]]? = nil) {
        self.dataset = dataset; self.entries = entries; self.extra = extra
    }

    /// Tutti i distretti di una struttura, il principale per primo.
    public func places(of conceptID: String) -> [Entry] {
        guard let main = entries[conceptID] else { return [] }
        return [main] + (extra?[conceptID] ?? [])
    }

    public static let fileName = "districts.json"

    /// La mappa installata accanto al dataset, se c'è; altrimenti quella
    /// distribuita con l'app.
    public static func load(dataset id: String) -> DistrictMap? {
        for data in DatasetResource.candidates("districts", dataset: id) {
            if let map = try? JSONDecoder().decode(DistrictMap.self, from: data), map.dataset == id {
                return map
            }
        }
        return nil
    }
}

/// Ciò che si sceglie toccando la figura: un distretto, il tronco intero o un
/// arto di un lato.
public struct DistrictChoice: Hashable, Identifiable, Sendable {
    public var districts: Set<BodyDistrict>
    public var side: BodySide
    public var id: String

    public init(_ districts: Set<BodyDistrict>, side: BodySide = .both, id: String) {
        self.districts = districts; self.side = side; self.id = id
    }

    public static let head = DistrictChoice([.head], id: "head")
    public static let neck = DistrictChoice([.neck], id: "neck")
    public static let trunk = DistrictChoice(BodyDistrict.trunk, id: "trunk")
    public static let thorax = DistrictChoice([.thorax], id: "thorax")
    public static let abdomen = DistrictChoice([.abdomen], id: "abdomen")
    public static let pelvis = DistrictChoice([.pelvis], id: "pelvis")
    public static let rightUpperLimb = DistrictChoice([.upperLimb], side: .right, id: "upperLimb.R")
    public static let leftUpperLimb = DistrictChoice([.upperLimb], side: .left, id: "upperLimb.L")
    public static let rightLowerLimb = DistrictChoice([.lowerLimb], side: .right, id: "lowerLimb.R")
    public static let leftLowerLimb = DistrictChoice([.lowerLimb], side: .left, id: "lowerLimb.L")

    public static let all: [DistrictChoice] = [
        .head, .neck, .trunk, .thorax, .abdomen, .pelvis,
        .rightUpperLimb, .leftUpperLimb, .rightLowerLimb, .leftLowerLimb,
    ]

    public var italianName: String {
        if districts == BodyDistrict.trunk { return "Tronco" }
        guard let d = districts.first else { return "" }
        switch side {
        case .right: return d.italianName + " destro"
        case .left:  return d.italianName + " sinistro"
        case .both:  return d.italianName
        }
    }

    /// Vero se la struttura appartiene alla scelta. Un arto di un lato
    /// esclude le mesh che il dataset stende su entrambi i lati, come le reti
    /// digitali delle due mani: se ne vedrebbe un pezzo staccato dall'altra
    /// parte del corpo.
    public func contains(_ e: DistrictMap.Entry) -> Bool {
        guard districts.contains(e.district) else { return false }
        return side == .both || e.side == side
    }

    /// Vero se almeno uno dei distretti della struttura appartiene alla scelta.
    public func contains(any places: [DistrictMap.Entry]) -> Bool {
        places.contains { contains($0) }
    }
}

/// Piani delle giunzioni muscolo-tendinee, per struttura: normale rivolta
/// verso il tendine e distanza dall'origine, in millimetri. Un ventre ne ha
/// uno per tendine separato, un tendine uno solo. Li calcola `a3dtool
/// junctions` dai vertici che tendine e ventre condividono sul taglio.
public struct JunctionMap: Codable, Sendable {
    public var dataset: String
    public var entries: [String: [[Float]]]

    public init(dataset: String, entries: [String: [[Float]]]) {
        self.dataset = dataset; self.entries = entries
    }

    public static func load(dataset id: String) -> JunctionMap? {
        for data in DatasetResource.candidates("junctions", dataset: id) {
            if let map = try? JSONDecoder().decode(JunctionMap.self, from: data), map.dataset == id {
                return map
            }
        }
        return nil
    }
}
