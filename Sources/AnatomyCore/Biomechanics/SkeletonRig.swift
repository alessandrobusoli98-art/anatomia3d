import Foundation
import simd

/// Lato del corpo. Nel dataset la destra del soggetto sta sulle x negative.
public enum MotionSide: String, Sendable, CaseIterable {
    case right, left
    /// Segno della x da quel lato.
    public var sign: Float { self == .right ? -1 : 1 }
    var laterality: Laterality { self == .right ? .right : .left }
}

/// Segmento rigido dello scheletro: le ossa che si muovono insieme attorno a
/// un'articolazione. La mano e il piede sono un blocco solo: i movimenti delle
/// dita non sono ancora modellati.
public enum SegmentKind: Int, Sendable, CaseIterable {
    // Assiali, dal bacino (fermo) verso l'alto.
    case pelvis = 0, l5, l4, l3, l2, l1, thorax, c7, c6, c5, c4, c3, c2, c1, skull, mandible
    // Per lato.
    case clavicle, scapula, humerus, ulna, radius, hand, femur, patella, shank, foot

    public var isAxial: Bool { rawValue <= SegmentKind.mandible.rawValue }
    static let lateralCount = 10
}

public struct Segment: Hashable, Sendable {
    public var kind: SegmentKind
    /// nil per i segmenti assiali.
    public var side: MotionSide?

    public init(_ kind: SegmentKind, _ side: MotionSide? = nil) {
        self.kind = kind
        self.side = kind.isAxial ? nil : (side ?? .right)
    }

    /// Numero di segmenti: 16 assiali più 10 per lato. È anche la dimensione
    /// della tabella di matrici che arriva agli shader.
    public static let count = 16 + SegmentKind.lateralCount * 2

    /// Posizione nella tabella delle matrici.
    public var index: Int {
        if kind.isAxial { return kind.rawValue }
        let offset = kind.rawValue - SegmentKind.clavicle.rawValue
        return 16 + (side == .left ? SegmentKind.lateralCount : 0) + offset
    }

    /// Segmento a cui questo è attaccato: muovendo il padre si muove anche lui.
    public var parent: Segment? {
        switch kind {
        case .pelvis: return nil
        case .l5: return Segment(.pelvis)
        case .l4: return Segment(.l5)
        case .l3: return Segment(.l4)
        case .l2: return Segment(.l3)
        case .l1: return Segment(.l2)
        case .thorax: return Segment(.l1)
        case .c7: return Segment(.thorax)
        case .c6: return Segment(.c7)
        case .c5: return Segment(.c6)
        case .c4: return Segment(.c5)
        case .c3: return Segment(.c4)
        case .c2: return Segment(.c3)
        case .c1: return Segment(.c2)
        case .skull: return Segment(.c1)
        case .mandible: return Segment(.skull)
        case .clavicle: return Segment(.thorax)
        case .scapula: return Segment(.clavicle, side)
        case .humerus: return Segment(.scapula, side)
        case .ulna: return Segment(.humerus, side)
        case .radius: return Segment(.ulna, side)
        case .hand: return Segment(.radius, side)
        case .femur: return Segment(.pelvis)
        case .patella: return Segment(.femur, side)
        case .shank: return Segment(.femur, side)
        case .foot: return Segment(.shank, side)
        }
    }

    public static var all: [Segment] {
        SegmentKind.allCases.flatMap { k -> [Segment] in
            k.isAxial ? [Segment(k)] : [Segment(k, .right), Segment(k, .left)]
        }
    }
}

/// Centro e assi di un'articolazione, nelle coordinate del dataset. Gli assi
/// sono orientati perché un angolo positivo dia il movimento che li nomina.
public struct JointFrame: Sendable {
    public var pivot: SIMD3<Float>
    /// Asse trasversale: angolo positivo = flessione (dorsiflessione alla caviglia).
    public var flexion: SIMD3<Float>
    /// Asse antero-posteriore: positivo = abduzione (inclinazione a destra per la colonna).
    public var abduction: SIMD3<Float>
    /// Asse longitudinale: positivo = rotazione esterna (supinazione; a sinistra per la colonna).
    public var rotation: SIMD3<Float>
}

