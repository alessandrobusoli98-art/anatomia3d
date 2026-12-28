import Foundation
import simd
import AnatomyCore

/// Geometria grezza di una mesh importata, prima della scrittura nel pack.
public struct RawMesh {
    public var name: String
    public var positions: [SIMD3<Float>]
    public var normals: [SIMD3<Float>]
    public var indices: [UInt32]

    public init(name: String = "", positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], indices: [UInt32] = []) {
        self.name = name; self.positions = positions; self.normals = normals; self.indices = indices
    }

    public var triangleCount: Int { indices.count / 3 }
    public var isEmpty: Bool { positions.isEmpty || indices.count < 3 }

    public var bounds: (min: SIMD3<Float>, max: SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for p in positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return (lo, hi)
    }

    public mutating func append(_ other: RawMesh) {
        let base = UInt32(positions.count)
        positions.append(contentsOf: other.positions)
        normals.append(contentsOf: other.normals)
        indices.append(contentsOf: other.indices.map { $0 + base })
    }

    public mutating func transform(scale: Float, offset: SIMD3<Float>) {
        guard scale != 1 || offset != .zero else { return }
        for i in positions.indices { positions[i] = positions[i] * scale + offset }
    }
}

public enum MeshGeometry {

    /// Normali per vertice pesate sull'area dei triangoli adiacenti.
    public static func computeNormals(positions: [SIMD3<Float>], indices: [UInt32]) -> [SIMD3<Float>] {
        var acc = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var i = 0
        while i + 2 < indices.count {
            let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
            i += 3
            guard a < positions.count, b < positions.count, c < positions.count else { continue }
            let p0 = positions[a], p1 = positions[b], p2 = positions[c]
            // Il prodotto vettoriale non normalizzato pesa già per il doppio dell'area.
            let n = simd_cross(p1 - p0, p2 - p0)
            acc[a] += n; acc[b] += n; acc[c] += n
        }
        for j in acc.indices {
            let len = simd_length(acc[j])
            acc[j] = len > 1e-12 ? acc[j] / len : SIMD3<Float>(0, 1, 0)
        }
        return acc
    }

    /// Salda i vertici coincidenti entro una tolleranza, con griglia hash.
    /// Riduce il numero di vertici e rende le normali continue.
    public static func weld(positions: [SIMD3<Float>], indices: [UInt32], tolerance: Float)
        -> (positions: [SIMD3<Float>], indices: [UInt32]) {
        guard !positions.isEmpty, tolerance > 0 else { return (positions, indices) }
        let inv = 1.0 / tolerance
        var map = [SIMD3<Int32>: UInt32](minimumCapacity: positions.count)
        var newPositions: [SIMD3<Float>] = []
        newPositions.reserveCapacity(positions.count)
        var remap = [UInt32](repeating: 0, count: positions.count)
        for (i, p) in positions.enumerated() {
            let key = SIMD3<Int32>(Int32((p.x * inv).rounded()), Int32((p.y * inv).rounded()), Int32((p.z * inv).rounded()))
            if let existing = map[key] {
                remap[i] = existing
            } else {
                let idx = UInt32(newPositions.count)
                map[key] = idx
                newPositions.append(p)
                remap[i] = idx
            }
        }
        var out: [UInt32] = []
        out.reserveCapacity(indices.count)
        var t = 0
        while t + 2 < indices.count {
            let a = remap[Int(indices[t])], b = remap[Int(indices[t + 1])], c = remap[Int(indices[t + 2])]
            t += 3
            if a != b && b != c && a != c { out.append(a); out.append(b); out.append(c) }
        }
        return (newPositions, out)
    }

    /// Area totale della superficie descritta dagli indici.
    static func surfaceArea(positions: [SIMD3<Float>], indices: [UInt32]) -> Float {
        var total: Float = 0
        var t = 0
        while t + 2 < indices.count {
            let a = positions[Int(indices[t])]
            let b = positions[Int(indices[t + 1])]
            let c = positions[Int(indices[t + 2])]
            total += simd_length(simd_cross(b - a, c - a)) * 0.5
            t += 3
        }
        return total
    }

