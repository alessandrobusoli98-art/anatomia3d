import Foundation
import simd

/// Lamina adagiata su una superficie: il modo in cui gli atlanti disegnano
/// un'aponeurosi che il dataset non ha. Il dominio della lamina viene da
/// punti di repere veri (tuberosità, teste delle ossa, impronte, margini di
/// muscoli); la sua quota viene dalle superfici che riveste, raggiunte con un
/// raggio dall'esterno. È una ricostruzione, e va dichiarata tale: i reperi
/// sono dati, la lamina fra di essi no.
public enum SheetWrap {

    public struct Mesh {
        public var positions: [SIMD3<Float>]
        public var indices: [UInt32]
    }

    /// Triangoli dei supporti indicizzati nel piano della lamina, per
    /// lanciare raggi lungo `direction` in fretta.
    public struct RayField {
        let e1: SIMD3<Float>, e2: SIMD3<Float>, d: SIMD3<Float>
        let cell: Float
        var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        var cells: [SIMD2<Int32>: [Int]] = [:]

        public init(direction: SIMD3<Float>, meshes: [TendonBridge.Mesh], cell: Float = 4) {
            d = simd_normalize(direction)
            let helper: SIMD3<Float> = abs(d.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
            e1 = simd_normalize(simd_cross(d, helper))
            e2 = simd_cross(d, e1)
            self.cell = cell
            for m in meshes {
                var k = 0
                while k + 2 < m.indices.count {
                    let a = m.positions[Int(m.indices[k])], b = m.positions[Int(m.indices[k + 1])]
                    let c = m.positions[Int(m.indices[k + 2])]
                    k += 3
                    let t = tris.count
                    tris.append((a, b, c))
                    let pa = plane(a), pb = plane(b), pc = plane(c)
                    let lo = key(simd_min(simd_min(pa, pb), pc)), hi = key(simd_max(simd_max(pa, pb), pc))
                    for x in lo.x...hi.x { for y in lo.y...hi.y { cells[SIMD2(x, y), default: []].append(t) } }
                }
            }
        }

        public func plane(_ p: SIMD3<Float>) -> SIMD2<Float> { SIMD2(simd_dot(p, e1), simd_dot(p, e2)) }
        func key(_ q: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((q.x / cell).rounded(.down)), Int32((q.y / cell).rounded(.down))) }

        /// Primo punto colpito da un raggio che parte fuori dal corpo, nel
        /// punto `q` del piano, e viaggia verso l'interno (contro `d`).
        public func hit(_ q: SIMD2<Float>, from depth: Float) -> SIMD3<Float>? {
            let origin = e1 * q.x + e2 * q.y + d * depth
            let dir = -d
            var best = Float.greatestFiniteMagnitude
            for t in cells[key(q)] ?? [] {
                let (a, b, c) = tris[t]
                let ab = b - a, ac = c - a
                let h = simd_cross(dir, ac)
                let det = simd_dot(ab, h)
                if abs(det) < 1e-9 { continue }
                let f = 1 / det
                let s = origin - a
                let u = f * simd_dot(s, h)
                if u < 0 || u > 1 { continue }
                let qv = simd_cross(s, ab)
                let v = f * simd_dot(dir, qv)
                if v < 0 || u + v > 1 { continue }
                let tt = f * simd_dot(ac, qv)
                if tt > 0 && tt < best { best = tt }
            }
            return best < .greatestFiniteMagnitude ? origin + dir * best : nil
        }
    }

    /// Una porzione della lamina: superficie rigata fra due polilinee
    /// (bordo sinistro e destro, dalla stessa estremità all'altra).
    public struct Strip {
        public var left: [SIMD3<Float>]
        public var right: [SIMD3<Float>]
        public init(left: [SIMD3<Float>], right: [SIMD3<Float>]) { self.left = left; self.right = right }
    }

