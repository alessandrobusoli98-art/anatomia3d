import Foundation
import simd

// MARK: - Formato binario .a3dpack
//
// Un unico file mappato in memoria contenente tutta la geometria del dataset,
// in un layout direttamente consumabile dalla GPU (nessuna conversione a runtime).
//
//   [ header 256 B ]
//   [ tabella strutture : structureCount * 104 B ]   allineata a 16384
//   [ vertici           : vertexCount * 32 B     ]   allineata a 16384
//   [ indici            : indexCount * 4 B       ]   allineata a 16384
//   [ stringhe UTF-8 NUL-terminated              ]   allineata a 16384
//
// Le sezioni sono allineate alla pagina (16 KB su Apple Silicon) così che
// MTLDevice.makeBuffer(bytesNoCopy:) possa usare la mappatura senza copiare.

public enum PackFormat {
    public static let magic: [UInt8] = Array("A3DPACK\0".utf8)
    public static let version: UInt32 = 1
    public static let headerSize = 256
    public static let sectionAlignment = 16384
    public static let maxLODs = 4
    public static let vertexStride = 32
    public static let structureStride = 104
}

/// Vertice così come lo legge il vertex shader.
public struct PackVertex {
    public var px: Float, py: Float, pz: Float
    public var nx: Float, ny: Float, nz: Float
    public var structureIndex: UInt32
    public var flags: UInt32

    public init(position: SIMD3<Float>, normal: SIMD3<Float>, structureIndex: UInt32, flags: UInt32 = 0) {
        px = position.x; py = position.y; pz = position.z
        nx = normal.x; ny = normal.y; nz = normal.z
        self.structureIndex = structureIndex
        self.flags = flags
    }
    public var position: SIMD3<Float> { SIMD3(px, py, pz) }
    public var normal: SIMD3<Float> { SIMD3(nx, ny, nz) }
}

/// Record di una struttura nel pack. Solo campi a 4 byte: layout prevedibile.
public struct PackStructure {
    public var nameOffset: UInt32 = 0
    public var conceptOffset: UInt32 = 0
    public var system: UInt32 = 0
    public var region: UInt32 = 0
    public var laterality: UInt32 = 0
    public var flags: UInt32 = 0
    public var cx: Float = 0, cy: Float = 0, cz: Float = 0
    public var radius: Float = 0
    public var minX: Float = 0, minY: Float = 0, minZ: Float = 0
    public var maxX: Float = 0, maxY: Float = 0, maxZ: Float = 0
    public var vertexStart: UInt32 = 0
    public var vertexCount: UInt32 = 0
    public var lod0Start: UInt32 = 0, lod1Start: UInt32 = 0, lod2Start: UInt32 = 0, lod3Start: UInt32 = 0
    public var lod0Count: UInt32 = 0, lod1Count: UInt32 = 0, lod2Count: UInt32 = 0, lod3Count: UInt32 = 0

    public init() {}

    public var center: SIMD3<Float> { SIMD3(cx, cy, cz) }
    public var boundsMin: SIMD3<Float> { SIMD3(minX, minY, minZ) }
    public var boundsMax: SIMD3<Float> { SIMD3(maxX, maxY, maxZ) }

    public func lodIndexStart(_ level: Int) -> UInt32 {
        switch level { case 0: return lod0Start; case 1: return lod1Start; case 2: return lod2Start; default: return lod3Start }
    }
    public func lodIndexCount(_ level: Int) -> UInt32 {
        switch level { case 0: return lod0Count; case 1: return lod1Count; case 2: return lod2Count; default: return lod3Count }
    }
    /// Livello di dettaglio effettivamente presente più vicino a quello richiesto.
    public func resolvedLOD(_ requested: Int) -> Int {
        var l = min(requested, PackFormat.maxLODs - 1)
        while l > 0 && lodIndexCount(l) == 0 { l -= 1 }
        return l
    }
}

public enum MeshPackError: Error, LocalizedError {
    case cannotOpen(String)
    case badMagic
    case badVersion(UInt32)
    case truncated

    public var errorDescription: String? {
        switch self {
        case .cannotOpen(let p): return "Impossibile aprire il pack geometrico: \(p)"
        case .badMagic:          return "Il file non è un pack .a3dpack valido."
        case .badVersion(let v): return "Versione del pack non supportata: \(v)"
        case .truncated:         return "Il pack geometrico è troncato o corrotto."
        }
    }
}