    /// Livello di dettaglio ottenuto per clustering spaziale, scegliendo come
    /// rappresentante un vertice già esistente: il buffer dei vertici resta
    /// condiviso fra i livelli e il pack memorizza solo indici.
    public static func decimateIndexOnly(positions: [SIMD3<Float>], indices: [UInt32], cellSize: Float) -> [UInt32] {
        guard cellSize > 0, positions.count > 3 else { return indices }
        let inv = 1.0 / cellSize
        // Per ogni cella conserva il vertice più vicino al centro della cella.
        var best = [SIMD3<Int32>: (index: UInt32, dist: Float)](minimumCapacity: positions.count / 4 + 1)
        var cellOf = [SIMD3<Int32>](repeating: .zero, count: positions.count)
        for (i, p) in positions.enumerated() {
            let cell = SIMD3<Int32>(Int32(floor(p.x * inv)), Int32(floor(p.y * inv)), Int32(floor(p.z * inv)))
            cellOf[i] = cell
            let center = (SIMD3<Float>(Float(cell.x), Float(cell.y), Float(cell.z)) + 0.5) * cellSize
            let d = simd_distance_squared(p, center)
            if let b = best[cell] {
                if d < b.dist { best[cell] = (UInt32(i), d) }
            } else {
                best[cell] = (UInt32(i), d)
            }
        }
        var remap = [UInt32](repeating: 0, count: positions.count)
        for i in positions.indices { remap[i] = best[cellOf[i]]?.index ?? UInt32(i) }

        var out: [UInt32] = []
        out.reserveCapacity(indices.count / 3)
        var seen = Set<SIMD3<UInt32>>(minimumCapacity: indices.count / 6)
        var t = 0
        while t + 2 < indices.count {
            let a = remap[Int(indices[t])], b = remap[Int(indices[t + 1])], c = remap[Int(indices[t + 2])]
            t += 3
            guard a != b, b != c, a != c else { continue }
            // Scarta i duplicati esatti generati dal collasso.
            let sorted = SIMD3<UInt32>(min(a, min(b, c)), a ^ b ^ c ^ min(a, min(b, c)) ^ max(a, max(b, c)), max(a, max(b, c)))
            if seen.insert(sorted).inserted {
                out.append(a); out.append(b); out.append(c)
            }
        }
        return out
    }

