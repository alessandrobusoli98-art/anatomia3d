import Foundation
import simd

/// Raccordo tendineo fra l'estremità di un ventre muscolare e la sua impronta
/// di inserzione, dove la mesh del dataset si ferma prima dell'osso.
///
/// È geometria ricostruita, e come tale va dichiarata: la forma è
/// un'interpolazione fra due dati veri — la sezione del muscolo dove la mesh
/// finisce e il contorno dell'impronta sull'osso — lungo una curva che parte
/// nella direzione del ventre e arriva radente alla superficie ossea. Niente
/// di ciò che sta in mezzo viene da un'osservazione.
public enum TendonBridge {

    public struct Mesh {
        public var positions: [SIMD3<Float>]
        public var indices: [UInt32]
        public init(positions: [SIMD3<Float>], indices: [UInt32]) {
            self.positions = positions; self.indices = indices
        }
    }

    public struct Result {
        public var mesh: Mesh
        /// Piano della giunzione col ventre: normale verso il tendine, distanza.
        public var junction: SIMD4<Float>
        /// Frazione dei vertici finiti dentro un osso, dopo la correzione.
        public var insideBone: Float
        /// Di quanto la curva è stata allontanata dall'osso, in mm.
        public var lift: Float
        public var lengthMM: Float
    }

    // MARK: Algebra