/// Lettore del pack: mappa il file in memoria e offre viste tipizzate.
public final class MeshPack {
    public let url: URL
    private let fd: Int32
    private let base: UnsafeMutableRawPointer
    public let byteCount: Int

    public let structureCount: Int
    public let vertexCount: Int
    public let indexCount: Int
    public let lodCount: Int
    public let boundsMin: SIMD3<Float>
    public let boundsMax: SIMD3<Float>
    public let datasetName: String
    public let attribution: String

    private let structuresOffset: Int
    private let verticesOffset: Int
    /// Posizione dei vertici nel file: serve a riscrivere le sole normali.
    public var verticesByteOffset: Int { verticesOffset }
    private let indicesOffset: Int
    private let stringsOffset: Int
    private let stringsLength: Int

    public init(url: URL) throws {
        self.url = url
        fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw MeshPackError.cannotOpen(url.path) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_size > PackFormat.headerSize else {
            close(fd); throw MeshPackError.truncated
        }
        byteCount = Int(st.st_size)
        guard let p = mmap(nil, byteCount, PROT_READ, MAP_FILE | MAP_PRIVATE, fd, 0),
              p != UnsafeMutableRawPointer(bitPattern: -1) else {
            close(fd); throw MeshPackError.cannotOpen(url.path)
        }
        base = p

        // Tutto il parsing dell'header avviene su variabili locali: le proprietà
        // vengono assegnate in blocco alla fine dell'inizializzazione.
        let b = p
        func u32(_ off: Int) -> UInt32 { b.load(fromByteOffset: off, as: UInt32.self) }
        func u64(_ off: Int) -> UInt64 { b.load(fromByteOffset: off, as: UInt64.self) }
        func f32(_ off: Int) -> Float { b.load(fromByteOffset: off, as: Float.self) }

        for (i, byte) in PackFormat.magic.enumerated() {
            if b.load(fromByteOffset: i, as: UInt8.self) != byte {
                munmap(b, byteCount); close(fd); throw MeshPackError.badMagic
            }
        }
        let version = u32(8)
        guard version == PackFormat.version else {
            munmap(b, byteCount); close(fd); throw MeshPackError.badVersion(version)
        }
        let nStructures = Int(u32(12))
        let nLODs = Int(u32(16))
        let nVertices = Int(u32(20))
        let nIndices = Int(u32(24))
        let nStrings = Int(u32(28))
        let offStructures = Int(u64(56))
        let offVertices = Int(u64(64))
        let offIndices = Int(u64(72))
        let offStrings = Int(u64(80))
        let datasetOff = Int(u32(88))
        let attributionOff = Int(u32(92))

        guard offIndices + nIndices * 4 <= byteCount,
              offVertices + nVertices * PackFormat.vertexStride <= byteCount,
              offStructures + nStructures * PackFormat.structureStride <= byteCount,
              offStrings + nStrings <= byteCount else {
            munmap(b, byteCount); close(fd); throw MeshPackError.truncated
        }

        func localString(_ off: Int) -> String {
            guard off >= 0, off < nStrings else { return "" }
            return String(cString: b.advanced(by: offStrings + off).assumingMemoryBound(to: CChar.self))
        }

        structureCount = nStructures
        lodCount = nLODs
        vertexCount = nVertices
        indexCount = nIndices
        stringsLength = nStrings
        boundsMin = SIMD3(f32(32), f32(36), f32(40))
        boundsMax = SIMD3(f32(44), f32(48), f32(52))
        structuresOffset = offStructures
        verticesOffset = offVertices
        indicesOffset = offIndices
        stringsOffset = offStrings
        datasetName = localString(datasetOff)
        attribution = localString(attributionOff)
    }

    deinit {
        munmap(base, byteCount)
        close(fd)
    }

    // MARK: Viste sui dati

