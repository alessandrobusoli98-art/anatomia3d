import Foundation

/// Combinazioni di sistemi anatomici pronte all'uso: una riga di scorciatoie
/// che porta il modello su una vista di studio senza accendere a mano dodici
/// interruttori.
///
/// Stanno in AnatomyCore perché descrivono anatomia, non grafica: quali
/// sistemi mostrare e quali lasciare sullo sfondo. Il simbolo con cui l'app
/// le disegna è l'unica parte che resta nell'interfaccia.
public enum SystemPreset: String, CaseIterable, Sendable, Identifiable {
    /// La vista su cui l'applicazione si apre. `AnatomySystem.defaultVisible`
    /// ne deriva, così la barra dei preset non può indicare una vista diversa
    /// da quella in scena.
    public static let opening: SystemPreset = .scheletrico

    case superficie, muscolare, scheletrico, vascolare, nervoso, viscerale, completo
    public var id: String { rawValue }

    public var italianName: String {
        switch self {
        case .superficie:  return "Superficie"
        case .muscolare:   return "Muscoli"
        case .scheletrico: return "Scheletro"
        case .vascolare:   return "Vasi"
        case .nervoso:     return "Nervi"
        case .viscerale:   return "Visceri"
        case .completo:    return "Tutto"
        }
    }
    /// Sistemi accesi, e opacità ridotta per quelli di riferimento.
    public var configuration: (visible: Set<AnatomySystem>, faded: [AnatomySystem: Float]) {
        switch self {
        case .superficie:
            return ([.integument], [:])
        case .muscolare:
            // Fra i tendini stanno anche le aponeurosi (galea, linea alba,
            // tratto ileotibiale): si vedono con i muscoli e spariscono con
            // il gradino «senza tendini» degli strati.
            return ([.muscular, .tendon, .skeletal], [.skeletal: 0.55])
        case .scheletrico:
            // Con i legamenti: dall'atlante r20 coprono tutte le grandi
            // articolazioni (spalla, gomito, polso e mano, anca, ginocchio,
            // caviglia e piede, colonna, bacino, coste, mandibola), e lo
            // scheletro si legge come nelle tavole di artrologia. Prima ne
            // esistevano pochi, e i tratti ileotibiali, allora fra i
            // legamenti, comparivano come due bande sulle cosce.
            return ([.skeletal, .cartilage, .joint, .ligament], [:])
        case .vascolare:
            return ([.arterial, .venous, .cardiac, .lymphatic, .skeletal], [.skeletal: 0.18])
        case .nervoso:
            return ([.nervous, .sense, .skeletal], [.skeletal: 0.18])
        case .viscerale:
            return ([.digestive, .respiratory, .urogenital, .endocrine, .cardiac, .skeletal],
                    [.skeletal: 0.18])
        case .completo:
            return (Set(AnatomySystem.allCases), [.integument: 0.25, .muscular: 0.75])
        }
    }
}