    /// Catena di LOD per una mesh: livello 0 pieno, poi decimazioni progressive.
    /// I livelli vengono generati solo se riducono davvero i triangoli.
    /// Quota di spigoli usati da un solo triangolo. Su una superficie chiusa
    /// è zero: serve a sapere se il volume, e quindi lo spessore, hanno senso.
    public static func borderEdgeRatio(positions: [SIMD3<Float>], indices: [UInt32]) -> Float {
        guard indices.count >= 3 else { return 1 }
        var counts = [UInt64: UInt32](minimumCapacity: indices.count)
        var k = 0
        while k + 2 < indices.count {
            let t = (indices[k], indices[k + 1], indices[k + 2])
            k += 3
            for (a, b) in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] where a != b {
                let key = a < b ? UInt64(a) << 32 | UInt64(b) : UInt64(b) << 32 | UInt64(a)
                counts[key, default: 0] += 1
            }
        }
        guard !counts.isEmpty else { return 1 }
        let border = counts.values.reduce(0) { $0 + ($1 == 1 ? 1 : 0) }
        return Float(border) / Float(counts.count)
    }

    /// Spessore equivalente della superficie chiusa: per una lamina è il suo
    /// spessore reale, per un corpo pieno è una misura della sua compattezza.
    /// È il valore che decide quanto può essere larga la cella di
    /// raggruppamento, perché una cella più larga fonde la faccia davanti con
    /// quella dietro.
    public static func equivalentThickness(positions: [SIMD3<Float>], indices: [UInt32]) -> Float {
        var area: Double = 0
        var volume: Double = 0
        var k = 0
        while k + 2 < indices.count {
            let a = SIMD3<Double>(positions[Int(indices[k])])
            let b = SIMD3<Double>(positions[Int(indices[k + 1])])
            let c = SIMD3<Double>(positions[Int(indices[k + 2])])
            k += 3
            let cross = simd_cross(b - a, c - a)
            area += simd_length(cross) * 0.5
            volume += simd_dot(a, simd_cross(b, c)) / 6
        }
        guard area > 0 else { return 0 }
        return Float(2 * abs(volume) / area)
    }

    public static func buildLODs(positions: [SIMD3<Float>], indices: [UInt32],
                                 diagonal: Float, minTrianglesForLOD: Int = 1200) -> [[UInt32]] {
        var levels: [[UInt32]] = [indices]
        guard indices.count / 3 >= minTrianglesForLOD, diagonal > 0 else { return levels }

        // Una cella più larga dello spessore della superficie fonde la faccia
        // davanti con quella dietro: i triangoli degenerano, vengono scartati
        // e al posto del muscolo resta un buco.
        //
        // Lo spessore non si legge dal riquadro di delimitazione — per gli
        // intercostali quel riquadro è l'intera gabbia toracica, mentre le
        // lamine sono di millimetri. Si ricava invece da volume e area: per
        // una lamina 2V/A è lo spessore vero, per un ventre muscolare è una
        // misura di quanto è compatto. Misurato sul dataset, il rapporto fra
        // cella e spessore separa nettamente i due casi: a 0,6–0,9 la
        // superficie resta intera (soleo, femore, retto del femore), a 1,8 e
        // oltre si buca (dentato anteriore 1,8, obliquo esterno 3,3,
        // intercostali 6,6, cute 22,7). Tenendo la cella entro lo spessore la
        // parete addominale smette di riempirsi di buchi, e gli intercostali
        // — che per via dello spessore non si possono raggruppare senza
        // lacerarli — restano al livello pieno.
        //
        // Area e conteggio restano come rete di sicurezza: valgono dove il
        // volume non è attendibile, cioè sulle mesh con avvolgimento misto.
        let keepArea: Float = 0.94
        let keepTriangles = 18   // percentuale minima

        // I fogli sottili — parete addominale, intercostali, cute — non si
        // lasciano ridurre per raggruppamento senza bucarsi: lo spessore varia
        // lungo la superficie, e qualunque cella abbastanza larga da
        // semplificare è anche abbastanza larga da fondere le due facce da
        // qualche parte. Provato con la cella pari allo spessore (2V/A) e a
        // 0,7 di quello: i buchi restano. Escluderli del tutto dai livelli
        // ridotti funziona, ma prende con sé anche arterie e vene, che sono
        // tubi altrettanto sottili, e toglie due terzi della riduzione. Per
        // ora quei fogli si tengono al dettaglio pieno dove si vedono, cioè
        // negli strati della pagina iniziale; `a3dtool lod-explain <FMA>`
        // mostra spessore e cella di una struttura.

        for divisor in [Float(42), Float(14)] {
            let previous = levels[levels.count - 1]
            let areaBefore = surfaceArea(positions: positions, indices: previous)
            var cell = diagonal / divisor
            var decimated = decimateIndexOnly(positions: positions, indices: previous, cellSize: cell)
            var attempts = 0
            while attempts < 7 {
                let lostArea = areaBefore > 0
                    && surfaceArea(positions: positions, indices: decimated) < areaBefore * keepArea
                let collapsed = decimated.count * 100 < previous.count * keepTriangles
                guard lostArea || collapsed else { break }
                cell *= 0.6
                decimated = decimateIndexOnly(positions: positions, indices: previous, cellSize: cell)
                attempts += 1
            }
            // Una superficie che non si lascia ridurre resta al livello
            // precedente: meglio disegnare qualche triangolo in più che un
            // muscolo bucato.
            guard decimated.count >= 3, decimated.count < previous.count * 7 / 10 else { break }
            levels.append(decimated)
        }
        return levels
    }
}
