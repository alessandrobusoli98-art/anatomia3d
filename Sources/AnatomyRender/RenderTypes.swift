import Foundation
import simd
import AnatomyCore

/// Tipi condivisi fra Swift e Metal. Il layout deve corrispondere a Shaders.metal.
public struct RenderUniforms {
    public var viewProjection = matrix_identity_float4x4
    public var view = matrix_identity_float4x4
    public var projection = matrix_identity_float4x4
    public var inverseProjection = matrix_identity_float4x4
    public var cameraPosition = SIMD4<Float>(0, 0, 1, 0)
    public var bodyCenter = SIMD4<Float>(0, 0, 0, 0)
    public var clipPlane0 = SIMD4<Float>(0, 0, 0, 0)
    public var clipPlane1 = SIMD4<Float>(0, 0, 0, 0)
    public var clipPlane2 = SIMD4<Float>(0, 0, 0, 0)
    public var keyLightDirection = SIMD4<Float>(0.4, 0.7, 0.6, 0.72)
    public var fillLightDirection = SIMD4<Float>(-0.5, 0.1, -0.4, 0.26)
    public var rimLightDirection = SIMD4<Float>(0, 0.3, -1, 0.3)
    /// x = esplosione, y = opacità fantasma, z = tinta selezione, w = intensità bordo
    public var params = SIMD4<Float>(0, 0.10, 0.55, 0.26)
    /// x,y = dimensione in pixel, z,w = reciproco
    public var screen = SIMD4<Float>(1, 1, 1, 1)
    /// x = near, y = far, z = raggio occlusione (mm), w = intensità occlusione
    public var depthParams = SIMD4<Float>(1, 1000, 26, 1.1)
    /// Ambiente dall'alto; w = intensità del bordo luminoso
    public var ambientSky = SIMD4<Float>(0.33, 0.34, 0.37, 0.26)
    /// Ambiente dal basso
    public var ambientGround = SIMD4<Float>(0.17, 0.18, 0.21, 0)
    /// Proiezione dalla luce principale, per le ombre portate.
    public var lightViewProjection = matrix_identity_float4x4
    /// x = mm per texel della mappa d'ombra, y = scarto in profondità,
    /// z = intensità delle ombre (0 = spente), w = grana delle fibre (0/1)
    public var shadowParams = SIMD4<Float>(1, 0.0008, 0, 1)
    /// Colore e materiale di muscolo e tendine, per sfumare la giunzione.
    public var muscleColor = SIMD4<Float>(0.6, 0.25, 0.2, 1)
    public var tendonColor = SIMD4<Float>(0.9, 0.89, 0.81, 1)
    public var muscleMaterial = SIMD4<Float>(0.4, 0.62, 0.3, 0.42)
    public var tendonMaterial = SIMD4<Float>(0.32, 0.56, 0.36, 0.30)
    public var clipCount: UInt32 = 0
    public var flags: UInt32 = 0
    public var exposure: Float = 1.05
    public var time: Float = 0
    /// xyz centro della struttura isolata, w = 1 se i riferimenti di contesto sfumano.
    public var focusCenter = SIMD4<Float>(0, 0, 0, 0)
    /// xyz semi-lati dell'ingombro della struttura isolata.
    public var focusExtent = SIMD4<Float>(0, 0, 0, 0)
    /// x distanza a piena opacità, y distanza a opacità zero, z = 1 per le
    /// superfici di sezione curate.
    public var contextParams = SIMD4<Float>(0, 1, 1, 0)

    public init() {}

    /// Numero di matrici di posa che seguono questa struttura nel buffer
    /// (`segments` in Shaders.metal): una per segmento dello scheletro.
    public static let segmentCount = 36
    /// Dimensione del buffer delle uniform: la struttura più le matrici di posa.
    public static var bufferLength: Int {
        MemoryLayout<RenderUniforms>.stride + segmentCount * MemoryLayout<simd_float4x4>.stride
    }
}

