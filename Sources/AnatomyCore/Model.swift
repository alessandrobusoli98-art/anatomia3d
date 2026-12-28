import Foundation

/// Sistema anatomico. Il valore grezzo è stabile: viene scritto nel pack binario
/// e nel database, quindi nuovi casi vanno aggiunti alla fine.
public enum AnatomySystem: UInt32, CaseIterable, Codable, Sendable {
    case unclassified = 0
    case skeletal = 1
    case muscular = 2
    case tendon = 3
    case ligament = 4
    case cartilage = 5
    case joint = 6
    case nervous = 7
    case arterial = 8
    case venous = 9
    case cardiac = 10
    case respiratory = 11
    case digestive = 12
    case urogenital = 13
    case endocrine = 14
    case lymphatic = 15
    case sense = 16
    case integument = 17
    /// Impronte di origine e inserzione dei muscoli sulle ossa.
    case attachment = 18

    public var italianName: String {
        switch self {
        case .unclassified: return "Non classificato"
        case .skeletal:     return "Scheletro"
        case .muscular:     return "Muscoli"
        case .tendon:       return "Tendini"
        case .ligament:     return "Legamenti"
        case .cartilage:    return "Cartilagini"
        case .joint:        return "Articolazioni"
        case .nervous:      return "Sistema nervoso"
        case .arterial:     return "Arterie"
        case .venous:       return "Vene"
        case .cardiac:      return "Cuore"
        case .respiratory:  return "Apparato respiratorio"
        case .digestive:    return "Apparato digerente"
        case .urogenital:   return "Apparato urogenitale"
        case .endocrine:    return "Sistema endocrino"
        case .lymphatic:    return "Sistema linfatico"
        case .sense:        return "Organi di senso"
        case .integument:   return "Cute e tessuti superficiali"
        case .attachment:   return "Inserzioni"
        }
    }

    /// Nome inglese del sistema: il sito è bilingue e gli assistenti
    /// rispondono nella lingua di chi chiede.
    public var englishName: String {
        switch self {
        case .unclassified: return "Unclassified"
        case .skeletal:     return "Skeletal system"
        case .muscular:     return "Muscular system"
        case .tendon:       return "Tendons"
        case .ligament:     return "Ligaments"
        case .cartilage:    return "Cartilage"
        case .joint:        return "Joints"
        case .nervous:      return "Nervous system"
        case .arterial:     return "Arteries"
        case .venous:       return "Veins"
        case .cardiac:      return "Heart"
        case .respiratory:  return "Respiratory system"
        case .digestive:    return "Digestive system"
        case .urogenital:   return "Urogenital system"
        case .endocrine:    return "Endocrine system"
        case .lymphatic:    return "Lymphatic system"
        case .sense:        return "Sense organs"
        case .integument:   return "Skin and superficial tissues"
        case .attachment:   return "Muscle attachments"
        }
    }

    public var symbolName: String {
        switch self {
        case .skeletal:     return "figure.stand"
        case .muscular:     return "figure.arms.open"
        case .tendon:       return "point.topleft.down.to.point.bottomright.curvepath"
        case .ligament:     return "link"
        case .cartilage:    return "circle.dashed"
        case .joint:        return "circle.circle"
        case .nervous:      return "brain.head.profile"
        case .arterial:     return "arrow.triangle.branch"
        case .venous:       return "arrow.triangle.merge"
        case .cardiac:      return "heart.fill"
        case .respiratory:  return "lungs.fill"
        case .digestive:    return "fork.knife"
        case .urogenital:   return "drop.fill"
        case .endocrine:    return "circle.hexagongrid.fill"
        case .lymphatic:    return "allergens"
        case .sense:        return "eye.fill"
        case .integument:   return "hand.raised.fill"
        case .attachment:   return "smallcircle.filled.circle"
        case .unclassified: return "questionmark.circle"
        }
    }