/// Scheletro articolato ricavato dalla geometria dell'atlante: quale osso
/// appartiene a quale segmento, e dove passano gli assi delle articolazioni.
///
/// Centri e assi non sono scritti a mano: si calcolano dalle ossa (testa
/// omerale e femorale per approssimazione sferica, asse epicondilare, malleoli),
/// così restano giusti se l'atlante cambia. Sono stime geometriche adatte a
/// un'animazione didattica, non misure cliniche.
public final class SkeletonRig {
    public let pack: MeshPack
    /// Segmento di ogni struttura ossea, per indice di mesh.
    public private(set) var boneSegment: [Int: Segment] = [:]
    private var bonesBySegment: [Segment: [Int]] = [:]
    private var boneByName: [String: Int] = [:]
    private var pointCache: [Segment: [SIMD3<Float>]] = [:]
    private var frameCache: [String: JointFrame] = [:]
    private var gridCache: [Segment: PointGrid] = [:]

    public init(pack: MeshPack, structures: [AnatomyStructure]) {
        self.pack = pack
        for s in structures where s.system == .skeletal {
            guard let mi = s.meshIndex, let seg = Self.segment(forBone: s.nameEN, laterality: s.laterality) else { continue }
            boneSegment[mi] = seg
            bonesBySegment[seg, default: []].append(mi)
            boneByName[s.nameEN.lowercased()] = mi
        }
    }

    // MARK: Classificazione delle ossa

