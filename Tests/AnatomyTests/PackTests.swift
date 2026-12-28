import XCTest
import simd
@testable import AnatomyCore
@testable import AnatomyImport

final class PackTests: XCTestCase {

    /// Il formato su disco dipende dal layout di queste strutture.
    func testBinaryLayoutMatchesFormat() {
        XCTAssertEqual(MemoryLayout<PackVertex>.stride, PackFormat.vertexStride)
        XCTAssertEqual(MemoryLayout<PackStructure>.stride, PackFormat.structureStride)
    }

    private func makeCube(at offset: SIMD3<Float>, size: Float) -> (positions: [SIMD3<Float>], indices: [UInt32]) {
        let s = size / 2
        let p: [SIMD3<Float>] = [
            SIMD3(-s, -s, -s), SIMD3(s, -s, -s), SIMD3(s, s, -s), SIMD3(-s, s, -s),
            SIMD3(-s, -s, s), SIMD3(s, -s, s), SIMD3(s, s, s), SIMD3(-s, s, s),
        ].map { $0 + offset }
        // Avvolgimento antiorario visto dall'esterno: le normali calcolate
        // devono puntare fuori dal cubo.
        let i: [UInt32] = [0,2,1, 0,3,2, 4,5,6, 4,6,7, 0,5,4, 0,1,5,
                           1,6,5, 1,2,6, 2,7,6, 2,3,7, 3,4,7, 3,0,4]
        return (p, i)
    }

    func testPackRoundTrip() throws {
        let builder = MeshPackBuilder()
        let a = makeCube(at: SIMD3(-10, 0, 0), size: 4)
        let b = makeCube(at: SIMD3(10, 5, 0), size: 6)
        builder.add(.init(conceptID: "FMA1", name: "right femur", system: .skeletal, region: .lowerLimb,
                          laterality: .right, positions: a.positions,
                          normals: MeshGeometry.computeNormals(positions: a.positions, indices: a.indices),
                          lodIndices: [a.indices]))
        builder.add(.init(conceptID: "FMA2", name: "left soleus", system: .muscular, region: .lowerLimb,
                          laterality: .left, positions: b.positions,
                          normals: MeshGeometry.computeNormals(positions: b.positions, indices: b.indices),
                          lodIndices: [b.indices]))
        builder.sortForLocality()

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-\(UUID().uuidString).a3dpack")
        defer { try? FileManager.default.removeItem(at: url) }
        try builder.write(to: url, datasetName: "Test", attribution: "Attribuzione di prova")

        let pack = try MeshPack(url: url)
        XCTAssertEqual(pack.structureCount, 2)
        XCTAssertEqual(pack.vertexCount, 16)
        XCTAssertEqual(pack.datasetName, "Test")
        XCTAssertEqual(pack.attribution, "Attribuzione di prova")
        XCTAssertEqual(pack.triangleCount, 24)

        // Lo scheletro precede i muscoli dopo l'ordinamento per località.
        XCTAssertEqual(pack.conceptID(of: 0), "FMA1")
        XCTAssertEqual(pack.name(of: 1), "left soleus")
        XCTAssertEqual(pack.indexByConceptID["FMA2"], 1)

        // Ogni indice resta nel range dei vertici della propria struttura.
        for i in 0..<pack.structureCount {
            let rec = pack.structures[i]
            let start = Int(rec.lodIndexStart(0)), count = Int(rec.lodIndexCount(0))
            for k in start..<(start + count) {
                let v = Int(pack.indices[k])
                XCTAssertGreaterThanOrEqual(v, Int(rec.vertexStart))
                XCTAssertLessThan(v, Int(rec.vertexStart) + Int(rec.vertexCount))
                XCTAssertEqual(pack.vertices[v].structureIndex, UInt32(i))
            }
        }
        // Bounding box complessiva coerente con i due cubi.
        XCTAssertEqual(pack.boundsMin.x, -12, accuracy: 0.001)
        XCTAssertEqual(pack.boundsMax.x, 13, accuracy: 0.001)
    }

    func testLODReducesTrianglesAndStaysInRange() {
        // Griglia densa: la decimazione deve ridurre i triangoli.
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let n = 60
        for y in 0..<n {
            for x in 0..<n {
                positions.append(SIMD3(Float(x), Float(y), sin(Float(x) * 0.3) * 2))
            }
        }
        for y in 0..<(n - 1) {
            for x in 0..<(n - 1) {
                let i = UInt32(y * n + x)
                indices.append(contentsOf: [i, i + 1, i + UInt32(n)])
                indices.append(contentsOf: [i + 1, i + UInt32(n) + 1, i + UInt32(n)])
            }
        }
        let lods = MeshGeometry.buildLODs(positions: positions, indices: indices, diagonal: Float(n) * 1.5)
        XCTAssertGreaterThan(lods.count, 1, "deve generare almeno un livello ridotto")
        for level in 1..<lods.count {
            XCTAssertLessThan(lods[level].count, lods[level - 1].count)
            for v in lods[level] { XCTAssertLessThan(Int(v), positions.count) }
            XCTAssertEqual(lods[level].count % 3, 0)
        }
    }

    func testWeldMergesCoincidentVertices() {
        let positions: [SIMD3<Float>] = [
            SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0),
            SIMD3(0, 0, 0.0001), SIMD3(1, 0, 0), SIMD3(0, 0, 1),
        ]
        let indices: [UInt32] = [0, 1, 2, 3, 4, 5]
        let r = MeshGeometry.weld(positions: positions, indices: indices, tolerance: 0.01)
        XCTAssertEqual(r.positions.count, 4)
        XCTAssertEqual(r.indices.count, 6)
    }

    func testNormalsPointOutwardOnCube() {
        let cube = makeCube(at: .zero, size: 2)
        let normals = MeshGeometry.computeNormals(positions: cube.positions, indices: cube.indices)
        XCTAssertEqual(normals.count, cube.positions.count)
        for (p, n) in zip(cube.positions, normals) {
            XCTAssertGreaterThan(simd_dot(simd_normalize(p), n), 0.3,
                                 "la normale deve puntare verso l'esterno")
        }
    }
}
