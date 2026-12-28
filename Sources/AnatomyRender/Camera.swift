import Foundation
import simd

/// Telecamera orbitale con convenzione anatomica.
///
/// Spazio canonico del modello: +X sinistra del soggetto, +Y superiore,
/// +Z anteriore. Con yaw = 0 e pitch = 0 la telecamera guarda il soggetto da
/// davanti (vista anteriore).
public struct OrbitCamera: Equatable {
    public var target: SIMD3<Float> = .zero
    public var distance: Float = 2000
    /// Rotazione attorno all'asse verticale, in radianti.
    public var yaw: Float = 0
    /// Elevazione, in radianti, limitata per non ribaltare la vista.
    public var pitch: Float = 0
    public var fovY: Float = 38 * .pi / 180
    /// Raggio della scena: regola i piani di clipping e la velocità dei gesti.
    public var sceneRadius: Float = 1000

    public init() {}

    public static let pitchLimit: Float = 89.5 * .pi / 180

    public var direction: SIMD3<Float> {
        SIMD3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
    }
    public var position: SIMD3<Float> { target + direction * distance }

    public var near: Float { max(distance * 0.002, 0.5) }
    public var far: Float { distance + sceneRadius * 4 + 1 }

    public var viewMatrix: simd_float4x4 {
        OrbitCamera.lookAt(eye: position, center: target, up: SIMD3(0, 1, 0))
    }

    public func projectionMatrix(aspect: Float) -> simd_float4x4 {
        OrbitCamera.perspective(fovY: fovY, aspect: max(aspect, 0.01), near: near, far: far)
    }

    public func viewProjection(aspect: Float) -> simd_float4x4 {
        simd_mul(projectionMatrix(aspect: aspect), viewMatrix)
    }

    // MARK: Interazione

    public mutating func orbit(deltaX: Float, deltaY: Float) {
        yaw -= deltaX * 0.008
        pitch = max(-OrbitCamera.pitchLimit, min(OrbitCamera.pitchLimit, pitch + deltaY * 0.008))
        if yaw > .pi { yaw -= 2 * .pi } else if yaw < -.pi { yaw += 2 * .pi }
    }

    /// Spostamento laterale proporzionale alla distanza: il modello segue il
    /// cursore indipendentemente dallo zoom.
    public mutating func pan(deltaX: Float, deltaY: Float, viewportHeight: Float) {
        let worldPerPixel = 2 * distance * tan(fovY / 2) / max(viewportHeight, 1)
        let v = viewMatrix
        let right = SIMD3(v.columns.0.x, v.columns.1.x, v.columns.2.x)
        let up = SIMD3(v.columns.0.y, v.columns.1.y, v.columns.2.y)
        target -= right * (deltaX * worldPerPixel)
        target += up * (deltaY * worldPerPixel)
    }

    public mutating func zoom(factor: Float) {
        distance = max(sceneRadius * 0.01, min(sceneRadius * 12, distance * factor))
    }

    /// Zoom verso un punto dello schermo, in coordinate normalizzate (-1…1,
    /// y verso l'alto). Il punto sotto le dita o il puntatore resta fermo:
    /// avvicinarsi a una mano porta alla mano, non al centro del corpo.
    public mutating func zoom(factor: Float, toward ndc: SIMD2<Float>, aspect: Float) {
        let before = distance
        zoom(factor: factor)
        let halfHeight = before * tan(fovY / 2)
        let v = viewMatrix
        let right = SIMD3(v.columns.0.x, v.columns.1.x, v.columns.2.x)
        let up = SIMD3(v.columns.0.y, v.columns.1.y, v.columns.2.y)
        let offset = right * (ndc.x * halfHeight * aspect) + up * (ndc.y * halfHeight)
        target += offset * (1 - distance / before)
    }

