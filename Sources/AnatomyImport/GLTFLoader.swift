import Foundation
import simd

/// Lettore glTF 2.0 / GLB focalizzato su quello che serve a un atlante
/// anatomico: gerarchia dei nodi, nomi delle strutture, POSITION, NORMAL e
/// indici. Materiali, animazioni e skinning vengono ignorati di proposito.
public enum GLTFLoader {

    public enum Failure: Error, LocalizedError {
        case unreadable(String)
        case badGLB(String)
        case badJSON(String)
        case unsupported(String)

        public var errorDescription: String? {
            switch self {
            case .unreadable(let p): return "File glTF non leggibile: \(p)"
            case .badGLB(let m):     return "Contenitore GLB non valido: \(m)"
            case .badJSON(let m):    return "JSON glTF non valido: \(m)"
            case .unsupported(let m): return "Caratteristica glTF non supportata: \(m)"
            }
        }
    }

    public static func load(url: URL) throws -> [RawMesh] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            throw Failure.unreadable(url.path)
        }
        let json: [String: Any]
        var binChunk: Data?

        if data.count >= 12, data[0] == 0x67, data[1] == 0x6C, data[2] == 0x54, data[3] == 0x46 {   // "glTF"
            var offset = 12
            var jsonData: Data?
            while offset + 8 <= data.count {
                let len = Int(data.loadLE32(at: offset))
                let type = data.loadLE32(at: offset + 4)
                let start = offset + 8
                guard start + len <= data.count else { throw Failure.badGLB("chunk fuori dai limiti") }
                let chunk = data.subdata(in: start..<(start + len))
                if type == 0x4E4F534A { jsonData = chunk }            // JSON
                else if type == 0x004E4942 { binChunk = chunk }        // BIN
                offset = start + len + ((4 - len % 4) % 4)
            }
            guard let jd = jsonData,
                  let obj = try? JSONSerialization.jsonObject(with: jd) as? [String: Any] else {
                throw Failure.badGLB("chunk JSON assente")
            }
            json = obj
        } else {
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw Failure.badJSON("radice non valida")
            }
            json = obj
        }

        let baseDir = url.deletingLastPathComponent()
        let buffersJSON = json["buffers"] as? [[String: Any]] ?? []
        var buffers: [Data] = []
        for (i, b) in buffersJSON.enumerated() {
            if let uri = b["uri"] as? String {
                if uri.hasPrefix("data:") {
                    guard let comma = uri.firstIndex(of: ","),
                          let d = Data(base64Encoded: String(uri[uri.index(after: comma)...])) else {
                        throw Failure.badJSON("data URI non decodificabile")
                    }
                    buffers.append(d)
                } else {
                    let decoded = uri.removingPercentEncoding ?? uri
                    let fileURL = baseDir.appendingPathComponent(decoded)
                    guard let d = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else {
                        throw Failure.unreadable(fileURL.path)
                    }
                    buffers.append(d)
                }
            } else if i == 0, let bin = binChunk {
                buffers.append(bin)
            } else {
                throw Failure.badJSON("buffer \(i) senza uri e senza chunk BIN")
            }
        }

        let bufferViews = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let meshes = json["meshes"] as? [[String: Any]] ?? []
        let nodes = json["nodes"] as? [[String: Any]] ?? []

        func accessorFloats(_ index: Int, components: Int) -> [Float] {
            guard index < accessors.count else { return [] }
            let a = accessors[index]
            guard let count = a["count"] as? Int, let bvIndex = a["bufferView"] as? Int,
                  bvIndex < bufferViews.count else { return [] }
            let componentType = a["componentType"] as? Int ?? 5126
            guard componentType == 5126 else { return [] }       // solo FLOAT per POSITION/NORMAL
            let bv = bufferViews[bvIndex]
            guard let bufIdx = bv["buffer"] as? Int, bufIdx < buffers.count else { return [] }
            let bvOffset = bv["byteOffset"] as? Int ?? 0
            let accOffset = a["byteOffset"] as? Int ?? 0
            let stride = bv["byteStride"] as? Int ?? (components * 4)
            let buf = buffers[bufIdx]
            var out = [Float](repeating: 0, count: count * components)
            buf.withUnsafeBytes { raw in
                let base = raw.baseAddress!.advanced(by: bvOffset + accOffset)
                for e in 0..<count {
                    for c in 0..<components {
                        out[e * components + c] = base.loadUnaligned(fromByteOffset: e * stride + c * 4, as: Float.self)
                    }
                }
            }
            return out
        }

        func accessorIndices(_ index: Int) -> [UInt32] {
            guard index < accessors.count else { return [] }
            let a = accessors[index]
            guard let count = a["count"] as? Int, let bvIndex = a["bufferView"] as? Int,
                  bvIndex < bufferViews.count else { return [] }
            let componentType = a["componentType"] as? Int ?? 5125
            let bv = bufferViews[bvIndex]
            guard let bufIdx = bv["buffer"] as? Int, bufIdx < buffers.count else { return [] }
            let bvOffset = bv["byteOffset"] as? Int ?? 0
            let accOffset = a["byteOffset"] as? Int ?? 0
            let size = componentType == 5121 ? 1 : (componentType == 5123 ? 2 : 4)
            let stride = bv["byteStride"] as? Int ?? size
            let buf = buffers[bufIdx]
            var out = [UInt32](repeating: 0, count: count)
            buf.withUnsafeBytes { raw in
                let base = raw.baseAddress!.advanced(by: bvOffset + accOffset)
                for e in 0..<count {
                    switch size {
                    case 1: out[e] = UInt32(base.loadUnaligned(fromByteOffset: e * stride, as: UInt8.self))
                    case 2: out[e] = UInt32(base.loadUnaligned(fromByteOffset: e * stride, as: UInt16.self))
                    default: out[e] = base.loadUnaligned(fromByteOffset: e * stride, as: UInt32.self)
                    }
                }
            }
            return out
        }

        func localMatrix(_ node: [String: Any]) -> simd_float4x4 {
            if let m = node["matrix"] as? [Double], m.count == 16 {
                let f = m.map { Float($0) }
                return simd_float4x4(columns: (SIMD4(f[0], f[1], f[2], f[3]),
                                               SIMD4(f[4], f[5], f[6], f[7]),
                                               SIMD4(f[8], f[9], f[10], f[11]),
                                               SIMD4(f[12], f[13], f[14], f[15])))
            }
            var m = matrix_identity_float4x4
            if let r = node["rotation"] as? [Double], r.count == 4 {
                let q = simd_quatf(ix: Float(r[0]), iy: Float(r[1]), iz: Float(r[2]), r: Float(r[3]))
                m = simd_float4x4(q)
            }
            if let s = node["scale"] as? [Double], s.count == 3 {
                let sm = simd_float4x4(diagonal: SIMD4(Float(s[0]), Float(s[1]), Float(s[2]), 1))
                m = simd_mul(m, sm)
            }
            if let t = node["translation"] as? [Double], t.count == 3 {
                m.columns.3 = SIMD4(Float(t[0]), Float(t[1]), Float(t[2]), 1)
            }
            return m
        }

        var result: [RawMesh] = []

        func emit(meshIndex: Int, name: String, transform: simd_float4x4) {
            guard meshIndex < meshes.count else { return }
            let mesh = meshes[meshIndex]
            let primitives = mesh["primitives"] as? [[String: Any]] ?? []
            let meshName = (mesh["name"] as? String) ?? ""
            var combined = RawMesh(name: name.isEmpty ? meshName : name)
            let normalMatrix = simd_float3x3(SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
                                             SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
                                             SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z))
            for prim in primitives {
                let mode = prim["mode"] as? Int ?? 4
                guard mode == 4 else { continue }                     // solo TRIANGLES
                guard let attrs = prim["attributes"] as? [String: Any],
                      let posAcc = attrs["POSITION"] as? Int else { continue }
                let pos = accessorFloats(posAcc, components: 3)
                guard !pos.isEmpty else { continue }
                var nor: [Float] = []
                if let nAcc = attrs["NORMAL"] as? Int { nor = accessorFloats(nAcc, components: 3) }
                let vertexCount = pos.count / 3
                var piece = RawMesh(name: combined.name)
                piece.positions.reserveCapacity(vertexCount)
                for v in 0..<vertexCount {
                    let p = SIMD4<Float>(pos[v * 3], pos[v * 3 + 1], pos[v * 3 + 2], 1)
                    let w = simd_mul(transform, p)
                    piece.positions.append(SIMD3(w.x, w.y, w.z))
                }
                if nor.count == pos.count {
                    piece.normals.reserveCapacity(vertexCount)
                    for v in 0..<vertexCount {
                        let nv = SIMD3<Float>(nor[v * 3], nor[v * 3 + 1], nor[v * 3 + 2])
                        let t = simd_mul(normalMatrix, nv)
                        let len = simd_length(t)
                        piece.normals.append(len > 1e-9 ? t / len : SIMD3(0, 1, 0))
                    }
                }
                if let iAcc = prim["indices"] as? Int {
                    piece.indices = accessorIndices(iAcc)
                } else {
                    piece.indices = (0..<UInt32(vertexCount)).map { $0 }
                }
                combined.append(piece)
            }
            if !combined.isEmpty { result.append(combined) }
        }

        func walk(_ nodeIndex: Int, parent: simd_float4x4, path: String) {
            guard nodeIndex < nodes.count else { return }
            let node = nodes[nodeIndex]
            let world = simd_mul(parent, localMatrix(node))
            let name = (node["name"] as? String) ?? ""
            if let m = node["mesh"] as? Int {
                emit(meshIndex: m, name: name.isEmpty ? path : name, transform: world)
            }
            for child in node["children"] as? [Int] ?? [] {
                walk(child, parent: world, path: name.isEmpty ? path : name)
            }
        }

        let scenes = json["scenes"] as? [[String: Any]] ?? []
        let sceneIndex = json["scene"] as? Int ?? 0
        if sceneIndex < scenes.count, let roots = scenes[sceneIndex]["nodes"] as? [Int] {
            for r in roots { walk(r, parent: matrix_identity_float4x4, path: "") }
        } else if !nodes.isEmpty {
            for r in 0..<nodes.count { walk(r, parent: matrix_identity_float4x4, path: "") }
        } else {
            for m in 0..<meshes.count { emit(meshIndex: m, name: "", transform: matrix_identity_float4x4) }
        }
        return result
    }
}

private extension Data {
    func loadLE32(at offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }
}