    public var structures: UnsafeBufferPointer<PackStructure> {
        UnsafeBufferPointer(start: base.advanced(by: structuresOffset).assumingMemoryBound(to: PackStructure.self),
                            count: structureCount)
    }
    public var vertices: UnsafeBufferPointer<PackVertex> {
        UnsafeBufferPointer(start: base.advanced(by: verticesOffset).assumingMemoryBound(to: PackVertex.self),
                            count: vertexCount)
    }
    public var indices: UnsafeBufferPointer<UInt32> {
        UnsafeBufferPointer(start: base.advanced(by: indicesOffset).assumingMemoryBound(to: UInt32.self),
                            count: indexCount)
    }
    /// Puntatore grezzo alla sezione vertici (allineata alla pagina): per makeBuffer(bytesNoCopy:).
    public var verticesPointer: UnsafeMutableRawPointer { base.advanced(by: verticesOffset) }
    public var verticesByteCount: Int { vertexCount * PackFormat.vertexStride }
    public var indicesPointer: UnsafeMutableRawPointer { base.advanced(by: indicesOffset) }
    public var indicesByteCount: Int { indexCount * 4 }

    public func string(at offset: UInt32) -> String {
        let off = Int(offset)
        guard off < stringsLength else { return "" }
        return String(cString: base.advanced(by: stringsOffset + off).assumingMemoryBound(to: CChar.self))
    }

    public func name(of index: Int) -> String {
        guard index >= 0 && index < structureCount else { return "" }
        return string(at: structures[index].nameOffset)
    }
    public func conceptID(of index: Int) -> String {
        guard index >= 0 && index < structureCount else { return "" }
        return string(at: structures[index].conceptOffset)
    }

    public lazy var indexByConceptID: [String: Int] = {
        var m = [String: Int](minimumCapacity: structureCount)
        for i in 0..<structureCount { m[conceptID(of: i)] = i }
        return m
    }()

    public var triangleCount: Int { indexCountForLOD(0) / 3 }

    public func indexCountForLOD(_ level: Int) -> Int {
        var n = 0
        let s = structures
        for i in 0..<structureCount { n += Int(s[i].lodIndexCount(level)) }
        return n
    }

    public var center: SIMD3<Float> { (boundsMin + boundsMax) * 0.5 }
    public var radius: Float { simd_length(boundsMax - boundsMin) * 0.5 }
}

// MARK: - Scrittura

/// Costruisce un pack geometrico. Usato dagli importatori.
///
/// Le mesh vengono accumulate e la disposizione finale su disco è calcolata in
/// `write`: i vertici seguono l'ordine delle strutture e gli indici sono
/// raggruppati per livello di dettaglio. Strutture adiacenti con lo stesso LOD
/// hanno quindi intervalli di indici contigui, e il renderer può disegnarle con
/// un solo draw call.
public final class MeshPackBuilder {
    public struct Mesh {
        public var conceptID: String
        public var name: String
        public var system: AnatomySystem
        public var region: BodyRegion
        public var laterality: Laterality
        public var positions: [SIMD3<Float>]
        public var normals: [SIMD3<Float>]
        /// Indici per livello di dettaglio (0 = pieno). Almeno il livello 0.
        public var lodIndices: [[UInt32]]

        public init(conceptID: String, name: String, system: AnatomySystem, region: BodyRegion,
                    laterality: Laterality, positions: [SIMD3<Float>], normals: [SIMD3<Float>],
                    lodIndices: [[UInt32]]) {
            self.conceptID = conceptID; self.name = name; self.system = system
            self.region = region; self.laterality = laterality
            self.positions = positions; self.normals = normals; self.lodIndices = lodIndices
        }
    }

    private var staged: [Mesh] = []
    private var strings: [UInt8] = [0]              // offset 0 = stringa vuota
    private var stringOffsets: [String: UInt32] = ["": 0]

    public init() {}

    public var structureCount: Int { staged.count }
    public var totalVertices: Int { staged.reduce(0) { $0 + $1.positions.count } }
    public var totalIndices: Int { staged.reduce(0) { $0 + $1.lodIndices.reduce(0) { $0 + $1.count } } }

    private func intern(_ s: String) -> UInt32 {
        if let o = stringOffsets[s] { return o }
        let off = UInt32(strings.count)
        strings.append(contentsOf: Array(s.utf8))
        strings.append(0)
        stringOffsets[s] = off
        return off
    }