    /// Inquadra un volume riempiendo davvero la vista: si proiettano gli otto
    /// vertici del parallelepipedo sugli assi della telecamera invece di usare
    /// la sfera che lo contiene, che lascerebbe molto vuoto attorno alle
    /// strutture appiattite come una vertebra.
    ///
    /// `obscuredBottom` è la frazione di altezza coperta in basso da un
    /// pannello: il volume si inquadra nella parte che resta scoperta.
    public mutating func frame(boundsMin: SIMD3<Float>, boundsMax: SIMD3<Float>, aspect: Float,
                               padding: Float = 1.12, obscuredBottom: Float = 0) {
        let center = (boundsMin + boundsMax) * 0.5
        target = center

        let forward = -direction                       // dalla telecamera verso il bersaglio
        var up = SIMD3<Float>(0, 1, 0)
        if abs(simd_dot(forward, up)) > 0.995 { up = SIMD3(0, 0, 1) }
        let right = simd_normalize(simd_cross(forward, up))
        let trueUp = simd_cross(right, forward)

        var halfWidth: Float = 0, halfHeight: Float = 0, halfDepth: Float = 0
        for xi in 0...1 {
            for yi in 0...1 {
                for zi in 0...1 {
                    let corner = SIMD3(xi == 0 ? boundsMin.x : boundsMax.x,
                                       yi == 0 ? boundsMin.y : boundsMax.y,
                                       zi == 0 ? boundsMin.z : boundsMax.z) - center
                    halfWidth = max(halfWidth, abs(simd_dot(corner, right)))
                    halfHeight = max(halfHeight, abs(simd_dot(corner, trueUp)))
                    halfDepth = max(halfDepth, abs(simd_dot(corner, forward)))
                }
            }
        }
        let tanHalf = tan(fovY / 2)
        let obscured = max(0, min(obscuredBottom, 0.8))
        let byHeight = halfHeight / max(tanHalf * (1 - obscured), 0.01)
        let byWidth = halfWidth / max(tanHalf * max(aspect, 0.2), 0.01)
        // La profondità si somma: la faccia più vicina deve restare nel campo.
        distance = max(max(byHeight, byWidth) * padding + halfDepth, sceneRadius * 0.01)
        // Il centro della parte scoperta sta a `obscured` sopra il centro
        // dello schermo, in coordinate normalizzate: si abbassa il bersaglio
        // di altrettanto perché il volume salga lì.
        target -= trueUp * (obscured * distance * tanHalf)
    }

    public enum Preset: String, CaseIterable, Sendable {
        case anterior, posterior, left, right, superior, inferior

        public var italianName: String {
            switch self {
            case .anterior:  return "Anteriore"
            case .posterior: return "Posteriore"
            case .left:      return "Laterale sinistra"
            case .right:     return "Laterale destra"
            case .superior:  return "Superiore"
            case .inferior:  return "Inferiore"
            }
        }
        public var shortLabel: String {
            switch self {
            case .anterior:  return "A"
            case .posterior: return "P"
            case .left:      return "SX"
            case .right:     return "DX"
            case .superior:  return "S"
            case .inferior:  return "I"
            }
        }
        var angles: (yaw: Float, pitch: Float) {
            switch self {
            case .anterior:  return (0, 0)
            case .posterior: return (.pi, 0)
            case .left:      return (.pi / 2, 0)
            case .right:     return (-.pi / 2, 0)
            case .superior:  return (0, OrbitCamera.pitchLimit)
            case .inferior:  return (0, -OrbitCamera.pitchLimit)
            }
        }
    }

    public mutating func apply(_ preset: Preset) {
        let a = preset.angles
        yaw = a.yaw; pitch = a.pitch
    }

    /// Preset più vicino all'orientamento corrente, per l'indicatore spaziale.
    public var nearestPreset: Preset {
        var best = Preset.anterior
        var bestDot = -Float.greatestFiniteMagnitude
        for p in Preset.allCases {
            var c = self
            c.apply(p)
            let d = simd_dot(c.direction, direction)
            if d > bestDot { bestDot = d; best = p }
        }
        return best
    }

    // MARK: Raggi e proiezioni

    /// Raggio nel mondo che passa per un punto della vista (origine in alto a
    /// sinistra, coordinate in punti).
    public func ray(atViewPoint point: SIMD2<Float>, viewSize: SIMD2<Float>) -> (origin: SIMD3<Float>, direction: SIMD3<Float>) {
        let ndc = SIMD2<Float>(point.x / max(viewSize.x, 1) * 2 - 1,
                               1 - point.y / max(viewSize.y, 1) * 2)
        let tanHalf = tan(fovY / 2)
        let aspect = viewSize.x / max(viewSize.y, 1)
        let v = viewMatrix
        let right = SIMD3(v.columns.0.x, v.columns.1.x, v.columns.2.x)
        let up = SIMD3(v.columns.0.y, v.columns.1.y, v.columns.2.y)
        let forward = -SIMD3(v.columns.0.z, v.columns.1.z, v.columns.2.z)
        let dir = simd_normalize(forward + right * (ndc.x * tanHalf * aspect) + up * (ndc.y * tanHalf))
        return (position, dir)
    }

