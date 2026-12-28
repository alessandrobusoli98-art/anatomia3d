import Foundation

/// Regola da sola la qualità della resa perché l'animazione resti fluida.
///
/// Un movimento a scatti si legge peggio di uno senza ombre: quando il tempo
/// per fotogramma supera quello disponibile, si rinuncia in ordine
/// all'occlusione ambientale, alle ombre portate e alla grana delle fibre;
/// quando torna il margine, si restituiscono una alla volta. La soglia per
/// scendere è più severa di quella per risalire, così il livello non oscilla.
public struct QualityGovernor: Sendable {
    /// 0 = qualità scelta dall'utente; 1 = senza occlusione ambientale;
    /// 2 = anche senza ombre; 3 = anche senza grana delle fibre.
    public private(set) var level = 0
    public static let maxLevel = 3

    /// Tempo per fotogramma oltre il quale si scende (ms): un po' sotto i
    /// 16,67 ms dei 60 fotogrammi al secondo.
    public var slowMS: Double = 15.0
    /// Tempo sotto il quale si può risalire (ms).
    public var fastMS: Double = 8.5
    private var slowFrames = 0
    private var fastFrames = 0

    public init() {}

    public var ambientOcclusion: Bool { level < 1 }
    public var shadows: Bool { level < 2 }
    public var fiberDetail: Bool { level < 3 }

    /// Registra il tempo (smorzato) di un fotogramma; restituisce vero se il livello è cambiato.
    @discardableResult
    public mutating func note(frameMS: Double) -> Bool {
        if frameMS > slowMS {
            slowFrames += 1; fastFrames = 0
            // Un terzo di secondo sopra soglia: non un singolo fotogramma lento.
            if slowFrames >= 20, level < Self.maxLevel { level += 1; slowFrames = 0; return true }
        } else if frameMS < fastMS {
            fastFrames += 1; slowFrames = 0
            // Tre secondi di margine prima di restituire qualità.
            if fastFrames >= 180, level > 0 { level -= 1; fastFrames = 0; return true }
        } else {
            slowFrames = 0; fastFrames = 0
        }
        return false
    }

    public mutating func reset() { level = 0; slowFrames = 0; fastFrames = 0 }
}