    /// Autovettori di una matrice simmetrica 3×3 in ordine di autovalore
    /// decrescente, per iterazione di potenza con deflazione.
    public static func eigenvectors(_ m: simd_float3x3) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        func power(_ a: simd_float3x3, _ start: SIMD3<Float>) -> SIMD3<Float> {
            var v = simd_normalize(start)
            for _ in 0..<48 {
                let n = a * v
                let l = simd_length(n)
                if l < 1e-12 { break }
                v = n / l
            }
            return v
        }
        let e1 = power(m, SIMD3(0.31, 1, 0.23))
        let l1 = simd_dot(e1, m * e1)
        let m2 = m - simd_float3x3(columns: (e1 * e1.x * l1, e1 * e1.y * l1, e1 * e1.z * l1))
        let seed = simd_normalize(simd_cross(e1, abs(e1.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)))
        let e2 = power(m2, seed)
        let e3 = simd_normalize(simd_cross(e1, e2))
        return (e1, e2, e3)
    }

    public static func covariance(_ pts: [SIMD3<Float>], center: SIMD3<Float>) -> simd_float3x3 {
        var m = simd_float3x3(0)
        for p in pts {
            let d = p - center
            m += simd_float3x3(columns: (d * d.x, d * d.y, d * d.z))
        }
        return m
    }

    public static func minDistance(_ a: [SIMD3<Float>], _ b: [SIMD3<Float>]) -> Float {
        guard !a.isEmpty, !b.isEmpty else { return .greatestFiniteMagnitude }
        let sa = stride(from: 0, to: a.count, by: max(1, a.count / 600)).map { a[$0] }
        let sb = stride(from: 0, to: b.count, by: max(1, b.count / 400)).map { b[$0] }
        var best = Float.greatestFiniteMagnitude
        for p in sa { for q in sb { best = min(best, simd_distance_squared(p, q)) } }
        return best.squareRoot()
    }

    // MARK: Sezione del muscolo

    /// Contorno della mesh sul piano `axis · x = offset`, campionato in
    /// `samples` punti a passo angolare uniforme attorno al suo baricentro.
    /// Sono punti veri della superficie: il raccordo parte da qui.
    public static func slice(_ mesh: Mesh, axis: SIMD3<Float>, offset: Float, samples: Int = 24)
        -> [SIMD3<Float>]? {
        var hits: [SIMD3<Float>] = []
        let p = mesh.positions
        let s = p.map { simd_dot($0, axis) - offset }
        var k = 0
        while k + 2 < mesh.indices.count {
            let tri = [Int(mesh.indices[k]), Int(mesh.indices[k + 1]), Int(mesh.indices[k + 2])]
            k += 3
            for e in 0..<3 {
                let a = tri[e], b = tri[(e + 1) % 3]
                if (s[a] < 0) != (s[b] < 0) {
                    let t = s[a] / (s[a] - s[b])
                    hits.append(p[a] + (p[b] - p[a]) * t)
                }
            }
        }
        guard hits.count >= 8 else { return nil }
        let c = hits.reduce(.zero, +) / Float(hits.count)
        let u = simd_normalize(simd_cross(axis, abs(axis.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)))
        let v = simd_cross(axis, u)
        let angles = hits.map { atan2(simd_dot($0 - c, v), simd_dot($0 - c, u)) }
        var ring: [SIMD3<Float>] = []
        for i in 0..<samples {
            let target = -Float.pi + (Float(i) + 0.5) * 2 * .pi / Float(samples)
            var best = 0, bestD = Float.greatestFiniteMagnitude
            var sum = SIMD3<Float>.zero, n: Float = 0
            for (j, a) in angles.enumerated() {
                var d = abs(a - target); if d > .pi { d = 2 * .pi - d }
                if d < bestD { bestD = d; best = j }
                if d < .pi / Float(samples) { sum += hits[j]; n += 1 }
            }
            // Media dei punti nello spicchio, se ce ne sono: il contorno
            // campionato non salta fra due triangoli vicini.
            ring.append(n > 0 ? sum / n : hits[best])
        }
        return ring
    }

    // MARK: Costruzione

    /// `muscle`: mesh del ventre; `axisOut`: asse del ventre, verso
    /// l'estremità da raccordare; `footprint`: vertici dell'impronta sull'osso;
    /// `insideBone`: frazione di punti dentro un osso, per allontanare la curva.
    ///
    /// `share`: quando più raccordi partono dalla stessa estremità (le quattro
    /// linguette del flessore lungo delle dita), ognuno prende una frazione
    /// della sezione, spostata verso il proprio bersaglio, invece di partire
    /// tutti dall'intero contorno sovrapposti.
    public static func build(muscle: Mesh, axisOut: SIMD3<Float>, footprint: [SIMD3<Float>],
                             share: Int = 1, bones: [TriangleGrid]) -> Result? {
        let d0 = simd_normalize(axisOut)
        let t = muscle.positions.map { simd_dot($0, d0) }
        guard let tEnd = t.max(), let tStart = t.min() else { return nil }
        let span = tEnd - tStart
        // La sezione si prende un po' indietro dalla punta: la calotta
        // terminale è spesso appuntita e non rappresenta il ventre.
        let back = min(8, max(2.5, span * 0.02))
        guard let ring0 = slice(muscle, axis: d0, offset: tEnd - back) else { return nil }
        let c0 = ring0.reduce(.zero, +) / Float(ring0.count)

        // Impronta: piano (normale verso l'esterno dell'osso, cioè verso il
        // muscolo), contorno e verso di arrivo radente alla superficie.
        let c1 = footprint.reduce(.zero, +) / Float(footprint.count)
        let (fe1, _, fn) = eigenvectors(covariance(footprint, center: c1))
        var n1 = fn
        if simd_dot(n1, c0 - c1) < 0 { n1 = -n1 }
        _ = fe1
        var approach = (c1 - c0) - n1 * simd_dot(c1 - c0, n1)
        if simd_length(approach) < 1e-3 { approach = d0 - n1 * simd_dot(d0, n1) }
        let d1 = simd_normalize(approach)
        let ew = simd_normalize(simd_cross(n1, d1))
        let along = footprint.map { simd_dot($0 - c1, d1) }.max() ?? 0
        let width = max(2.0, footprint.map { abs(simd_dot($0 - c1, ew)) }.max() ?? 2)
        let thickness: Float = 1.6

        // Sezione di partenza in coordinate locali (u0, v0) ⊥ d0.
        var u0 = ring0[0] - c0
        u0 = simd_normalize(u0 - d0 * simd_dot(u0, d0))
        let v0 = simd_cross(d0, u0)
        var local0 = ring0.map { SIMD2(simd_dot($0 - c0, u0), simd_dot($0 - c0, v0)) }
        // Verso antiorario attorno a d0, come il contorno di arrivo.
        var area: Float = 0
        for i in 0..<local0.count {
            let a = local0[i], b = local0[(i + 1) % local0.count]
            area += a.x * b.y - b.x * a.y
        }
        var startRing = ring0
        if area < 0 { startRing.reverse(); local0.reverse() }
        if share > 1 {
            // Frazione della sezione, spostata dal lato del bersaglio.
            let scale = 1 / Float(share).squareRoot()
            var toward = (c1 - c0) - d0 * simd_dot(c1 - c0, d0)
            toward = simd_length(toward) > 1e-3 ? simd_normalize(toward) : u0
            let shift = SIMD2(simd_dot(toward, u0), simd_dot(toward, v0))
            let r = local0.map { simd_length($0) }.max() ?? 1
            local0 = local0.map { $0 * scale + shift * (r * (1 - scale)) }
            startRing = local0.map { c0 + u0 * $0.x + v0 * $0.y }
        }
        let r0 = local0.map { simd_length($0) }.max() ?? 1

        let samples = ring0.count
        func endLocal(lift: Float) -> (center: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>, local: [SIMD2<Float>]) {
            let center = c1 + n1 * (thickness + 0.6 + lift) + d1 * along
            let local = (0..<samples).map { i -> SIMD2<Float> in
                let a = -Float.pi + (Float(i) + 0.5) * 2 * .pi / Float(samples)
                // Sezione a lente appoggiata sull'osso: larga quanto l'impronta
                // e sottile; mai più larga del ventre da cui parte.
                return SIMD2(min(width, r0 * 1.2) * cos(a), thickness * sin(a))
            }
            return (center, ew, n1, local)
        }

        // Percorso: curva di partenza, poi polilinea spinta fuori dalle ossa e
        // lisciata, finché non le attraversa più. Un tendine gira attorno a un
        // osso (lo psoas sul collo del femore), non ci passa dentro.
        let end = endLocal(lift: 0)
        let p0 = c0, p3 = end.center
        let straight = simd_distance(p0, p3)
        let p1 = p0 + d0 * (straight * 0.38)
        let p2 = p3 - d1 * (straight * 0.38)
        let n = max(8, Int(straight / 2.5))
        var path: [SIMD3<Float>] = (0..<n).map { i in
            let s = Float(i) / Float(n - 1), q = 1 - s
            return p0 * (q * q * q) + p1 * (3 * q * q * s) + p2 * (3 * q * s * s) + p3 * (s * s * s)
        }
        let margin = thickness + 1.5
        var pushed: Float = 0
        for _ in 0..<30 {
            var moved = false
            for i in 1..<(n - 1) {
                var p = path[i]
                for g in bones {
                    if g.contains(p) {
                        guard let (c, d) = g.closestPoint(p, limit: 60) else { continue }
                        let out = simd_length(c - p) > 1e-5 ? simd_normalize(c - p) : SIMD3(0, 1, 0)
                        p = c + out * margin
                        pushed = max(pushed, d + margin); moved = true
                    } else if let (c, d) = g.closestPoint(p, limit: margin), d < margin {
                        let out = simd_length(p - c) > 1e-5 ? simd_normalize(p - c) : SIMD3(0, 1, 0)
                        p = c + out * margin
                        pushed = max(pushed, margin - d); moved = true
                    }
                }
                path[i] = p
            }
            // Lisciatura, estremi fermi.
            for _ in 0..<2 {
                var next = path
                for i in 1..<(n - 1) { next[i] = path[i] * 0.5 + (path[i - 1] + path[i + 1]) * 0.25 }
                path = next
            }
            if !moved { break }
        }
        var cumulative: [Float] = [0]
        for i in 1..<n { cumulative.append(cumulative[i - 1] + simd_distance(path[i], path[i - 1])) }
        let length = cumulative[n - 1]

        // Trasporto parallelo del riferimento lungo la polilinea.
        func tangent(_ i: Int) -> SIMD3<Float> {
            let a = path[max(i - 1, 0)], b = path[min(i + 1, n - 1)]
            let d = b - a
            return simd_length(d) > 1e-6 ? simd_normalize(d) : d1
        }
        var frames: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        var u = u0
        for i in 0..<n {
            let tg = tangent(i)
            u = u - tg * simd_dot(u, tg)
            if simd_length(u) < 1e-4 { u = simd_cross(tg, abs(tg.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)) }
            u = simd_normalize(u)
            frames.append((tg, u, simd_cross(tg, u)))
        }
        let (tgE, uE, vE) = frames[n - 1]
        let wantU = simd_normalize(end.u - tgE * simd_dot(end.u, tgE))
        let twist = atan2(simd_dot(wantU, vE), simd_dot(wantU, uE))
        var positions: [SIMD3<Float>] = []
        for i in 0..<n {
            let s = length > 0 ? cumulative[i] / length : Float(i) / Float(n - 1)
            let w = s * s * (3 - 2 * s)
            let (tg, fu, fv) = frames[i]
            let a = twist * s
            let ru = fu * cos(a) + fv * sin(a)
            let rv = simd_cross(tg, ru)
            for k in 0..<samples {
                let l = local0[k] * (1 - w) + end.local[k] * w
                positions.append(path[i] + ru * l.x + rv * l.y)
            }
        }
        for k in 0..<samples { positions[k] = startRing[k] }
        var indices: [UInt32] = []
        for i in 0..<(n - 1) {
            for k in 0..<samples {
                let a = UInt32(i * samples + k), b = UInt32(i * samples + (k + 1) % samples)
                let c = UInt32((i + 1) * samples + k), d = UInt32((i + 1) * samples + (k + 1) % samples)
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        let endCenter = UInt32(positions.count)
        positions.append(end.center)
        let last = (n - 1) * samples
        for k in 0..<samples {
            indices.append(contentsOf: [UInt32(last + k), UInt32(last + (k + 1) % samples), endCenter])
        }
        do {
            let a = positions[Int(indices[0])], b = positions[Int(indices[1])], c = positions[Int(indices[2])]
            let outward = (a + b + c) / 3 - (path[0] + path[1]) * 0.5
            if simd_dot(simd_cross(b - a, c - a), outward) < 0 {
                for k in stride(from: 0, to: indices.count - 2, by: 3) { indices.swapAt(k + 1, k + 2) }
            }
        }
        let mesh = Mesh(positions: positions, indices: indices)
        var insideCount = 0
        for p in positions where bones.contains(where: { $0.contains(p) }) { insideCount += 1 }
        let inside = Float(insideCount) / Float(positions.count)
        let lift = pushed
        let junction = SIMD4(d0, simd_dot(d0, c0))
        return Result(mesh: mesh, junction: junction, insideBone: inside, lift: lift, lengthMM: length)
    }

    // MARK: Collisione con le ossa

    /// Frazione di punti interni a una delle mesh (parità del raggio lungo +x).
    public static func insideFraction(_ points: [SIMD3<Float>], meshes: [Mesh]) -> Float {
        guard !points.isEmpty, !meshes.isEmpty else { return 0 }
        var inside = 0
        for p in points {
            var crossings = 0
            for m in meshes {
                var k = 0
                while k + 2 < m.indices.count {
                    let a = m.positions[Int(m.indices[k])], b = m.positions[Int(m.indices[k + 1])]
                    let c = m.positions[Int(m.indices[k + 2])]
                    k += 3
                    // Scarto rapido: il triangolo deve stare davanti e attorno a p in y,z.
                    if max(a.x, b.x, c.x) < p.x { continue }
                    if min(a.y, b.y, c.y) > p.y || max(a.y, b.y, c.y) < p.y { continue }
                    if min(a.z, b.z, c.z) > p.z || max(a.z, b.z, c.z) < p.z { continue }
                    // Intersezione raggio (+x) / triangolo, in 2D sul piano yz.
                    let e1 = b - a, e2 = c - a
                    let dir = SIMD3<Float>(1, 0, 0)
                    let h = simd_cross(dir, e2)
                    let det = simd_dot(e1, h)
                    if abs(det) < 1e-9 { continue }
                    let f = 1 / det
                    let s = p - a
                    let uu = f * simd_dot(s, h)
                    if uu < 0 || uu > 1 { continue }
                    let q = simd_cross(s, e1)
                    let vv = f * simd_dot(dir, q)
                    if vv < 0 || uu + vv > 1 { continue }
                    let tt = f * simd_dot(e2, q)
                    if tt > 1e-4 { crossings += 1 }
                }
            }
            if crossings % 2 == 1 { inside += 1 }
        }
        return Float(inside) / Float(points.count)
    }

    // MARK: Distanza dalla superficie

    /// Triangoli di una mesh in celle regolari, per interrogare in fretta la
    /// distanza di un punto dalla superficie.
    public struct TriangleGrid {
        let mesh: Mesh
        let cell: Float
        var cells: [SIMD3<Int32>: [Int]] = [:]

        public init(_ mesh: Mesh, cell: Float = 6) {
            self.mesh = mesh; self.cell = cell
            var k = 0
            while k + 2 < mesh.indices.count {
                let a = mesh.positions[Int(mesh.indices[k])], b = mesh.positions[Int(mesh.indices[k + 1])]
                let c = mesh.positions[Int(mesh.indices[k + 2])]
                let lo = key(simd_min(simd_min(a, b), c)), hi = key(simd_max(simd_max(a, b), c))
                for x in lo.x...hi.x { for y in lo.y...hi.y { for z in lo.z...hi.z {
                    cells[SIMD3(x, y, z), default: []].append(k)
                }}}
                k += 3
            }
        }

        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> {
            SIMD3(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)), Int32((p.z / cell).rounded(.down)))
        }

        static func closest(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float {
            // Ericson, Real-Time Collision Detection, 5.1.5.
            let ab = b - a, ac = c - a, ap = p - a
            let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
            if d1 <= 0 && d2 <= 0 { return simd_distance(p, a) }
            let bp = p - b
            let d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
            if d3 >= 0 && d4 <= d3 { return simd_distance(p, b) }
            let vc = d1 * d4 - d3 * d2
            if vc <= 0 && d1 >= 0 && d3 <= 0 { return simd_distance(p, a + ab * (d1 / (d1 - d3))) }
            let cp = p - c
            let d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
            if d6 >= 0 && d5 <= d6 { return simd_distance(p, c) }
            let vb = d5 * d2 - d1 * d6
            if vb <= 0 && d2 >= 0 && d6 <= 0 { return simd_distance(p, a + ac * (d2 / (d2 - d6))) }
            let va = d3 * d6 - d5 * d4
            if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 {
                let w = (d4 - d3) / ((d4 - d3) + (d5 - d6))
                return simd_distance(p, b + (c - b) * w)
            }
            let denom = 1 / (va + vb + vc)
            return simd_distance(p, a + ab * (vb * denom) + ac * (vc * denom))
        }

        /// Vero se il punto sta dentro la mesh (parità del raggio lungo +x).
        public func contains(_ p: SIMD3<Float>) -> Bool {
            var crossings = 0
            var k = 0
            let dir = SIMD3<Float>(1, 0, 0)
            while k + 2 < mesh.indices.count {
                let a = mesh.positions[Int(mesh.indices[k])], b = mesh.positions[Int(mesh.indices[k + 1])]
                let c = mesh.positions[Int(mesh.indices[k + 2])]
                k += 3
                if max(a.x, b.x, c.x) < p.x { continue }
                if min(a.y, b.y, c.y) > p.y || max(a.y, b.y, c.y) < p.y { continue }
                if min(a.z, b.z, c.z) > p.z || max(a.z, b.z, c.z) < p.z { continue }
                let e1 = b - a, e2 = c - a
                let h = simd_cross(dir, e2)
                let det = simd_dot(e1, h)
                if abs(det) < 1e-9 { continue }
                let f = 1 / det
                let s = p - a
                let uu = f * simd_dot(s, h)
                if uu < 0 || uu > 1 { continue }
                let q = simd_cross(s, e1)
                let vv = f * simd_dot(dir, q)
                if vv < 0 || uu + vv > 1 { continue }
                if f * simd_dot(e2, q) > 1e-4 { crossings += 1 }
            }
            return crossings % 2 == 1
        }

        /// Punto della superficie più vicino, con la distanza, entro `limit`.
        public func closestPoint(_ p: SIMD3<Float>, limit: Float) -> (point: SIMD3<Float>, distance: Float)? {
            let lo = key(p - SIMD3(repeating: limit)), hi = key(p + SIMD3(repeating: limit))
            var best = Float.greatestFiniteMagnitude
            var bestPoint = p
            for x in lo.x...hi.x { for y in lo.y...hi.y { for z in lo.z...hi.z {
                for k in cells[SIMD3(x, y, z)] ?? [] {
                    let a = mesh.positions[Int(mesh.indices[k])], b = mesh.positions[Int(mesh.indices[k + 1])]
                    let c = mesh.positions[Int(mesh.indices[k + 2])]
                    let q = Self.closestPointOnTriangle(p, a, b, c)
                    let d = simd_distance(p, q)
                    if d < best { best = d; bestPoint = q }
                }
            }}}
            return best <= limit ? (bestPoint, best) : nil
        }

        static func closestPointOnTriangle(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> SIMD3<Float> {
            let ab = b - a, ac = c - a, ap = p - a
            let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
            if d1 <= 0 && d2 <= 0 { return a }
            let bp = p - b
            let d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
            if d3 >= 0 && d4 <= d3 { return b }
            let vc = d1 * d4 - d3 * d2
            if vc <= 0 && d1 >= 0 && d3 <= 0 { return a + ab * (d1 / (d1 - d3)) }
            let cp = p - c
            let d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
            if d6 >= 0 && d5 <= d6 { return c }
            let vb = d5 * d2 - d1 * d6
            if vb <= 0 && d2 >= 0 && d6 <= 0 { return a + ac * (d2 / (d2 - d6)) }
            let va = d3 * d6 - d5 * d4
            if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 {
                let w = (d4 - d3) / ((d4 - d3) + (d5 - d6))
                return b + (c - b) * w
            }
            let denom = 1 / (va + vb + vc)
            return a + ab * (vb * denom) + ac * (vc * denom)
        }

        /// Distanza dalla superficie, o nil se oltre `limit`.
        public func distance(_ p: SIMD3<Float>, limit: Float) -> Float? {
            let lo = key(p - SIMD3(repeating: limit)), hi = key(p + SIMD3(repeating: limit))
            var best = Float.greatestFiniteMagnitude
            for x in lo.x...hi.x { for y in lo.y...hi.y { for z in lo.z...hi.z {
                for k in cells[SIMD3(x, y, z)] ?? [] {
                    let d = Self.closest(p, mesh.positions[Int(mesh.indices[k])],
                                         mesh.positions[Int(mesh.indices[k + 1])],
                                         mesh.positions[Int(mesh.indices[k + 2])])
                    if d < best { best = d }
                }
            }}}
            return best <= limit ? best : nil
        }
    }
}