    public func project(_ world: SIMD3<Float>, viewSize: SIMD2<Float>) -> SIMD3<Float>? {
        let clip = simd_mul(viewProjection(aspect: viewSize.x / max(viewSize.y, 1)), SIMD4(world, 1))
        guard clip.w > 0 else { return nil }
        let ndc = SIMD3(clip.x / clip.w, clip.y / clip.w, clip.z / clip.w)
        return SIMD3((ndc.x * 0.5 + 0.5) * viewSize.x, (1 - (ndc.y * 0.5 + 0.5)) * viewSize.y, ndc.z)
    }

    /// Interpolazione fra due stati: usata per i movimenti animati.
    public static func interpolate(_ a: OrbitCamera, _ b: OrbitCamera, t: Float) -> OrbitCamera {
        var out = b
        let s = t * t * (3 - 2 * t)              // smoothstep
        out.target = a.target + (b.target - a.target) * s
        out.distance = a.distance * pow(b.distance / max(a.distance, 0.001), s)
        var dyaw = b.yaw - a.yaw
        if dyaw > .pi { dyaw -= 2 * .pi } else if dyaw < -.pi { dyaw += 2 * .pi }
        out.yaw = a.yaw + dyaw * s
        out.pitch = a.pitch + (b.pitch - a.pitch) * s
        return out
    }

    // MARK: Matrici

    public static func lookAt(eye: SIMD3<Float>, center: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let f = simd_normalize(center - eye)
        var upv = up
        if abs(simd_dot(f, upv)) > 0.9995 { upv = SIMD3(0, 0, 1) }
        let s = simd_normalize(simd_cross(f, upv))
        let u = simd_cross(s, f)
        return simd_float4x4(columns: (
            SIMD4(s.x, u.x, -f.x, 0),
            SIMD4(s.y, u.y, -f.y, 0),
            SIMD4(s.z, u.z, -f.z, 0),
            SIMD4(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)
        ))
    }

    /// Proiezione ortogonale, stessa convenzione: serve alla mappa d'ombra,
    /// che guarda la scena dalla luce principale.
    public static func orthographic(half: Float, near: Float, far: Float) -> simd_float4x4 {
        let range = far - near
        return simd_float4x4(columns: (
            SIMD4(1 / half, 0, 0, 0),
            SIMD4(0, 1 / half, 0, 0),
            SIMD4(0, 0, -1 / range, 0),
            SIMD4(0, 0, -near / range, 1)
        ))
    }

    /// Proiezione destrorsa con profondità in [0, 1] (convenzione Metal).
    public static func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> simd_float4x4 {
        let f = 1 / tan(fovY / 2)
        let range = near - far
        return simd_float4x4(columns: (
            SIMD4(f / aspect, 0, 0, 0),
            SIMD4(0, f, 0, 0),
            SIMD4(0, 0, far / range, -1),
            SIMD4(0, 0, far * near / range, 0)
        ))
    }
}

/// Piano di taglio anatomico.
public struct ClipPlane: Equatable, Sendable {
    public enum Axis: Int, CaseIterable, Sendable {
        case sagittal = 0      // piano sagittale: normale lungo X
        case transverse = 1    // piano trasversale: normale lungo Y
        case frontal = 2       // piano frontale: normale lungo Z

        public var italianName: String {
            switch self {
            case .sagittal:   return "Sagittale"
            case .transverse: return "Trasversale"
            case .frontal:    return "Frontale"
            }
        }
        var normal: SIMD3<Float> {
            switch self {
            case .sagittal:   return SIMD3(1, 0, 0)
            case .transverse: return SIMD3(0, 1, 0)
            case .frontal:    return SIMD3(0, 0, 1)
            }
        }
    }

    public var axis: Axis = .sagittal
    /// Posizione del piano in millimetri sull'asse scelto.
    public var offset: Float = 0
    public var flipped: Bool = false

    public init(axis: Axis = .sagittal, offset: Float = 0, flipped: Bool = false) {
        self.axis = axis; self.offset = offset; self.flipped = flipped
    }

    /// Rappresentazione per lo shader: (nx, ny, nz, d) con test dot(n,p) + d >= 0.
    public var packed: SIMD4<Float> {
        let n = axis.normal * (flipped ? -1 : 1)
        return SIMD4(n.x, n.y, n.z, -simd_dot(n, axis.normal * offset))
    }
}