    public func add(_ mesh: Mesh) {
        guard !mesh.positions.isEmpty, let lod0 = mesh.lodIndices.first, !lod0.isEmpty else { return }
        staged.append(mesh)
    }

    /// Ordina le strutture per sistema e regione: le run di visibilità
    /// risultano contigue e il renderer le accorpa in pochi draw call.
    public func sortForLocality() {
        staged.sort { a, b in
            if a.system != b.system { return a.system.rawValue < b.system.rawValue }
            if a.region != b.region { return a.region.rawValue < b.region.rawValue }
            return a.name < b.name
        }
    }

    public func write(to url: URL, datasetName: String, attribution: String) throws {
        // Il formato su disco dipende dal layout di queste due strutture.
        precondition(MemoryLayout<PackStructure>.stride == PackFormat.structureStride,
                     "PackStructure deve occupare \(PackFormat.structureStride) byte")
        precondition(MemoryLayout<PackVertex>.stride == PackFormat.vertexStride,
                     "PackVertex deve occupare \(PackFormat.vertexStride) byte")

        var vertices: [PackVertex] = []
        vertices.reserveCapacity(totalVertices)
        var levelIndices: [[UInt32]] = Array(repeating: [], count: PackFormat.maxLODs)
        var structs: [PackStructure] = []
        structs.reserveCapacity(staged.count)
        var bmin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var bmax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var maxLODUsed = 1

        // Passo 1: vertici in ordine di struttura, indici raccolti per livello.
        for (sIdx, mesh) in staged.enumerated() {
            var rec = PackStructure()
            rec.nameOffset = intern(mesh.name)
            rec.conceptOffset = intern(mesh.conceptID)
            rec.system = mesh.system.rawValue
            rec.region = mesh.region.rawValue
            rec.laterality = mesh.laterality.rawValue
            rec.vertexStart = UInt32(vertices.count)
            rec.vertexCount = UInt32(mesh.positions.count)

            var lmin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var lmax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            for i in 0..<mesh.positions.count {
                let p = mesh.positions[i]
                let n = i < mesh.normals.count ? mesh.normals[i] : SIMD3<Float>(0, 1, 0)
                vertices.append(PackVertex(position: p, normal: n, structureIndex: UInt32(sIdx)))
                lmin = simd_min(lmin, p); lmax = simd_max(lmax, p)
            }
            rec.minX = lmin.x; rec.minY = lmin.y; rec.minZ = lmin.z
            rec.maxX = lmax.x; rec.maxY = lmax.y; rec.maxZ = lmax.z
            let c = (lmin + lmax) * 0.5
            rec.cx = c.x; rec.cy = c.y; rec.cz = c.z
            rec.radius = simd_length(lmax - lmin) * 0.5
            bmin = simd_min(bmin, lmin); bmax = simd_max(bmax, lmax)

            for (level, lod) in mesh.lodIndices.prefix(PackFormat.maxLODs).enumerated() {
                guard !lod.isEmpty else { continue }
                let localStart = UInt32(levelIndices[level].count)
                levelIndices[level].reserveCapacity(levelIndices[level].count + lod.count)
                for v in lod { levelIndices[level].append(v + rec.vertexStart) }
                switch level {
                case 0: rec.lod0Start = localStart; rec.lod0Count = UInt32(lod.count)
                case 1: rec.lod1Start = localStart; rec.lod1Count = UInt32(lod.count)
                case 2: rec.lod2Start = localStart; rec.lod2Count = UInt32(lod.count)
                default: rec.lod3Start = localStart; rec.lod3Count = UInt32(lod.count)
                }
                maxLODUsed = max(maxLODUsed, level + 1)
            }
            structs.append(rec)
        }

        // Passo 2: concatena i livelli e sposta gli start sugli offset globali.
        var levelBase = [UInt32](repeating: 0, count: PackFormat.maxLODs)
        var running: UInt32 = 0
        for level in 0..<PackFormat.maxLODs {
            levelBase[level] = running
            running += UInt32(levelIndices[level].count)
        }
        var indices: [UInt32] = []
        indices.reserveCapacity(Int(running))
        for level in 0..<PackFormat.maxLODs { indices.append(contentsOf: levelIndices[level]) }
        for i in structs.indices {
            structs[i].lod0Start += levelBase[0]
            structs[i].lod1Start += levelBase[1]
            structs[i].lod2Start += levelBase[2]
            structs[i].lod3Start += levelBase[3]
        }

        let dsOff = intern(datasetName)
        let attOff = intern(attribution)

        func align(_ v: Int) -> Int {
            let a = PackFormat.sectionAlignment
            return (v + a - 1) / a * a
        }
        let structuresOffset = align(PackFormat.headerSize)
        let verticesOffset = align(structuresOffset + structs.count * PackFormat.structureStride)
        let indicesOffset = align(verticesOffset + vertices.count * PackFormat.vertexStride)
        let stringsOffset = align(indicesOffset + indices.count * 4)
        let total = align(stringsOffset + strings.count)

        var data = Data(count: total)
        data.withUnsafeMutableBytes { raw in
            let base = raw.baseAddress!
            func put32(_ off: Int, _ v: UInt32) { base.storeBytes(of: v, toByteOffset: off, as: UInt32.self) }
            func put64(_ off: Int, _ v: UInt64) { base.storeBytes(of: v, toByteOffset: off, as: UInt64.self) }
            func putF(_ off: Int, _ v: Float) { base.storeBytes(of: v, toByteOffset: off, as: Float.self) }

            for (i, b) in PackFormat.magic.enumerated() { base.storeBytes(of: b, toByteOffset: i, as: UInt8.self) }
            put32(8, PackFormat.version)
            put32(12, UInt32(structs.count))
            put32(16, UInt32(maxLODUsed))
            put32(20, UInt32(vertices.count))
            put32(24, UInt32(indices.count))
            put32(28, UInt32(strings.count))
            let lo = structs.isEmpty ? SIMD3<Float>(repeating: 0) : bmin
            let hi = structs.isEmpty ? SIMD3<Float>(repeating: 0) : bmax
            putF(32, lo.x); putF(36, lo.y); putF(40, lo.z)
            putF(44, hi.x); putF(48, hi.y); putF(52, hi.z)
            put64(56, UInt64(structuresOffset))
            put64(64, UInt64(verticesOffset))
            put64(72, UInt64(indicesOffset))
            put64(80, UInt64(stringsOffset))
            put32(88, dsOff)
            put32(92, attOff)

            structs.withUnsafeBytes { src in
                base.advanced(by: structuresOffset).copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
            vertices.withUnsafeBytes { src in
                base.advanced(by: verticesOffset).copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
            indices.withUnsafeBytes { src in
                base.advanced(by: indicesOffset).copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
            strings.withUnsafeBytes { src in
                base.advanced(by: stringsOffset).copyMemory(from: src.baseAddress!, byteCount: src.count)
            }
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}


public extension MeshPack {
    /// Componente principale dei vertici di una struttura, con iterazione di
    /// potenza sulla covarianza di 300 punti campionati: è l'asse lungo, che
    /// la resa usa come direzione delle fibre di muscoli e tendini.
    func principalAxis(ofStructure i: Int) -> SIMD3<Float>? {
        guard i >= 0, i < structureCount else { return nil }
        let rec = structures[i]
        let start = Int(rec.vertexStart), count = Int(rec.vertexCount)
        guard count >= 12 else { return nil }
        let verts = vertices
        let step = max(1, count / 300)
        var mean = SIMD3<Float>.zero
        var n: Float = 0
        for v in stride(from: start, to: start + count, by: step) { mean += verts[v].position; n += 1 }
        mean /= max(n, 1)
        var xx: Float = 0, xy: Float = 0, xz: Float = 0, yy: Float = 0, yz: Float = 0, zz: Float = 0
        for v in stride(from: start, to: start + count, by: step) {
            let d = verts[v].position - mean
            xx += d.x * d.x; xy += d.x * d.y; xz += d.x * d.z
            yy += d.y * d.y; yz += d.y * d.z; zz += d.z * d.z
        }
        let m = simd_float3x3(rows: [SIMD3(xx, xy, xz), SIMD3(xy, yy, yz), SIMD3(xz, yz, zz)])
        var axis = SIMD3<Float>(0.3, 1, 0.2)
        for _ in 0..<24 {
            let next = m * axis
            let l = simd_length(next)
            guard l > 1e-9 else { return nil }
            axis = next / l
        }
        return axis
    }
}