    /// Colore base (sRGB lineare-ish, usato direttamente dallo shader).
    public var baseColor: (Float, Float, Float) {
        switch self {
        case .skeletal:     return (0.925, 0.906, 0.843)
        case .muscular:     return (0.690, 0.330, 0.310)   // rosa carne dei modelli fotorealistici
        case .tendon:       return (0.930, 0.905, 0.860)   // perla
        case .ligament:     return (0.890, 0.855, 0.769)   // beige perla, vicino ai tendini
        case .cartilage:    return (0.776, 0.831, 0.851)
        case .joint:        return (0.690, 0.745, 0.780)
        case .nervous:      return (0.945, 0.843, 0.337)
        case .arterial:     return (0.796, 0.157, 0.149)
        case .venous:       return (0.231, 0.353, 0.651)
        case .cardiac:      return (0.560, 0.165, 0.185)   // rosso cupo, bagnato
        case .respiratory:  return (0.720, 0.470, 0.490)   // rosa malva del polmone
        case .digestive:    return (0.780, 0.584, 0.408)
        case .urogenital:   return (0.760, 0.560, 0.600)   // malva carneo
        case .endocrine:    return (0.850, 0.620, 0.520)   // pesca carneo
        case .lymphatic:    return (0.560, 0.690, 0.560)   // verde tenue
        case .sense:        return (0.698, 0.780, 0.863)
        case .integument:   return (0.902, 0.776, 0.690)
        // Bianco avorio: sull'osso crema deve leggersi come tessuto tendineo,
        // non come una variazione della stessa superficie.
        case .attachment:   return (0.988, 0.980, 0.961)
        case .unclassified: return (0.600, 0.620, 0.650)
        }
    }

    /// Profondità anatomica di default: serve per la rimozione progressiva
    /// degli strati (0 = più superficiale).
    public var defaultLayerDepth: Int {
        switch self {
        case .integument:  return 0
        case .muscular:    return 1
        case .tendon:      return 2
        case .ligament:    return 3
        case .joint:       return 3
        case .cartilage:   return 4
        case .attachment:  return 4
        case .skeletal:    return 5
        case .nervous:     return 2
        case .arterial:    return 2
        case .venous:      return 2
        case .lymphatic:   return 2
        case .cardiac:     return 3
        case .respiratory: return 3
        case .digestive:   return 3
        case .urogenital:  return 3
        case .endocrine:   return 3
        case .sense:       return 2
        case .unclassified: return 3
        }
    }

    /// Sistemi visibili al primo avvio.
    /// Ciò che si vede all'apertura: lo scheletro intero, niente altro.
    /// È la figura che l'app porta nella propria icona, e si legge subito per
    /// quello che è — mentre un corpo scorticato, come prima schermata, mette
    /// a disagio prima ancora di insegnare qualcosa.
    public static var defaultVisible: Set<AnatomySystem> { SystemPreset.opening.configuration.visible }

    /// Sistemi in presenza dei quali bulbi oculari e gengive hanno un contesto.
    /// Muscoli e cute danno un volto; organi di senso e nervi hanno nell'occhio
    /// una loro struttura. Cartilagini, legamenti e articolazioni invece fanno
    /// parte dell'impalcatura ossea: non bastano a giustificare un occhio
    /// dentro un'orbita altrimenti vuota.
    public static let facialContext: Set<AnatomySystem> = [
        .muscular, .integument, .sense, .nervous,
    ]
}

public enum BodyRegion: UInt32, CaseIterable, Codable, Sendable {
    case unknown = 0
    case head = 1
    case neck = 2
    case thorax = 3
    case abdomen = 4
    case pelvis = 5
    case back = 6
    case upperLimb = 7
    case lowerLimb = 8
    case wholeBody = 9

    public var italianName: String {
        switch self {
        case .unknown:    return "Regione non determinata"
        case .head:       return "Testa"
        case .neck:       return "Collo"
        case .thorax:     return "Torace"
        case .abdomen:    return "Addome"
        case .pelvis:     return "Pelvi"
        case .back:       return "Dorso"
        case .upperLimb:  return "Arto superiore"
        case .lowerLimb:  return "Arto inferiore"
        case .wholeBody:  return "Corpo intero"
        }
    }

