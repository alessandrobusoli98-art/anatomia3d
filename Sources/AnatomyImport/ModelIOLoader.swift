import Foundation
import ModelIO
import simd

/// Importazione via Model I/O: copre USD, USDZ, STL, PLY e ABC senza codice
/// di parsing dedicato. Il nome di ogni oggetto diventa il nome della struttura.
public enum ModelIOLoader {

    public static let supportedExtensions: Set<String> = ["usd", "usda", "usdc", "usdz", "stl", "ply", "abc"]

    public static func load(url: URL) -> [RawMesh] {
        let asset = MDLAsset(url: url)
        var out: [RawMesh] = []
        for i in 0..<asset.count {
            walk(asset.object(at: i), path: "", into: &out)
        }
        return out
    }

    private static func walk(_ object: MDLObject, path: String, into out: inout [RawMesh]) {
        let name = object.name.isEmpty ? path : object.name
        if let mesh = object as? MDLMesh {
            if let raw = convert(mesh, name: name) { out.append(raw) }
        }
        if let children = object.children.objects as [MDLObject]? {
            for c in children { walk(c, path: name, into: &out) }
        }
    }

    private static func convert(_ mesh: MDLMesh, name: String) -> RawMesh? {
        if mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal) == nil {
            mesh.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.2)
        }
        guard let posData = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition) else { return nil }
        let count = mesh.vertexCount
        var raw = RawMesh(name: name)
        raw.positions.reserveCapacity(count)
        let pStride = posData.stride
        let pBase = posData.dataStart
        for v in 0..<count {
            let p = pBase.advanced(by: v * pStride)
            raw.positions.append(SIMD3(p.loadUnaligned(as: Float.self),
                                       p.loadUnaligned(fromByteOffset: 4, as: Float.self),
                                       p.loadUnaligned(fromByteOffset: 8, as: Float.self)))
        }
        if let nData = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal) {
            raw.normals.reserveCapacity(count)
            let nStride = nData.stride
            let nBase = nData.dataStart
            for v in 0..<count {
                let p = nBase.advanced(by: v * nStride)
                raw.normals.append(SIMD3(p.loadUnaligned(as: Float.self),
                                         p.loadUnaligned(fromByteOffset: 4, as: Float.self),
                                         p.loadUnaligned(fromByteOffset: 8, as: Float.self)))
            }
        }
        for case let sub as MDLSubmesh in (mesh.submeshes ?? []) {
            guard sub.geometryType == .triangles else { continue }
            let buffer = sub.indexBuffer.map()
            let n = sub.indexCount
            switch sub.indexType {
            case .uInt16:
                for k in 0..<n { raw.indices.append(UInt32(buffer.bytes.loadUnaligned(fromByteOffset: k * 2, as: UInt16.self))) }
            case .uInt32:
                for k in 0..<n { raw.indices.append(buffer.bytes.loadUnaligned(fromByteOffset: k * 4, as: UInt32.self)) }
            case .uInt8:
                for k in 0..<n { raw.indices.append(UInt32(buffer.bytes.loadUnaligned(fromByteOffset: k, as: UInt8.self))) }
            default:
                continue
            }
        }
        return raw.isEmpty ? nil : raw
    }
}