/// Proprietà per struttura, aggiornate ogni frame senza toccare la geometria.
public struct StructureProps {
    public var colorAlpha = SIMD4<Float>(0.8, 0.8, 0.8, 1)
    public var explodeFlags = SIMD4<Float>(0, 0, 0, 0)
    /// x rugosità, y intensità speculare, z sheen, w traslucenza
    public var material = SIMD4<Float>(0.5, 0.35, 0.25, 0.3)
    /// xyz direzione delle fibre (asse lungo della struttura), w quanto
    /// marcarle: 0 per tutto ciò che non è muscolo o tendine.
    public var fiberAxis = SIMD4<Float>(0, 1, 0, 0)
    /// Piani delle giunzioni muscolo-tendinee (xyz normale verso il tendine,
    /// w distanza): fino a due per un ventre, uno per un tendine. Normale
    /// nulla = nessun piano.
    public var junction0 = SIMD4<Float>(0, 0, 0, 0)
    public var junction1 = SIMD4<Float>(0, 0, 0, 0)
    /// Posa (sezione Biomeccanica): xyz origine a riposo, w segmento d'origine.
    public var poseA = SIMD4<Float>(0, 0, 0, 0)
    /// xyz inserzione a riposo, w segmento d'inserzione.
    public var poseB = SIMD4<Float>(0, 0, 0, 0)
    /// x,y tratto di passaggio lungo la corda, z rigonfiamento, w = 1 se in posa.
    public var poseC = SIMD4<Float>(0, 1, 0, 0)
    /// Muscolo avvolgente: xyz centro dell'articolazione, w angolo corrente (rad).
    public var poseD = SIMD4<Float>(0, 0, 0, 0)
    /// xyz asse, w modo (0 corda, 1 avvolgente, 2 avvolgente dall'inserzione).
    public var poseE = SIMD4<Float>(1, 0, 0, 0)
    public init() {}

    public static let selectedFlag: Float = 1
    /// La struttura è un tendine (per sapere da che lato della giunzione sta).
    public static let tendonFlag: Float = 2
    /// La struttura ha almeno una giunzione da sfumare.
    public static let junctionFlag: Float = 4
    /// Organo: fiberAxis.w è la quantità di grana (chiazze e vasi), non le fibre.
    public static let organFlag: Float = 8
    /// Riferimento di contesto di una vista isolata: sfuma con la distanza.
    public static let contextFlag: Float = 16
    /// Struttura attraversata dal piano di taglio (il bit 32 lo aggiunge lo shader: in posa).
    public static let sectionFlag: Float = 64
}

/// Aspetto di superficie per sistema anatomico: distingue osso, muscolo, vaso e
/// nervo oltre al colore, così le strutture si riconoscono anche in bianco e nero.
public extension AnatomySystem {
    /// (rugosità, intensità speculare, sheen, traslucenza)
    var surfaceMaterial: SIMD4<Float> {
        switch self {
        case .skeletal:     return SIMD4(0.34, 0.55, 0.14, 0.30)
        case .cartilage:    return SIMD4(0.28, 0.62, 0.20, 0.55)
        case .muscular:     return SIMD4(0.42, 0.60, 0.30, 0.50)   // umido sopra le fibre
        case .tendon:       return SIMD4(0.32, 0.56, 0.36, 0.30)
        case .ligament:     return SIMD4(0.38, 0.46, 0.32, 0.30)
        case .joint:        return SIMD4(0.34, 0.52, 0.22, 0.35)
        case .nervous:      return SIMD4(0.58, 0.28, 0.22, 0.32)
        case .arterial:     return SIMD4(0.30, 0.62, 0.26, 0.22)
        case .venous:       return SIMD4(0.32, 0.58, 0.26, 0.24)
        case .cardiac:      return SIMD4(0.24, 0.95, 0.30, 0.55)   // bagnato
        case .respiratory:  return SIMD4(0.34, 0.80, 0.30, 0.60)
        case .digestive:    return SIMD4(0.26, 0.95, 0.30, 0.55)
        case .urogenital:   return SIMD4(0.28, 0.90, 0.30, 0.55)
        case .endocrine:    return SIMD4(0.30, 0.85, 0.30, 0.50)
        case .lymphatic:    return SIMD4(0.30, 0.85, 0.30, 0.50)
        case .sense:        return SIMD4(0.26, 0.70, 0.24, 0.40)
        case .integument:   return SIMD4(0.62, 0.26, 0.26, 0.55)
        // Opaca e poco lucida: l'impronta deve staccarsi dall'osso
        // senza sembrare una patina riflettente appoggiata sopra.
        case .attachment:   return SIMD4(0.42, 0.30, 0.42, 0.10)
        case .unclassified: return SIMD4(0.50, 0.35, 0.25, 0.30)
        }
    }
}