    public var englishName: String {
        switch self {
        case .unknown:    return "Region not determined"
        case .head:       return "Head"
        case .neck:       return "Neck"
        case .thorax:     return "Thorax"
        case .abdomen:    return "Abdomen"
        case .pelvis:     return "Pelvis"
        case .back:       return "Back"
        case .upperLimb:  return "Upper limb"
        case .lowerLimb:  return "Lower limb"
        case .wholeBody:  return "Whole body"
        }
    }
}

public enum Laterality: UInt32, Codable, Sendable {
    case unpaired = 0
    case left = 1
    case right = 2

    public var italianName: String {
        switch self {
        case .unpaired: return "Impari / mediano"
        case .left:     return "Sinistro"
        case .right:    return "Destro"
        }
    }

    public var englishName: String {
        switch self {
        case .unpaired: return "Unpaired / median"
        case .left:     return "Left"
        case .right:    return "Right"
        }
    }
}

/// Provenienza di un campo della scheda anatomica. Mostrata in interfaccia:
/// nessun contenuto viene presentato come se avesse una fonte che non ha.
public enum FieldSource: String, Codable, Sendable {
    /// Nome o relazione presa così com'è dal dataset importato (es. BodyParts3D / FMA).
    case dataset
    /// Contenuto redazionale verificato, incluso nel repository come file dati.
    case curated
    /// Geometria ricostruita per interpolazione fra dati veri (un raccordo
    /// tendineo fra la fine di un ventre e la sua impronta): va mostrata
    /// come tale, perché non è un'osservazione.
    case reconstructed
    /// Etichetta presa da Wikidata (CC0) attraverso l'identificativo FMA.
    case wikidata
    /// Composto per regola da altri dati dell'atlante: un nome con il lato,
    /// «tendine distale di …», la descrizione di un'impronta.
    case derived
}

/// Campi testuali di una struttura, con il nome usato nella tabella
/// field_sources del dataset.
public enum StructureField: String, CaseIterable, Sendable {
    case nameIT = "name_it", nameLA = "name_la", nameEN = "name_en", synonyms, description, function,
         origin, insertion, innervation, bloodSupply = "blood_supply", clinical
}

public struct AnatomyRelation: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable {
        case partOf          // relazione PART-OF del dataset
        case isA             // relazione IS-A del dataset
        case innervates      // nervo -> struttura (curata)
        case supplies        // arteria -> struttura (curata)
        case drains          // vena -> struttura (curata)
        case attachesTo      // muscolo/tendine/legamento -> osso (curata)
        case attachmentOf    // impronta di inserzione -> muscolo
        /// Porzione di una mesh del dataset -> struttura intera da cui è
        /// ritagliata: ne eredita la licenza (`GeometryLicense`).
        case carvedFrom

        public var italianName: String {
            switch self {
            case .partOf:     return "Parte di"
            case .isA:        return "Tipo di"
            case .innervates: return "Innerva"
            case .supplies:   return "Vascolarizza"
            case .drains:     return "Drena"
            case .attachesTo: return "Si inserisce su"
            case .attachmentOf: return "Inserzione di"
            case .carvedFrom: return "Ricavata dalla forma di"
            }
        }

        /// Etichetta per il verso in cui la relazione viene letta. Sulla
        /// scheda del muscolo l'impronta arriva in entrata, e «Inserzione di»
        /// suonerebbe al contrario.
        public func italianName(incoming: Bool) -> String {
            guard incoming else { return italianName }
            switch self {
            case .partOf:       return "Contiene"
            case .isA:          return "Comprende"
            case .innervates:   return "Innervato da"
            case .supplies:     return "Irrorato da"
            case .drains:       return "Drenato da"
            case .attachesTo:   return "Vi si inserisce"
            case .attachmentOf: return "Punto di attacco"
            case .carvedFrom:   return "Mesh suddivisa in"
            }
        }
    }
    public var from: String
    public var to: String
    public var kind: Kind
    public var source: FieldSource

    public init(from: String, to: String, kind: Kind, source: FieldSource) {
        self.from = from; self.to = to; self.kind = kind; self.source = source
    }
}

