import Foundation
import simd
import AnatomyCore

/// Separa il tendine dal ventre muscolare in una mesh già importata.
///
/// Non si inventa geometria: il tendine è la porzione di mesh che il dataset
/// contiene già e che oltrepassa l'impronta di inserzione del muscolo. Nessuna
/// fibra muscolare può andare oltre il punto in cui il muscolo si attacca
/// all'osso, quindi quel tratto è tendineo per definizione. Il confine arretra
/// fino alla strozzatura della sezione — la giunzione miotendinea — solo
/// quando questa cade vicino all'impronta; altrimenti resta sull'impronta.
public enum TendonSplit {

    public struct Cut: Sendable {
        /// Normale del piano, cioè l'asse maggiore del muscolo.
        public var axis: SIMD3<Float>
        /// Distanza del piano dall'origine lungo l'asse.
        public var offset: Float
        /// Vero se il tendine sta dalla parte positiva dell'asse.
        public var positiveSide: Bool
        public var label: String
        public var waistRadius: Float
        public var bellyRadius: Float
        public var fraction: Float
    }

    public struct Mesh: Sendable {
        public var positions: [SIMD3<Float>]
        public var indices: [UInt32]
        public init(positions: [SIMD3<Float>], indices: [UInt32]) {
            self.positions = positions; self.indices = indices
        }
        public var triangleCount: Int { indices.count / 3 }
    }

    /// Asse maggiore (prima componente principale) e baricentro.
    public static func principalAxis(_ positions: [SIMD3<Float>]) -> (center: SIMD3<Float>, axis: SIMD3<Float>) {
        guard !positions.isEmpty else { return (.zero, SIMD3(0, 1, 0)) }
        var center = SIMD3<Double>.zero
        for p in positions { center += SIMD3<Double>(p) }
        center /= Double(positions.count)
        // Matrice di covarianza e sua autovettore dominante per iterazione.
        var cov = [Double](repeating: 0, count: 9)
        for p in positions {
            let d = SIMD3<Double>(p) - center
            cov[0] += d.x * d.x; cov[1] += d.x * d.y; cov[2] += d.x * d.z
            cov[4] += d.y * d.y; cov[5] += d.y * d.z; cov[8] += d.z * d.z
        }
        cov[3] = cov[1]; cov[6] = cov[2]; cov[7] = cov[5]
        var v = SIMD3<Double>(0.577, 0.577, 0.577)
        for _ in 0..<64 {
            let n = SIMD3<Double>(cov[0] * v.x + cov[1] * v.y + cov[2] * v.z,
                                  cov[3] * v.x + cov[4] * v.y + cov[5] * v.z,
                                  cov[6] * v.x + cov[7] * v.y + cov[8] * v.z)
            let len = sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
            if len < 1e-12 { break }
            v = n / len
        }
        let c = SIMD3<Float>(center)
        var axis = simd_normalize(SIMD3<Float>(v))
        // Il segno della componente principale è arbitrario, e senza
        // orientarlo «prossimale» e «distale» finiscono scambiati a caso. Il
        // pack è centrato sul corpo: l'estremità più lontana dall'origine è
        // quella distale, sia per gli arti sia per i muscoli del tronco.
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        for p in positions {
            let t = simd_dot(p - c, axis)
            lo = min(lo, t); hi = max(hi, t)
        }
        if lo <= hi, simd_length(c + axis * lo) > simd_length(c + axis * hi) { axis = -axis }
        return (c, axis)
    }

    /// Raggio medio della sezione in ciascuna fascia lungo l'asse.
    static func profile(_ positions: [SIMD3<Float>], center: SIMD3<Float>,
                        axis: SIMD3<Float>, bins: Int) -> (edges: [Float], radius: [Float], t: [Float]) {
        let t = positions.map { simd_dot($0 - center, axis) }
        guard let lo = t.min(), let hi = t.max(), hi > lo else { return ([], [], t) }
        let step = (hi - lo) / Float(bins)
        var sum = [Float](repeating: 0, count: bins)
        var count = [Int](repeating: 0, count: bins)
        for (i, p) in positions.enumerated() {
            let k = min(bins - 1, max(0, Int((t[i] - lo) / step)))
            let d = p - center
            let perp = d - axis * simd_dot(d, axis)
            sum[k] += simd_length(perp); count[k] += 1
        }
        var radius = [Float](repeating: 0, count: bins)
        for k in 0..<bins where count[k] >= 4 { radius[k] = sum[k] / Float(count[k]) }
        var edges = [Float](); edges.reserveCapacity(bins + 1)
        for k in 0...bins { edges.append(lo + step * Float(k)) }
        return (edges, radius, t)
    }

