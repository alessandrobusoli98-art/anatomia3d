import XCTest
@testable import AnatomyCore

/// Licenza dei modelli derivati da Z-Anatomy.
final class GeometryLicenseTests: XCTestCase {

    func testDerivedStructuresFollowShareAlike() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("licenza-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try AnatomyDB(url: url)
        try db.createSchema()
        func s(_ id: String, _ index: Int, dataset: String, description: String? = nil) -> AnatomyStructure {
            AnatomyStructure(conceptID: id, meshIndex: index, nameEN: id, system: .muscular, region: .upperLimb,
                             laterality: .left, descriptionText: description, datasetName: dataset)
        }
        try db.transaction {
            try db.insert(structures: [
                s("FMA1", 0, dataset: "BodyParts3D 4.0"), s("ZA000001", 1, dataset: "z-anatomy"),
                s("PO000001", 2, dataset: "porzione"), s("PO000002", 3, dataset: "porzione"),
                s("PO000003", 4, dataset: "porzione"), s("TD000001", 5, dataset: "bodyparts3d-4.0"),
                s("ZL000001", 6, dataset: "ricostruzione", description: "Fra le due impronte di Z-Anatomy."),
                s("ZL000002", 7, dataset: "ricostruzione", description: "Punti delle ossa dell'atlante."),
            ])
            try db.insert(relations: [
                AnatomyRelation(from: "PO000001", to: "ZA000001", kind: .carvedFrom, source: .dataset),
                AnatomyRelation(from: "PO000002", to: "PO000001", kind: .carvedFrom, source: .dataset),
                AnatomyRelation(from: "PO000003", to: "FMA1", kind: .carvedFrom, source: .dataset),
            ])
        }
        XCTAssertEqual(db.shareAlikeConceptIDs(), ["ZA000001", "PO000001", "PO000002", "TD000001", "ZL000001"],
                       "anche le porzioni di porzioni; BodyParts3D e le sue parti restano CC BY")
    }

    func testOldManifestIsCorrectedOnRead() throws {
        func manifest(_ attribution: String, license: String = "CC BY 4.0") -> DatasetManifest {
            DatasetManifest(id: "x", displayName: "x", version: "1", sourceURL: "", license: license,
                            attribution: attribution, importedAt: Date(timeIntervalSince1970: 0), structureCount: 0,
                            triangleCount: 0, vertexCount: 0, systemCounts: [:], missingSystems: [], notes: "")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("manifest-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try manifest("BodyParts3D · muscoli da " + GeometryLicense.formerClaim).write(to: url)
        let read = try XCTUnwrap(DatasetManifest.read(from: url))
        XCTAssertFalse(read.attribution.contains("CC BY 4.0"))
        XCTAssertTrue(read.attribution.contains("CC BY-SA 4.0"))
        XCTAssertTrue(read.attribution.contains("Okubo K., Kervyn G."))
        XCTAssertEqual(read.license, GeometryLicense.mixedLicense)
        XCTAssertEqual(read.withCurrentLicensing, read, "correggere due volte non cambia niente")
        XCTAssertEqual(manifest("BodyParts3D").withCurrentLicensing.license, "CC BY 4.0")
    }
}
