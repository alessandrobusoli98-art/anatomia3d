import Foundation

/// Ruolo di un muscolo in un movimento.
public enum MuscleRole: String, Sendable, CaseIterable {
    /// Produce il movimento accorciandosi.
    case agonist
    /// Si oppone al movimento: si allunga e lo frena.
    case antagonist
    /// Fissa un segmento o aiuta il movimento senza esserne il motore.
    case stabilizer
    /// Struttura passiva mostrata per continuità (legamento rotuleo).
    case passive

    public var italianName: String {
        switch self {
        case .agonist: return "Agonisti"
        case .antagonist: return "Antagonisti"
        case .stabilizer: return "Stabilizzatori e sinergisti"
        case .passive: return "Strutture passive"
        }
    }
}

/// Piano anatomico in cui avviene il movimento.
public enum MotionPlane: String, Sendable {
    case sagittal, frontal, transverse

    public var italianName: String {
        switch self {
        case .sagittal: return "Piano sagittale"
        case .frontal: return "Piano frontale"
        case .transverse: return "Piano trasversale"
        }
    }

    public var axisName: String {
        switch self {
        case .sagittal: return "Asse trasversale (latero-mediale)"
        case .frontal: return "Asse sagittale (antero-posteriore)"
        case .transverse: return "Asse longitudinale"
        }
    }
}

/// Quale asse dell'articolazione usa un passo del movimento.
public enum MotionAxis: String, Sendable { case flexion, abduction, rotation }

/// Articolazione mossa da un passo. Colonna lombare e cervicale distribuiscono
/// l'angolo sulle singole vertebre.
public enum MotionJoint: String, Sendable {
    case glenohumeral, scapulothoracic, elbow, radioulnar, wrist, hip, knee, ankle, lumbar, cervical
}

public struct JointStep: Sendable {
    public var joint: MotionJoint
    public var axis: MotionAxis
    /// Ampiezza in gradi; il segno segue la convenzione di `JointFrame`.
    public var degrees: Float
    /// Vero se la rotazione è data rispetto al tronco e non al segmento
    /// prossimale: l'orientamento del segmento nello spazio è quello di
    /// questa rotazione, mentre il suo centro segue il segmento prossimale.
    /// Nella flessione della spalla la scapola ruota verso l'alto, ma il
    /// braccio sale nel piano sagittale dei gradi indicati, in tutto.
    public var fixedInSpace: Bool

    public init(_ joint: MotionJoint, _ axis: MotionAxis, _ degrees: Float, fixedInSpace: Bool = false) {
        self.joint = joint; self.axis = axis; self.degrees = degrees; self.fixedInSpace = fixedInSpace
    }
}

/// Un muscolo (o più capi che lavorano come uno) con i suoi tendini.
public struct MuscleUnit: Sendable {
    /// Nome mostrato in elenco.
    public var label: String
    /// Nomi inglesi del dataset, senza «right»/«left».
    public var names: [String]
    public var role: MuscleRole
    /// Segmento dell'origine e dell'inserzione.
    public var origin: SegmentKind
    public var insertion: SegmentKind
    /// nil = entrambi i lati con lo stesso ruolo (o il lato del movimento).
    public var side: MotionSide?
    /// Tratto della lunghezza (0 = origine, 1 = inserzione) in cui il muscolo
    /// passa da un segmento all'altro. Un vasto aderisce al femore per quasi
    /// tutta la lunghezza: si piega solo verso la fine.
    public var window: ClosedRange<Float>
    /// Usa `window` così com'è invece di ricavarlo dall'articolazione: per
    /// ciò che è teso fra due ossa per tutta la lunghezza (legamento rotuleo).
    public var fixedWindow = false
    /// Vero se il muscolo gira attorno all'articolazione (lato dell'estensione,
    /// tendini trattenuti da un retinacolo, rotatori): si piega con lei
    /// invece di tendersi in linea retta fra origine e inserzione.
    public var wraps: Bool = false
    /// Vero per i fogli muscolari larghi e per i muscoli che aderiscono a un
    /// osso per tutta la lunghezza (gran dorsale, obliqui, vasti): ogni punto
    /// segue l'osso a cui è più vicino, invece di decidere in base alla
    /// posizione lungo la corda origine→inserzione.
    public var sheet: Bool = false
    /// Quanto il ventre si ingrossa accorciandosi (0 = niente).
    public var bulge: Float
    /// Cosa fa in questo movimento.
    public var note: String
}

public struct Movement: Identifiable, Sendable {
    public enum District: String, CaseIterable, Sendable {
        case shoulder, elbow, wrist, hip, knee, ankle, trunk, neck, other

        public var italianName: String {
            switch self {
            case .shoulder: return "Spalla"
            case .elbow: return "Gomito e avambraccio"
            case .wrist: return "Polso e mano"
            case .hip: return "Anca"
            case .knee: return "Ginocchio"
            case .ankle: return "Caviglia e piede"
            case .trunk: return "Tronco"
            case .neck: return "Collo e testa"
            case .other: return "Altri distretti"
            }
        }
    }

    public enum Status: Sendable { case complete, planned }
    public enum Camera: Sendable { case anterior, lateral, posterior, anterolateral, posterolateral }

    public var id: String
    public var district: District
    public var name: String
    public var status: Status = .complete
    /// Azione in una o due frasi.
    public var summary: String = ""
    /// Articolazioni coinvolte, in chiaro.
    public var joints: String = ""
    public var plane: MotionPlane = .sagittal
    /// Ampiezza fisiologica di riferimento, in chiaro, con la fonte.
    public var range: String = ""
    /// Chiavi delle fonti in `MovementCatalog.sources`.
    public var sources: [String] = []
    /// Semplificazioni didattiche dell'animazione, dichiarate.
    public var simplifications: String = ""
    /// Posizione di partenza diversa da quella anatomica.
    public var base: [JointStep] = []
    /// Movimento animato.
    public var steps: [JointStep] = []
    public var units: [MuscleUnit] = []
    /// nil = movimento del tronco, bilaterale.
    public var side: MotionSide? = .right
    public var camera: Camera = .anterolateral

    public var roleGroups: [(role: MuscleRole, units: [MuscleUnit])] {
        MuscleRole.allCases.compactMap { r in
            let u = units.filter { $0.role == r }
            return u.isEmpty ? nil : (r, u)
        }
    }
}

/// Fonte consultata per ampiezze, assi e azioni muscolari.
public struct MovementSource: Sendable {
    public var key: String
    public var citation: String
    public var url: String?
}