    /// Piani di taglio per le estremità che hanno un'impronta di inserzione.
    /// `footprints` sono gli intervalli delle impronte lungo l'asse, in
    /// coordinate assolute (prodotto scalare con l'asse).
    public static func cuts(positions: [SIMD3<Float>],
                            footprints: [(Float, Float)],
                            bins: Int = 24,
                            ratio: Float = 0.60,
                            nearMM: Float = 60,
                            minMM: Float = 12,
                            skip: Set<String> = [],
                            trace: ((String) -> Void)? = nil) -> [Cut] {
        guard !footprints.isEmpty, positions.count > 32 else { trace?("mesh troppo piccola"); return [] }
        let (center, axis) = principalAxis(positions)
        let base = simd_dot(center, axis)
        let (edges, radius, t) = profile(positions, center: center, axis: axis, bins: bins)
        guard edges.count == bins + 1 else { return [] }
        let valid = (0..<bins).filter { radius[$0] > 0 }
        guard valid.count >= 6, let lo = t.min(), let hi = t.max() else { return [] }
        let span = hi - lo
        guard span > 0 else { return [] }
        let peak = valid.max(by: { radius[$0] < radius[$1] }) ?? valid[0]
        // Le impronte arrivano in coordinate assolute: qui diventano relative
        // al baricentro, come il profilo.
        let feet = footprints.map { ($0.0 - base, $0.1 - base) }

        var out: [Cut] = []
        for end in 0...1 {
            let label = end == 0 ? "prossimale" : "distale"
            if skip.contains(label) { continue }
            let tip = end == 0 ? lo : hi
            let here = feet.filter { min(abs($0.0 - tip), abs($0.1 - tip)) < span * 0.30 }
            guard !here.isEmpty else {
                let nearest = feet.map { min(abs($0.0 - tip), abs($0.1 - tip)) }.min() ?? 0
                trace?(String(format: "%@: nessuna impronta entro il 30%% dell'estremità (la più vicina a %.0f mm, estensione %.0f)", label, nearest, span))
                continue
            }
            // Bordo dell'impronta rivolto al ventre.
            let border = end == 0 ? (here.map(\.1).max() ?? tip) : (here.map(\.0).min() ?? tip)
            var plane = border

            let sweep: [Int] = end == 0
                ? stride(from: peak - 1, through: valid[0], by: -1).filter { radius[$0] > 0 }
                : stride(from: peak + 1, through: valid[valid.count - 1], by: 1).filter { $0 < bins && radius[$0] > 0 }
            if let j = sweep.min(by: { radius[$0] < radius[$1] }), radius[j] <= radius[peak] * ratio {
                let waist = (edges[j] + edges[j + 1]) / 2
                let between = end == 0 ? waist >= border : waist <= border
                if between && abs(waist - border) <= nearMM { plane = waist }
            }

            // Il taglio vale solo dove la sezione è già collassata: sul ventre
            // si starebbe tagliando muscolo, non tendine.
            let k = min(bins - 1, max(0, Int((plane - lo) / ((hi - lo) / Float(bins)))))
            let near = (max(0, k - 1)...min(bins - 1, k + 1)).filter { radius[$0] > 0 }
            let waistRadius = near.map { radius[$0] }.min() ?? radius[peak]
            guard waistRadius <= radius[peak] * ratio else {
                trace?(String(format: "%@: al taglio la sezione è ancora larga (raggio %.1f su %.1f = %.0f%%)", label, waistRadius, radius[peak], waistRadius / radius[peak] * 100))
                continue
            }

            let length = end == 0 ? plane - lo : hi - plane
            guard length >= minMM, length <= span * 0.45 else {
                trace?(String(format: "%@: lunghezza %.0f mm fuori dai limiti (12 mm … %.0f mm)", label, length, span * 0.45))
                continue
            }
            out.append(Cut(axis: axis, offset: plane + base, positiveSide: end == 1,
                           label: end == 0 ? "prossimale" : "distale",
                           waistRadius: waistRadius, bellyRadius: radius[peak],
                           fraction: length / span))
        }
        return out
    }

