import XCTest
import simd
@testable import AnatomyCore
@testable import AnatomyImport
@testable import AnatomyRender

final class AnatomyDataTests: XCTestCase {

    func testClassifierAssignsSystems() {
        XCTAssertEqual(AnatomyClassifier.system(name: "right femur"), .skeletal)
        XCTAssertEqual(AnatomyClassifier.system(name: "left soleus"), .muscular)
        XCTAssertEqual(AnatomyClassifier.system(name: "medial head of gastrocnemius"), .muscular)
        XCTAssertEqual(AnatomyClassifier.system(name: "radial artery"), .arterial)
        XCTAssertEqual(AnatomyClassifier.system(name: "superior vena cava"), .venous)
        XCTAssertEqual(AnatomyClassifier.system(name: "optic nerve"), .nervous)
        XCTAssertEqual(AnatomyClassifier.system(name: "long plantar ligament"), .ligament)
        XCTAssertEqual(AnatomyClassifier.system(name: "right kidney"), .urogenital)
        XCTAssertEqual(AnatomyClassifier.system(name: "upper lobe of right lung"), .respiratory)
        XCTAssertEqual(AnatomyClassifier.system(name: "quux gadget"), .unclassified)
    }

    func testClassifierRegionAndLaterality() {
        XCTAssertEqual(AnatomyClassifier.region(name: "right femur"), .lowerLimb)
        XCTAssertEqual(AnatomyClassifier.region(name: "left scapula"), .upperLimb)
        XCTAssertEqual(AnatomyClassifier.region(name: "mandible"), .head)
        XCTAssertEqual(AnatomyClassifier.laterality(name: "right femur"), .right)
        XCTAssertEqual(AnatomyClassifier.laterality(name: "left soleus"), .left)
        XCTAssertEqual(AnatomyClassifier.laterality(name: "sternum"), .unpaired)
        // "rightmost" non deve essere letto come lato destro.
        XCTAssertEqual(AnatomyClassifier.laterality(name: "rightmost structure"), .unpaired)
    }

    func testCuratedContentMatchesByNameIgnoringSide() throws {
        let table = CuratedContent.load(url: nil)
        XCTAssertGreaterThan(table.count, 100, "il file redazionale deve essere incluso nel bundle")

        var right = AnatomyStructure(conceptID: "FMA22558", nameEN: "right soleus",
                                     system: .muscular, laterality: .right)
        let entry = try XCTUnwrap(table.entry(conceptID: right.conceptID, nameEN: right.nameEN))
        entry.apply(to: &right)
        XCTAssertEqual(right.nameIT, "muscolo soleo destro")
        XCTAssertEqual(right.nameLA, "musculus soleus")
        XCTAssertEqual(right.contentSource, .curated)
        XCTAssertNotNil(right.innervation)

        // Concordanza di genere per i nomi femminili.
        var artery = AnatomyStructure(conceptID: "X", nameEN: "left radial artery",
                                      system: .arterial, laterality: .left)
        table.entry(conceptID: "X", nameEN: artery.nameEN)?.apply(to: &artery)
        XCTAssertEqual(artery.nameIT, "arteria radiale sinistra")
    }

    func testDatabaseSearchAndRelations() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try AnatomyDB(url: url)
        try db.createSchema()

        let femur = AnatomyStructure(conceptID: "FMA24474", meshIndex: 0, nameEN: "right femur",
                                     nameLA: "os femoris", nameIT: "femore destro",
                                     system: .skeletal, region: .lowerLimb, laterality: .right,
                                     function: "Trasmette il carico dall'anca al ginocchio.",
                                     contentSource: .curated, datasetName: "Test")
        let soleus = AnatomyStructure(conceptID: "FMA22558", meshIndex: 1, nameEN: "right soleus",
                                      nameIT: "muscolo soleo destro", system: .muscular,
                                      region: .lowerLimb, laterality: .right, datasetName: "Test")
        try db.transaction {
            try db.insert(structures: [femur, soleus])
            try db.insert(concepts: [
                TaxonomyNode(id: "FMA7482", name: "lower limb", nameIT: "arto inferiore",
                             hasMesh: false, meshDescendants: 2, system: .skeletal),
                TaxonomyNode(id: "FMA24474", name: "right femur", nameIT: "femore destro",
                             hasMesh: true, meshDescendants: 1, system: .skeletal),
            ])
            try db.insertTaxonomy([("FMA7482", "FMA24474", "partOf")])
            try db.insertConceptMeshes([("FMA7482", 0), ("FMA7482", 1), ("FMA24474", 0)])
            try db.insert(relations: [AnatomyRelation(from: "FMA24474", to: "FMA7482",
                                                      kind: .partOf, source: .dataset)])
        }