    static func sample(_ poly: [SIMD3<Float>], _ t: Float) -> SIMD3<Float> {
        guard poly.count > 1 else { return poly.first ?? .zero }
        var lengths: [Float] = [0]
        for i in 1..<poly.count { lengths.append(lengths[i - 1] + simd_distance(poly[i], poly[i - 1])) }
        let target = t * lengths[lengths.count - 1]
        for i in 1..<poly.count where lengths[i] >= target {
            let seg = lengths[i] - lengths[i - 1]
            let f = seg > 1e-6 ? (target - lengths[i - 1]) / seg : 0
            return poly[i - 1] + (poly[i] - poly[i - 1]) * f
        }
        return poly[poly.count - 1]
    }

    /// Costruisce la lamina: ogni punto della griglia (u lungo i bordi, v fra
    /// i due bordi) cade sul primo supporto incontrato dall'esterno, più
    /// `offset`; dove il raggio non trova niente il punto prende la quota dei
    /// vicini, così la lamina non si buca ai margini del corpo.
    public static func build(strips: [Strip], field: RayField, offset: Float, stepMM: Float = 2.5,
                             depth: Float) -> Mesh {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for strip in strips {
            let lenL = zip(strip.left, strip.left.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
            let lenR = zip(strip.right, strip.right.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
            let nu = max(3, Int(max(lenL, lenR) / stepMM) + 1)
            let width = (simd_distance(strip.left[0], strip.right[0]) + simd_distance(strip.left.last!, strip.right.last!)) * 0.5
            let nv = max(2, Int(width / stepMM) + 1)
            var grid = [SIMD3<Float>?](repeating: nil, count: nu * nv)
            var heights = [Float?](repeating: nil, count: nu * nv)
            for i in 0..<nu {
                let u = Float(i) / Float(nu - 1)
                let l = sample(strip.left, u), r = sample(strip.right, u)
                for j in 0..<nv {
                    let v = Float(j) / Float(nv - 1)
                    let p = l + (r - l) * v
                    let q = field.plane(p)
                    if let h = field.hit(q, from: depth) {
                        let z = simd_dot(h, field.d) + offset
                        heights[i * nv + j] = z
                        grid[i * nv + j] = field.e1 * q.x + field.e2 * q.y + field.d * z
                    } else {
                        grid[i * nv + j] = nil
                        heights[i * nv + j] = nil
                    }
                }
            }
            // Riempimento delle mancanze con la media dei vicini noti, a passi.
            for _ in 0..<8 {
                var next = heights
                for i in 0..<nu { for j in 0..<nv where heights[i * nv + j] == nil {
                    var sum: Float = 0, n: Float = 0
                    for (di, dj) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let ii = i + di, jj = j + dj
                        guard ii >= 0, ii < nu, jj >= 0, jj < nv, let h = heights[ii * nv + jj] else { continue }
                        sum += h; n += 1
                    }
                    if n > 0 { next[i * nv + j] = sum / n }
                }}
                heights = next
            }
            for i in 0..<nu { for j in 0..<nv where grid[i * nv + j] == nil {
                let u = Float(i) / Float(nu - 1), v = Float(j) / Float(nv - 1)
                let p = sample(strip.left, u) + (sample(strip.right, u) - sample(strip.left, u)) * v
                let q = field.plane(p)
                let z = heights[i * nv + j] ?? simd_dot(p, field.d)
                grid[i * nv + j] = field.e1 * q.x + field.e2 * q.y + field.d * z
            }}
            let base = UInt32(positions.count)
            positions.append(contentsOf: grid.map { $0! })
            for i in 0..<(nu - 1) { for j in 0..<(nv - 1) {
                let a = base + UInt32(i * nv + j), b = base + UInt32(i * nv + j + 1)
                let c = base + UInt32((i + 1) * nv + j), d = base + UInt32((i + 1) * nv + j + 1)
                indices.append(contentsOf: [a, c, b, b, c, d])
            }}
        }
        // Normali verso l'esterno (lungo d): si guarda il primo triangolo.
        if indices.count >= 3 {
            let a = positions[Int(indices[0])], b = positions[Int(indices[1])], c = positions[Int(indices[2])]
            if simd_dot(simd_cross(b - a, c - a), field.d) < 0 {
                for k in stride(from: 0, to: indices.count - 2, by: 3) { indices.swapAt(k + 1, k + 2) }
            }
        }
        return Mesh(positions: positions, indices: indices)
    }
}