/// Scheda anatomica completa di una struttura.
public struct AnatomyStructure: Identifiable, Sendable, Hashable {
    public var id: String { conceptID }

    /// Identificativo del concetto nel dataset (es. "FMA24474").
    public var conceptID: String
    /// Indice della struttura nel pack geometrico (chiave per il renderer).
    public var meshIndex: Int?

    public var nameEN: String
    public var nameLA: String?
    public var nameIT: String?
    public var synonyms: [String]

    public var system: AnatomySystem
    public var region: BodyRegion
    public var laterality: Laterality

    public var descriptionText: String?
    public var function: String?
    public var origin: String?
    public var insertion: String?
    public var innervation: String?
    public var bloodSupply: String?
    public var clinicalNotes: String?

    /// Da dove arrivano i campi testuali estesi.
    public var contentSource: FieldSource
    public var datasetName: String

    public init(conceptID: String,
                meshIndex: Int? = nil,
                nameEN: String,
                nameLA: String? = nil,
                nameIT: String? = nil,
                synonyms: [String] = [],
                system: AnatomySystem = .unclassified,
                region: BodyRegion = .unknown,
                laterality: Laterality = .unpaired,
                descriptionText: String? = nil,
                function: String? = nil,
                origin: String? = nil,
                insertion: String? = nil,
                innervation: String? = nil,
                bloodSupply: String? = nil,
                clinicalNotes: String? = nil,
                contentSource: FieldSource = .dataset,
                datasetName: String = "") {
        self.conceptID = conceptID
        self.meshIndex = meshIndex
        self.nameEN = nameEN
        self.nameLA = nameLA
        self.nameIT = nameIT
        self.synonyms = synonyms
        self.system = system
        self.region = region
        self.laterality = laterality
        self.descriptionText = descriptionText
        self.function = function
        self.origin = origin
        self.insertion = insertion
        self.innervation = innervation
        self.bloodSupply = bloodSupply
        self.clinicalNotes = clinicalNotes
        self.contentSource = contentSource
        self.datasetName = datasetName
    }

    /// Nome preferito per l'interfaccia italiana, con fallback dichiarato.
    public var displayName: String { nameIT ?? nameEN }

    public var hasExtendedCard: Bool {
        descriptionText != nil || function != nil || origin != nil
            || insertion != nil || innervation != nil || bloodSupply != nil
    }

    /// Da dove viene un campo: quanto registrato nel dataset (field_sources)
    /// oppure, in mancanza, quanto si deduce da come la struttura è entrata
    /// nell'atlante. Solo le schede curate sono contenuto verificato; ciò che
    /// il procedimento di importazione ha scritto per le altre (nomi con il
    /// lato, «tendine distale di …», descrizioni delle impronte) è composto.
    public func source(of field: StructureField, recorded: [String: FieldSource] = [:]) -> FieldSource {
        if let r = recorded[field.rawValue] { return r }
        switch field {
        case .nameEN:
            return conceptID.hasPrefix("TD") || conceptID.hasPrefix("TB") ? .derived : .dataset
        case .synonyms:
            return contentSource == .curated ? .curated : .dataset
        default:
            if contentSource == .curated { return .curated }
            if contentSource == .reconstructed && field == .description { return .reconstructed }
            return .derived
        }
    }
}

/// Nodo dell'albero di navigazione (gerarchia del dataset).
public struct TaxonomyNode: Identifiable, Sendable, Hashable {
    public var id: String          // conceptID
    public var name: String
    public var nameIT: String?
    public var hasMesh: Bool
    public var meshDescendants: Int
    public var system: AnatomySystem

    public init(id: String, name: String, nameIT: String?, hasMesh: Bool, meshDescendants: Int, system: AnatomySystem) {
        self.id = id; self.name = name; self.nameIT = nameIT
        self.hasMesh = hasMesh; self.meshDescendants = meshDescendants; self.system = system
    }
    public var displayName: String { nameIT ?? name }
}