    private static let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh",
                                   "eighth", "ninth", "tenth", "eleventh", "twelfth"]

    /// Segmento di un osso dal nome inglese del dataset; nil per ciò che il
    /// dataset mette nello scheletro senza esserlo (alcuni lobi cerebrali).
    public static func segment(forBone name: String, laterality: Laterality) -> Segment? {
        let n = name.lowercased()
        let side: MotionSide = laterality == .left || n.contains("left ") ? .left : .right
        func has(_ parts: String...) -> Bool { parts.contains { n.contains($0) } }

        if has("lobe", "lobule", "lacrimal canaliculus", "lacrimal lake", "tarsal plate") { return nil }
        if n.contains("lumbar vertebra"), let i = ordinals.firstIndex(where: { n.hasPrefix($0) }) {
            return Segment([SegmentKind.l1, .l2, .l3, .l4, .l5][min(i, 4)])
        }
        if n == "atlas" { return Segment(.c1) }
        if n == "axis" { return Segment(.c2) }
        if n.contains("cervical vertebra"), let i = ordinals.firstIndex(where: { n.hasPrefix($0) }) {
            return Segment([SegmentKind.c1, .c2, .c3, .c4, .c5, .c6, .c7][min(i, 6)])
        }
        if has("thoracic vertebra", " rib", "sternum", "manubrium", "xiphoid") { return Segment(.thorax) }
        if has("sacrum", "coccy", "hip bone") { return Segment(.pelvis) }
        if has("mandible") { return Segment(.mandible) }
        if has("clavicle") { return Segment(.clavicle, side) }
        if has("scapula") { return Segment(.scapula, side) }
        if has("humerus") { return Segment(.humerus, side) }
        if has("ulna") { return Segment(.ulna, side) }
        if has("radius") { return Segment(.radius, side) }
        if has("femur") { return Segment(.femur, side) }
        if has("patella") { return Segment(.patella, side) }
        if has("tibia", "fibula") { return Segment(.shank, side) }
        if has("calcaneus", "talus", "navicular", "cuboid", "cuneiform", "metatarsal", " toe", "of foot") {
            return Segment(.foot, side)
        }
        if has("scaphoid", "lunate", "triquetral", "pisiform", "trapezium", "trapezoid", "capitate", "hamate",
               "metacarpal", " finger", "thumb") {
            return Segment(.hand, side)
        }
        if has("frontal", "parietal", "occipital", "temporal", "sphenoid", "ethmoid", "maxilla", "zygomatic",
               "nasal", "lacrimal", "palatine", "vomer", "hyoid") {
            return Segment(.skull)
        }
        return nil
    }

    // MARK: Geometria

    public func bones(of segment: Segment) -> [Int] { bonesBySegment[segment] ?? [] }

    public func points(ofMesh index: Int, limit: Int = 6000) -> [SIMD3<Float>] {
        let r = pack.structures[index]
        let start = Int(r.vertexStart), count = Int(r.vertexCount)
        let step = max(1, count / limit)
        let v = pack.vertices
        var out: [SIMD3<Float>] = []
        out.reserveCapacity(count / step + 1)
        var i = start
        while i < start + count {
            out.append(SIMD3(v[i].px, v[i].py, v[i].pz))
            i += step
        }
        return out
    }

    /// Punti (diradati) di tutte le ossa di un segmento: servono a trovare
    /// dove un muscolo si attacca.
    public func points(of segment: Segment) -> [SIMD3<Float>] {
        if let cached = pointCache[segment] { return cached }
        let meshes = bones(of: segment)
        let perMesh = max(40, 1100 / max(meshes.count, 1))
        let pts = meshes.flatMap { points(ofMesh: $0, limit: perMesh) }
        pointCache[segment] = pts
        return pts
    }

    /// Punti fitti delle ossa di un segmento in una griglia: per sapere a
    /// quale osso è più vicino ogni vertice di un foglio muscolare.
    public func grid(of segment: Segment) -> PointGrid {
        if let cached = gridCache[segment] { return cached }
        let grid = PointGrid(densePoints(of: segment))
        gridCache[segment] = grid
        return grid
    }

    private var denseCache: [Segment: [SIMD3<Float>]] = [:]

    /// Punti fitti delle ossa di un segmento.
    public func densePoints(of segment: Segment) -> [SIMD3<Float>] {
        if let cached = denseCache[segment] { return cached }
        let meshes = bones(of: segment)
        let perMesh = max(160, 3600 / max(meshes.count, 1))
        let pts = meshes.flatMap { points(ofMesh: $0, limit: perMesh) }
        denseCache[segment] = pts
        return pts
    }

    private func bone(_ name: String, _ side: MotionSide? = nil) -> [SIMD3<Float>] {
        let key = side.map { "\($0.rawValue) \(name)" } ?? name
        guard let mi = boneByName[key] else { return [] }
        return points(ofMesh: mi, limit: 20_000)
    }

    static func centroid(_ p: [SIMD3<Float>]) -> SIMD3<Float> {
        p.isEmpty ? .zero : p.reduce(SIMD3<Float>.zero, +) / Float(p.count)
    }

    /// Direzione di massima estensione di una nuvola di punti.
    static func principalAxis(_ p: [SIMD3<Float>]) -> SIMD3<Float> {
        guard p.count > 2 else { return SIMD3(0, 1, 0) }
        let c = centroid(p)
        var m = simd_float3x3(0)
        for q in p {
            let d = q - c
            m += simd_float3x3(columns: (d * d.x, d * d.y, d * d.z))
        }
        var v = SIMD3<Float>(0.31, 0.83, 0.45)
        for _ in 0..<40 {
            let next = m * v
            let length = simd_length(next)
            if length < 1e-9 { break }
            v = next / length
        }
        return v
    }

    /// I punti nella frazione estrema lungo una direzione (`top` = verso la direzione).
    static func cap(_ p: [SIMD3<Float>], along axis: SIMD3<Float>, fraction: Float, top: Bool) -> [SIMD3<Float>] {
        guard !p.isEmpty else { return [] }
        let t = p.map { simd_dot($0, axis) }
        let lo = t.min()!, hi = t.max()!
        let cut = top ? hi - (hi - lo) * fraction : lo + (hi - lo) * fraction
        return zip(p, t).filter { top ? $0.1 >= cut : $0.1 <= cut }.map(\.0)
    }

    /// Centro della sfera che approssima meglio i punti (minimi quadrati).
    static func sphereCenter(_ p: [SIMD3<Float>]) -> SIMD3<Float> {
        let c0 = centroid(p)
        guard p.count >= 8 else { return c0 }
        // |q|² = 2 q·c + (r² − |c|²): sistema lineare in c e nel termine noto.
        var ata = simd_float4x4(0)
        var atb = SIMD4<Float>.zero
        for q0 in p {
            let q = q0 - c0
            let row = SIMD4<Float>(2 * q.x, 2 * q.y, 2 * q.z, 1)
            ata += simd_float4x4(columns: (row * row.x, row * row.y, row * row.z, row * row.w))
            atb += row * simd_length_squared(q)
        }
        guard abs(ata.determinant) > 1e-3 else { return c0 }
        let sol = ata.inverse * atb
        let c = SIMD3(sol.x, sol.y, sol.z)
        // Una nuvola quasi piatta dà un centro lontanissimo: si tiene il baricentro.
        return simd_length(c) < 80 ? c0 + c : c0
    }

    private func oriented(_ v: SIMD3<Float>, like reference: SIMD3<Float>) -> SIMD3<Float> {
        let n = simd_normalize(v)
        return simd_dot(n, reference) < 0 ? -n : n
    }

    // MARK: Articolazioni

    public enum Joint: String, Sendable {
        case glenohumeral, scapulothoracic, elbow, radioulnar, wrist, hip, knee, ankle
    }

    /// Centro e assi di un'articolazione degli arti.
    public func frame(_ joint: Joint, _ side: MotionSide) -> JointFrame {
        let key = "\(joint.rawValue)-\(side.rawValue)"
        if let cached = frameCache[key] { return cached }
        let frame = computeFrame(joint, side)
        frameCache[key] = frame
        return frame
    }

    private func computeFrame(_ joint: Joint, _ side: MotionSide) -> JointFrame {
        let s = side.sign
        let lateral = SIMD3<Float>(-1, 0, 0)                 // flessione in avanti per spalla, gomito, anca
        let abduction = SIMD3<Float>(0, 0, s)                // l'arto si allontana dalla linea mediana
        let up = SIMD3<Float>(0, 1, 0)

        switch joint {
        case .glenohumeral:
            let humerus = bone("humerus", side)
            let axis = oriented(Self.principalAxis(humerus), like: up)
            let head = Self.cap(humerus, along: axis, fraction: 0.11, top: true)
            // La testa guarda verso la scapola: si tengono i punti dal lato mediale.
            let medial = Self.cap(head, along: SIMD3(-s, 0, 0), fraction: 0.6, top: true)
            let pivot = Self.sphereCenter(medial.count > 30 ? medial : head)
            return JointFrame(pivot: pivot, flexion: lateral, abduction: abduction, rotation: axis * s)

        case .scapulothoracic:
            // La scapola ruota sul torace attorno a un asse antero-posteriore
            // che passa vicino alla radice della sua spina.
            let scapula = bone("scapula", side)
            let c = Self.centroid(scapula)
            return JointFrame(pivot: c, flexion: lateral, abduction: abduction, rotation: up * s)

        case .elbow:
            let humerus = bone("humerus", side)
            let axis = oriented(Self.principalAxis(humerus), like: up)
            let distal = Self.cap(humerus, along: axis, fraction: 0.07, top: false)
            // Asse epicondilare: la direzione in cui l'estremità distale è più larga.
            let epicondylar = oriented(Self.principalAxis(distal), like: lateral)
            return JointFrame(pivot: Self.centroid(distal), flexion: epicondylar, abduction: abduction, rotation: axis * s)

        case .radioulnar:
            // Asse di prono-supinazione: dal centro del capitello radiale alla testa dell'ulna.
            let radius = bone("radius", side), ulna = bone("ulna", side)
            let rAxis = oriented(Self.principalAxis(radius), like: up)
            let uAxis = oriented(Self.principalAxis(ulna), like: up)
            let radialHead = Self.centroid(Self.cap(radius, along: rAxis, fraction: 0.06, top: true))
            let ulnarHead = Self.centroid(Self.cap(ulna, along: uAxis, fraction: 0.06, top: false))
            let axis = simd_normalize(radialHead - ulnarHead)
            return JointFrame(pivot: ulnarHead, flexion: lateral, abduction: abduction, rotation: axis * s)

        case .wrist:
            let radius = bone("radius", side), ulna = bone("ulna", side)
            let rAxis = oriented(Self.principalAxis(radius), like: up)
            let radial = Self.centroid(Self.cap(radius, along: rAxis, fraction: 0.05, top: false))
            let ulnar = Self.centroid(Self.cap(ulna, along: oriented(Self.principalAxis(ulna), like: up), fraction: 0.05, top: false))
            let capitate = bone("capitate", side)
            // Il centro di rotazione del polso sta nella testa del capitato.
            let pivot = capitate.isEmpty ? (radial + ulnar) / 2
                : Self.centroid(Self.cap(capitate, along: rAxis, fraction: 0.35, top: true))
            let transverse = oriented(radial - ulnar, like: lateral)
            let dorsopalmar = oriented(simd_cross(transverse, rAxis), like: abduction)
            return JointFrame(pivot: pivot, flexion: transverse, abduction: dorsopalmar, rotation: rAxis * s)

        case .hip:
            let femur = bone("femur", side)
            let axis = oriented(Self.principalAxis(femur), like: up)
            // La testa del femore è la parte più alta e più mediale dell'osso.
            let toward = simd_normalize(SIMD3<Float>(-s * 1.0, 0.6, 0))
            let tip = femur.max { simd_dot($0, toward) < simd_dot($1, toward) } ?? .zero
            let head = femur.filter { simd_distance($0, tip) < 44 }
            let pivot = Self.sphereCenter(head)
            let knee = Self.centroid(Self.cap(femur, along: axis, fraction: 0.08, top: false))
            // Asse meccanico: dal ginocchio al centro della testa.
            let mechanical = simd_normalize(pivot - knee)
            return JointFrame(pivot: pivot, flexion: lateral, abduction: abduction, rotation: mechanical * s)

        case .knee:
            let femur = bone("femur", side)
            let axis = oriented(Self.principalAxis(femur), like: up)
            let distal = Self.cap(femur, along: axis, fraction: 0.075, top: false)
            let condylar = oriented(Self.principalAxis(distal), like: SIMD3(1, 0, 0))   // la gamba va indietro
            return JointFrame(pivot: Self.centroid(distal), flexion: condylar, abduction: abduction, rotation: axis * s)

        case .ankle:
            let tibia = bone("tibia", side), fibula = bone("fibula", side)
            let medialMalleolus = Self.centroid(Self.cap(tibia, along: up, fraction: 0.025, top: false))
            let lateralMalleolus = Self.centroid(Self.cap(fibula, along: up, fraction: 0.035, top: false))
            // L'asse talo-crurale è obliquo (malleolo laterale più basso e più
            // indietro), ma le punte dei malleoli stimate così esagerano
            // l'obliquità: la si dimezza verso l'asse trasversale puro.
            let measured = oriented(medialMalleolus - lateralMalleolus, like: lateral)
            let axis = simd_normalize(measured + lateral)
            let pivot = (medialMalleolus + lateralMalleolus) / 2
            return JointFrame(pivot: pivot, flexion: axis, abduction: abduction, rotation: up * s)
        }
    }

    /// Centro di rotazione fra un segmento della colonna e quello sotto: a
    /// metà fra i due corpi vertebrali, che stanno davanti al baricentro
    /// della vertebra intera (arco e processo spinoso la spostano indietro).
    public func spinalFrame(_ kind: SegmentKind) -> JointFrame {
        let key = "spine-\(kind.rawValue)"
        if let cached = frameCache[key] { return cached }
        let segment = Segment(kind)
        func center(_ k: Segment) -> SIMD3<Float> {
            switch k.kind {
            case .thorax: return Self.centroid(bone("twelfth thoracic vertebra"))
            case .pelvis:
                let sacrum = bone("sacrum")
                return Self.centroid(Self.cap(sacrum, along: SIMD3(0, 1, 0), fraction: 0.2, top: true))
            case .skull:
                return Self.centroid(bone("occipital bone").filter { _ in true }.sorted { $0.y < $1.y }.prefix(400).map { $0 })
            default: return Self.centroid(points(of: k))
            }
        }
        let own = center(segment), below = center(segment.parent ?? Segment(.pelvis))
        let forward: Float = kind.rawValue >= SegmentKind.c7.rawValue ? 7 : 13
        var pivot = (own + below) / 2 + SIMD3(0, 0, forward)
        if kind == .skull { pivot = center(Segment(.c1)) + SIMD3(0, 6, 4) }   // condili occipitali sull'atlante
        if kind == .c1 { pivot = center(Segment(.c2)) + SIMD3(0, 8, 6) }      // dente dell'epistrofeo
        let frame = JointFrame(pivot: pivot, flexion: SIMD3(1, 0, 0), abduction: SIMD3(0, 0, 1), rotation: SIMD3(0, 1, 0))
        frameCache[key] = frame
        return frame
    }

    /// Articolazione temporo-mandibolare: asse fra i due condili della mandibola.
    public func jawFrame() -> JointFrame {
        let mandible = bone("mandible")
        let top = Self.cap(mandible, along: SIMD3(0, 1, 0), fraction: 0.1, top: true)
        let right = Self.centroid(top.filter { $0.x < 0 }), left = Self.centroid(top.filter { $0.x > 0 })
        return JointFrame(pivot: (right + left) / 2, flexion: simd_normalize(left - right),
                          abduction: SIMD3(0, 0, 1), rotation: SIMD3(0, 1, 0))
    }
}