    /// Divide la mesh con il piano `axis · x = offset`, tagliando i triangoli
    /// che lo attraversano. Restituisce (lato negativo, lato positivo).
    ///
    /// Due cautele, entrambe venute da difetti visti sul retto del femore:
    /// - i vertici a meno di `snap` dal piano vi vengono portati sopra e
    ///   appartengono a entrambi i lati, altrimenti il taglio produce
    ///   triangoli-scheggia di area quasi nulla;
    /// - i triangoli tagliati conservano il verso dell'originale. La prima
    ///   versione riordinava i vertici per lato e ne capovolgeva alcuni: le
    ///   loro normali si sottraevano a quelle dei vicini e la giunzione fra
    ///   ventre e tendine appariva come una tacca scura.
    public static func split(_ mesh: Mesh, axis: SIMD3<Float>, offset: Float,
                             snap: Float = 0.25) -> (Mesh, Mesh) {
        var positions = mesh.positions
        var s = positions.map { simd_dot($0, axis) - offset }
        for i in s.indices where abs(s[i]) < snap {
            positions[i] -= axis * s[i]
            s[i] = 0
        }
        var verts: [[SIMD3<Float>]] = [[], []]
        var faces: [[UInt32]] = [[], []]
        var remap: [[Int: UInt32]] = [[:], [:]]
        var cutCache: [[UInt64: UInt32]] = [[:], [:]]

        func original(_ side: Int, _ i: Int) -> UInt32 {
            if let m = remap[side][i] { return m }
            let idx = UInt32(verts[side].count)
            verts[side].append(positions[i])
            remap[side][i] = idx
            return idx
        }
        func onPlane(_ side: Int, _ a: Int, _ b: Int) -> UInt32 {
            let key = a < b ? UInt64(a) << 32 | UInt64(b) : UInt64(b) << 32 | UInt64(a)
            if let m = cutCache[side][key] { return m }
            // Sempre dallo stesso estremo, così i due lati calcolano lo
            // stesso punto al bit e la giunzione resta chiusa.
            let (p, q) = a < b ? (a, b) : (b, a)
            let f = s[p] / (s[p] - s[q])
            let point = positions[p] + (positions[q] - positions[p]) * f
            let idx = UInt32(verts[side].count)
            verts[side].append(point)
            cutCache[side][key] = idx
            return idx
        }
        func emit(_ side: Int, _ a: UInt32, _ b: UInt32, _ c: UInt32) {
            guard a != b, b != c, a != c else { return }
            faces[side].append(contentsOf: [a, b, c])
        }
        let sideOf: (Float) -> Int = { $0 > 0 ? 1 : ($0 < 0 ? 0 : -1) }   // -1 = sul piano

        var k = 0
        while k + 2 < mesh.indices.count {
            let v = [Int(mesh.indices[k]), Int(mesh.indices[k + 1]), Int(mesh.indices[k + 2])]
            k += 3
            guard v.allSatisfy({ $0 < positions.count }) else { continue }
            let sides = v.map { sideOf(s[$0]) }
            let hasPos = sides.contains(1), hasNeg = sides.contains(0)
            if !hasPos {
                emit(0, original(0, v[0]), original(0, v[1]), original(0, v[2])); continue
            }
            if !hasNeg {
                emit(1, original(1, v[0]), original(1, v[1]), original(1, v[2])); continue
            }
            if let z = sides.firstIndex(of: -1) {
                // Un vertice sul piano, uno per lato: due triangoli che
                // condividono il vertice sul piano e il punto di taglio.
                let a = v[z], b = v[(z + 1) % 3], c = v[(z + 2) % 3]
                let sb = sides[(z + 1) % 3], sc = sides[(z + 2) % 3]
                emit(sb, original(sb, a), original(sb, b), onPlane(sb, b, c))
                emit(sc, original(sc, a), onPlane(sc, b, c), original(sc, c))
                continue
            }
            // Nessun vertice sul piano: quello isolato diventa il primo con
            // una rotazione ciclica, che conserva il verso.
            let lone = sides.firstIndex { sv in sides.filter { $0 == sv }.count == 1 }!
            let a = v[lone], b = v[(lone + 1) % 3], c = v[(lone + 2) % 3]
            let x = sides[lone], y = 1 - x
            emit(x, original(x, a), onPlane(x, a, b), onPlane(x, a, c))
            emit(y, onPlane(y, a, b), original(y, b), original(y, c))
            emit(y, onPlane(y, a, b), original(y, c), onPlane(y, a, c))
        }
        return (Mesh(positions: verts[0], indices: faces[0]),
                Mesh(positions: verts[1], indices: faces[1]))
    }

    /// Normali per area dalle facce.
    public static func normals(_ mesh: Mesh) -> [SIMD3<Float>] {
        var n = [SIMD3<Float>](repeating: .zero, count: mesh.positions.count)
        var k = 0
        while k + 2 < mesh.indices.count {
            let a = Int(mesh.indices[k]), b = Int(mesh.indices[k + 1]), c = Int(mesh.indices[k + 2])
            k += 3
            guard a < n.count, b < n.count, c < n.count else { continue }
            let f = simd_cross(mesh.positions[b] - mesh.positions[a],
                               mesh.positions[c] - mesh.positions[a])
            n[a] += f; n[b] += f; n[c] += f
        }
        for i in n.indices {
            let l = simd_length(n[i])
            n[i] = l > 1e-6 ? n[i] / l : SIMD3(0, 1, 0)
        }
        return n
    }
}