        XCTAssertEqual(db.structure(conceptID: "FMA24474")?.nameIT, "femore destro")
        // Ricerca per nome italiano, inglese, latino e per ID.
        XCTAssertFalse(db.search("femore").isEmpty)
        XCTAssertFalse(db.search("femur").isEmpty)
        XCTAssertFalse(db.search("soleo").isEmpty)
        XCTAssertFalse(db.search("FMA24474").isEmpty)
        // Un concetto senza geometria propria raggruppa comunque le strutture.
        XCTAssertEqual(Set(db.meshIndices(ofConcept: "FMA7482")), [0, 1])
        XCTAssertEqual(db.children(of: "FMA7482", kind: "partOf").count, 1)
        XCTAssertEqual(db.ancestry(of: "FMA24474", kind: "partOf").first?.id, "FMA7482")
        XCTAssertEqual(db.counts()[.skeletal], 1)

        db.setNote("Da ripassare", for: "FMA24474")
        XCTAssertEqual(db.note(for: "FMA24474"), "Da ripassare")
        XCTAssertTrue(db.toggleBookmark("FMA24474"))
        XCTAssertEqual(db.bookmarks(), ["FMA24474"])
    }

    func testOBJParsing() throws {
        let text = """
        # commento
        v 0 0 0
        v 1 0 0
        v 0 1 0
        v -1.5e1 2.25 -3
        vn 0 0 1
        vn 0 0 1
        vn 0 0 1
        vn 0 0 1
        g gruppo1
        f 1//1 2//2 3//3
        f 1 2 3 4
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("t-\(UUID().uuidString).obj")
        defer { try? FileManager.default.removeItem(at: url) }
        try text.write(to: url, atomically: true, encoding: .utf8)

        let r = try OBJLoader.load(url: url)
        XCTAssertEqual(r.positions.count, 4)
        XCTAssertEqual(r.positions[3].x, -15, accuracy: 0.0001)
        XCTAssertEqual(r.positions[3].y, 2.25, accuracy: 0.0001)
        // Triangolo + quadrilatero triangolato a ventaglio = 3 triangoli.
        XCTAssertEqual(r.allIndices.count, 9)
        XCTAssertEqual(r.groups.first?.name, "gruppo1")
        XCTAssertEqual(r.normals.count, 4, "normali 1:1 con i vertici vengono riusate")
    }

    func testCameraProjectionAndPresets() {
        var camera = OrbitCamera()
        camera.sceneRadius = 1000
        camera.distance = 2000
        camera.target = .zero

        // Vista anteriore: telecamera davanti al soggetto (+Z).
        camera.apply(.anterior)
        XCTAssertEqual(camera.position.z, 2000, accuracy: 1)
        XCTAssertEqual(camera.position.x, 0, accuracy: 1)
        // Vista laterale sinistra: telecamera dal lato sinistro del soggetto (+X).
        camera.apply(.left)
        XCTAssertEqual(camera.position.x, 2000, accuracy: 1)
        camera.apply(.superior)
        XCTAssertGreaterThan(camera.position.y, 1900)
        XCTAssertEqual(camera.nearestPreset, .superior)

        // Un punto al centro si proietta al centro dello schermo.
        camera.apply(.anterior)
        let size = SIMD2<Float>(1000, 800)
        let p = camera.project(.zero, viewSize: size)
        XCTAssertEqual(p?.x ?? 0, 500, accuracy: 1)
        XCTAssertEqual(p?.y ?? 0, 400, accuracy: 1)
        // Il raggio centrale punta verso il bersaglio.
        let ray = camera.ray(atViewPoint: SIMD2(500, 400), viewSize: size)
        XCTAssertEqual(simd_dot(ray.direction, SIMD3<Float>(0, 0, -1)), 1, accuracy: 0.001)
    }

    func testClipPlaneHalfSpace() {
        let plane = ClipPlane(axis: .sagittal, offset: 100, flipped: false)
        let p = plane.packed
        func inside(_ v: SIMD3<Float>) -> Bool { simd_dot(SIMD3(p.x, p.y, p.z), v) + p.w >= 0 }
        XCTAssertTrue(inside(SIMD3(150, 0, 0)))
        XCTAssertFalse(inside(SIMD3(50, 0, 0)))

        let flipped = ClipPlane(axis: .sagittal, offset: 100, flipped: true).packed
        func insideFlipped(_ v: SIMD3<Float>) -> Bool {
            simd_dot(SIMD3(flipped.x, flipped.y, flipped.z), v) + flipped.w >= 0
        }
        XCTAssertFalse(insideFlipped(SIMD3(150, 0, 0)))
        XCTAssertTrue(insideFlipped(SIMD3(50, 0, 0)))
    }

    func testViewStateRoundTrip() {
        let state = AnatomyViewState(cameraTarget: [1, 2, 3], cameraDistance: 900, cameraYaw: 0.5,
                                     cameraPitch: -0.2, visibleSystems: [1, 2],
                                     systemOpacity: ["2": 0.4], hiddenStructures: ["FMA1"],
                                     isolatedStructures: [], selected: ["FMA2"], clipEnabled: true,
                                     clipAxis: 1, clipOffset: 25, clipFlipped: true, explode: 0.3,
                                     ghostOthers: true)
        let decoded = AnatomyViewState.decode(state.encodedString())
        XCTAssertEqual(decoded, state)
    }
}
