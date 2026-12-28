import XCTest
import simd
@testable import AnatomyCore
@testable import AnatomyRender

/// Sezione Biomeccanica: catalogo coerente, scheletro articolato, verso dei
/// movimenti e comportamento dei muscoli. I test sulla geometria usano
/// l'atlante installato e si saltano dove non c'è (CI).
final class BiomechanicsTests: XCTestCase {

    // MARK: Catalogo (senza atlante)

    func testCatalogIsConsistent() {
        let ids = MovementCatalog.movements.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "identificativi duplicati")
        let known = Set(MovementCatalog.sources.map(\.key))
        for m in MovementCatalog.complete {
            XCTAssertFalse(m.steps.isEmpty, "\(m.id): nessun passo animato")
            XCTAssertFalse(m.summary.isEmpty || m.joints.isEmpty || m.range.isEmpty, "\(m.id): scheda incompleta")
            XCTAssertFalse(m.simplifications.isEmpty, "\(m.id): semplificazioni non dichiarate")
            XCTAssertTrue(m.units.contains { $0.role == .agonist }, "\(m.id): nessun agonista")
            XCTAssertTrue(m.units.contains { $0.role == .antagonist }, "\(m.id): nessun antagonista")
            for key in m.sources { XCTAssertTrue(known.contains(key), "\(m.id): fonte sconosciuta \(key)") }
            XCTAssertFalse(m.sources.isEmpty, "\(m.id): senza fonti")
        }
        // Ogni distretto principale ha almeno un movimento animato.
        for d in [Movement.District.shoulder, .elbow, .wrist, .hip, .knee, .ankle, .trunk, .neck] {
            XCTAssertTrue(MovementCatalog.complete.contains { $0.district == d }, "\(d) senza movimenti")
        }
    }

    func testSegmentTableMatchesTheShaders() {
        XCTAssertEqual(Segment.count, RenderUniforms.segmentCount)
        let indices = Segment.all.map(\.index)
        XCTAssertEqual(Set(indices).count, Segment.count)
        XCTAssertEqual(indices.max(), Segment.count - 1)
        // I padri precedono i figli: la cinematica li percorre in ordine.
        for (position, s) in Segment.all.enumerated() {
            if let parent = s.parent {
                XCTAssertLessThan(Segment.all.firstIndex(of: parent)!, position)
            }
        }
    }

    func testBoneClassification() {
        XCTAssertEqual(SkeletonRig.segment(forBone: "right femur", laterality: .right), Segment(.femur, .right))
        XCTAssertEqual(SkeletonRig.segment(forBone: "left tibia", laterality: .left), Segment(.shank, .left))
        XCTAssertEqual(SkeletonRig.segment(forBone: "atlas", laterality: .unpaired), Segment(.c1))
        XCTAssertEqual(SkeletonRig.segment(forBone: "fifth lumbar vertebra", laterality: .unpaired), Segment(.l5))
        XCTAssertEqual(SkeletonRig.segment(forBone: "right eighth rib", laterality: .right), Segment(.thorax))
        XCTAssertEqual(SkeletonRig.segment(forBone: "distal phalanx of right thumb", laterality: .right), Segment(.hand, .right))
        XCTAssertEqual(SkeletonRig.segment(forBone: "navicular bone of right foot", laterality: .right), Segment(.foot, .right))
        // Ciò che il dataset mette nello scheletro senza esserlo.
        XCTAssertNil(SkeletonRig.segment(forBone: "right occipital lobe", laterality: .right))
    }

    func testExcursionIsSmoothAndClosesTheLoop() {
        XCTAssertEqual(MotionSolver.excursion(phase: 0), 0, accuracy: 1e-5)
        XCTAssertEqual(MotionSolver.excursion(phase: 0.48), 1, accuracy: 1e-5)
        XCTAssertEqual(MotionSolver.excursion(phase: 0.999), 0, accuracy: 1e-3)
        var previous = MotionSolver.excursion(phase: 0)
        for k in 1...400 {
            let e = MotionSolver.excursion(phase: Float(k) / 400)
            XCTAssertLessThan(abs(e - previous), 0.012, "scatto a \(k)")   // nessun salto fra fotogrammi
            previous = e
        }
    }

    // MARK: Con l'atlante

    private func solver() throws -> (MotionSolver, AnatomyDB, MeshPack) {
        let id = Preferences.shared.lastDatasetID.isEmpty ? "bodyparts3d-4.0" : Preferences.shared.lastDatasetID
        let packURL = AppPaths.packURL(dataset: id)
        guard FileManager.default.fileExists(atPath: packURL.path) else { throw XCTSkip("atlante non installato") }
        let pack = try MeshPack(url: packURL)
        let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
        return (MotionSolver(pack: pack, db: db), db, pack)
    }

    /// Da che parte va ogni movimento (x+ sinistra del soggetto, y+ alto, z+ avanti).
    func testEveryMovementGoesTheRightWay() throws {
        let (solver, db, pack) = try solver()
        // movimento → (osso di riferimento, asse 0/1/2, segno atteso)
        let expected: [String: (String, Int, Float)] = [
            "shoulder-flexion": ("right first metacarpal bone", 1, 1),
            "shoulder-extension": ("right first metacarpal bone", 2, -1),
            "shoulder-abduction": ("right first metacarpal bone", 1, 1),
            "shoulder-adduction": ("right first metacarpal bone", 0, 1),
            "shoulder-external-rotation": ("right first metacarpal bone", 0, -1),
            "shoulder-internal-rotation": ("right first metacarpal bone", 0, 1),
            "elbow-flexion": ("right first metacarpal bone", 1, 1),
            "elbow-extension": ("right first metacarpal bone", 1, -1),
            "forearm-pronation": ("right first metacarpal bone", 0, 1),
            "forearm-supination": ("right first metacarpal bone", 0, -1),
            "wrist-flexion": ("right first metacarpal bone", 2, 1),
            "wrist-extension": ("right first metacarpal bone", 2, -1),
            "hip-flexion": ("right first metatarsal bone", 2, 1),
            "hip-extension": ("right first metatarsal bone", 2, -1),
            "hip-abduction": ("right first metatarsal bone", 0, -1),
            "hip-adduction": ("right first metatarsal bone", 0, 1),
            "hip-external-rotation": ("right first metatarsal bone", 0, 1),
            "hip-internal-rotation": ("right first metatarsal bone", 0, -1),
            "knee-flexion": ("right first metatarsal bone", 2, -1),
            "knee-extension": ("right first metatarsal bone", 2, 1),
            "ankle-dorsiflexion": ("right first metatarsal bone", 1, 1),
            "ankle-plantarflexion": ("right first metatarsal bone", 1, -1),
            "trunk-flexion": ("body of sternum", 2, 1),
            "trunk-extension": ("body of sternum", 2, -1),
            "trunk-lateral-flexion": ("body of sternum", 0, -1),
            "trunk-rotation": ("body of sternum", 0, 1),
            "neck-flexion": ("right nasal bone", 1, -1),
            "neck-extension": ("right nasal bone", 1, 1),
            "neck-rotation": ("right nasal bone", 0, 1),
        ]
        let meshByName = Dictionary(db.allStructures().compactMap { s in s.meshIndex.map { (s.nameEN, $0) } },
                                    uniquingKeysWith: { a, _ in a })
        for m in MovementCatalog.complete {
            guard let (bone, axis, sign) = expected[m.id] else { XCTFail("\(m.id): direzione attesa non dichiarata"); continue }
            let p = solver.prepare(m)
            guard let mesh = meshByName[bone], let b = p.bindings[mesh] else { XCTFail("\(m.id): osso \(bone) assente"); continue }
            let c = pack.structures[mesh].center
            let d = MotionSolver.posed(c, binding: b, segments: solver.segments(for: p, excursion: 1))
                  - MotionSolver.posed(c, binding: b, segments: solver.segments(for: p, excursion: 0))
            XCTAssertGreaterThan(d[axis] * sign, 4, "\(m.id): \(bone) si sposta di \(d), verso opposto all'atteso")
        }
    }

    /// Fra i muscoli a corda, chi produce il movimento si accorcia e chi si
    /// oppone si allunga; ogni muscolo del catalogo esiste nell'atlante,
    /// salvo le assenze note.
    func testMusclesFollowTheirRole() throws {
        let (solver, _, _) = try solver()
        let knownMissing = ["Lungo del collo"]   // nell'atlante c'è solo il lato destro
        for m in MovementCatalog.complete {
            let p = solver.prepare(m)
            for d in p.diagnostics where d.contains("non trovato") {
                XCTAssertTrue(knownMissing.contains { d.contains($0) }, "\(m.id): \(d)")
            }
            let rest = solver.segments(for: p, excursion: 0), end = solver.segments(for: p, excursion: 1)
            for u in p.units where u.unit.bulge >= 0.25 {
                guard let first = u.muscles.first, let b = p.bindings[first], !b.wraps else { continue }
                func length(_ s: [simd_float4x4]) -> Float {
                    simd_distance(MotionSolver.posed(b.origin, binding: .rigid(b.segmentA), segments: s),
                                  MotionSolver.posed(b.insertion, binding: .rigid(b.segmentB), segments: s))
                }
                let change = length(end) / max(length(rest), 0.001) - 1
                if u.unit.role == .agonist { XCTAssertLessThan(change, 0.02, "\(m.id): «\(u.unit.label)» agonista che si allunga") }
                if u.unit.role == .antagonist { XCTAssertGreaterThan(change, -0.02, "\(m.id): «\(u.unit.label)» antagonista che si accorcia") }
            }
        }
    }

    /// Le estremità dei muscoli restano attaccate alle ossa lungo tutto il
    /// movimento. Si misura sui vertici veri: la parte del muscolo che a
    /// riposo tocca l'osso d'inserzione deve restargli accanto in posa, con
    /// la stessa formula dello shader e i segmenti dichiarati nel catalogo.
    func testAttachmentsStayOnTheBones() throws {
        let (solver, _, _) = try solver()
        var checked = 0
        for m in MovementCatalog.complete {
            let p = solver.prepare(m)
            for e in [Float(0.5), 1] {
                let segments = solver.segments(for: p, excursion: e)
                let bindings = solver.bindings(for: p, excursion: e)
                for u in p.units {
                    let all = u.muscles + u.tendons
                    let cloud = all.flatMap { mesh in solver.rig.points(ofMesh: mesh, limit: 300).map { (mesh, $0) } }
                    for (kind, gapAtRest) in [(u.unit.origin, u.originGap), (u.unit.insertion, u.insertionGap)] {
                        // Dove il modello non arriva all'osso non c'è contatto da conservare.
                        guard gapAtRest < 12 else { continue }
                        let segment = Segment(kind, u.side)
                        let bone = solver.rig.points(of: segment)
                        guard !bone.isEmpty else { continue }
                        // I punti del muscolo più vicini all'osso, a riposo…
                        let near = cloud.map { ($0, MotionSolver.distance($0.1, to: bone)) }
                            .sorted { $0.1 < $1.1 }.prefix(max(4, cloud.count / 50))
                        // …e in posa, rispetto all'osso in posa.
                        let posedBone = bone.map { MotionSolver.posed($0, binding: .rigid(segment.index), segments: segments) }
                        let worst = near.map { item -> Float in
                            let binding = bindings[item.0.0]!
                            // I fogli muscolari pesano ogni punto con la vicinanza alle ossa.
                            let weight = binding.usesVertexWeights ? solver.sheetWeight(item.0.1, unit: u) : nil
                            let q = MotionSolver.posed(item.0.1, binding: binding, segments: segments, weight: weight)
                            return MotionSolver.distance(q, to: posedBone) - item.1
                        }.max() ?? 0
                        // Unica eccezione dichiarata: il tendine dei vasti, che
                        // girando attorno ai condili se ne scosta di un paio di
                        // centimetri (il modello non conosce la forma dell'osso).
                        let limit: Float = u.unit.label.hasPrefix("Vasti") && kind == .femur ? 26 : 14
                        XCTAssertLessThan(worst, limit,
                                          "\(m.id) «\(u.unit.label)»: si stacca di \(Int(worst)) mm da \(kind) a escursione \(e)")
                        checked += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 200, "troppi pochi attacchi verificati: il test non sta misurando")
    }
}