/// Punti in un albero k-d, per trovare in fretta la distanza dal più vicino:
/// ogni vertice di un foglio muscolare chiede quanto dista da due ossa.
public struct PointGrid: Sendable {
    /// Punti riordinati come albero implicito: la mediana di ogni tratto è il
    /// nodo, a sinistra e a destra i due sottoalberi; l'asse ruota a ogni livello.
    private var points: [SIMD3<Float>]

    public init(_ input: [SIMD3<Float>]) {
        points = input
        guard points.count > 1 else { return }
        var stack: [(lo: Int, hi: Int, axis: Int)] = [(0, points.count, 0)]
        while let (lo, hi, axis) = stack.popLast() {
            guard hi - lo > 1 else { continue }
            points[lo..<hi].sort { $0[axis] < $1[axis] }
            let mid = (lo + hi) / 2
            let next = (axis + 1) % 3
            stack.append((lo, mid, next))
            stack.append((mid + 1, hi, next))
        }
    }

    /// Distanza dal punto più vicino (mm).
    public func distance(to p: SIMD3<Float>) -> Float {
        guard !points.isEmpty else { return .greatestFiniteMagnitude }
        var best = Float.greatestFiniteMagnitude
        points.withUnsafeBufferPointer { pts in
            var stack = [(lo: 0, hi: pts.count, axis: 0)]
            stack.reserveCapacity(48)
            while let (lo, hi, axis) = stack.popLast() {
                guard hi > lo else { continue }
                let mid = (lo + hi) / 2
                let q = pts[mid]
                let d = simd_distance_squared(q, p)
                if d < best { best = d }
                let delta = p[axis] - q[axis]
                let next = (axis + 1) % 3
                // Prima il lato in cui sta il punto; l'altro solo se il piano
                // di divisione è più vicino del migliore trovato.
                let near = delta < 0 ? (lo, mid, next) : (mid + 1, hi, next)
                let far = delta < 0 ? (mid + 1, hi, next) : (lo, mid, next)
                if delta * delta < best { stack.append(far) }
                stack.append(near)
            }
        }
        return best.squareRoot()
    }
}
