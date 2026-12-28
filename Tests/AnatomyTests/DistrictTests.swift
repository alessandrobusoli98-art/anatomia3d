import XCTest
@testable import AnatomyCore

/// I distretti decidono che cosa compare isolando una parte del corpo: un
/// errore mostra un muscolo nella testa o una mano nel braccio sbagliato.
final class DistrictTests: XCTestCase {

    /// I nomi inglesi del dataset ingannano chi li legge per parole chiave.
    func testBoneNamesThatLookLikeOtherRegions() {
        XCTAssertEqual(BodyDistrict.bone(named: "right maxilla"), .head)        // non «axilla»
        XCTAssertNil(BodyDistrict.bone(named: "tarsal plate of left upper eyelid")) // non il tarso del piede
        XCTAssertNil(BodyDistrict.bone(named: "left occipital lobe"))           // nello scheletro per errore
        XCTAssertEqual(BodyDistrict.bone(named: "right hip bone"), .pelvis)
        XCTAssertEqual(BodyDistrict.bone(named: "left scapula"), .upperLimb)
        XCTAssertEqual(BodyDistrict.bone(named: "distal phalanx of right big toe"), .lowerLimb)
        XCTAssertEqual(BodyDistrict.bone(named: "distal phalanx of right thumb"), .upperLimb)
        XCTAssertEqual(BodyDistrict.bone(named: "atlas"), .neck)
        XCTAssertEqual(BodyDistrict.bone(named: "left twelfth rib"), .thorax)
        XCTAssertEqual(BodyDistrict.bone(named: "third lumbar vertebra"), .abdomen)
    }

    func testOneSidedLimbLeavesOutMeshesSpanningBothSides() {
        let arm = DistrictChoice.rightUpperLimb
        XCTAssertTrue(arm.contains(.init(district: .upperLimb, side: .right)))
        XCTAssertFalse(arm.contains(.init(district: .upperLimb, side: .left)))
        XCTAssertFalse(arm.contains(.init(district: .upperLimb, side: .both)))
        XCTAssertFalse(arm.contains(.init(district: .lowerLimb, side: .right)))
    }

    func testTrunkGathersItsThreeParts() {
        for d in [BodyDistrict.thorax, .abdomen, .pelvis] {
            XCTAssertTrue(DistrictChoice.trunk.contains(.init(district: d, side: .both)))
        }
        XCTAssertFalse(DistrictChoice.trunk.contains(.init(district: .neck, side: .both)))
        XCTAssertEqual(DistrictChoice.rightLowerLimb.italianName, "Arto inferiore destro")
    }

    /// La mappa distribuita con l'app copre il dataset e ne mette ogni
    /// distretto: se manca, la figura resta spenta.
    func testBundledMapCoversEveryDistrict() throws {
        let map = try XCTUnwrap(DistrictMap.load(dataset: "bodyparts3d-4.0"))
        XCTAssertGreaterThan(map.entries.count, 2000)
        for d in BodyDistrict.allCases {
            XCTAssertTrue(map.entries.values.contains { $0.district == d }, "manca \(d)")
        }
        // Femore e omero hanno il loro lato: si isola un arto, non due.
        XCTAssertEqual(map.entries["FMA24474"]?.side, .right)  // femore destro
    }

    /// Un muscolo che passa da un distretto all'altro compare intero in
    /// ognuno: il gran pettorale nel braccio, per l'inserzione, e nel torace.
    func testStructureSpanningDistrictsAppearsInEach() {
        let arm = DistrictMap.Entry(district: .upperLimb, side: .right)
        let map = DistrictMap(dataset: "x", entries: ["P": arm, "T": .init(district: .thorax, side: .both)],
                              extra: ["P": [.init(district: .thorax, side: .both)]])
        XCTAssertEqual(map.places(of: "P").count, 2)
        XCTAssertTrue(DistrictChoice.thorax.contains(any: map.places(of: "P")))
        XCTAssertTrue(DistrictChoice.trunk.contains(any: map.places(of: "P")))
        XCTAssertTrue(DistrictChoice.rightUpperLimb.contains(any: map.places(of: "P")))
        XCTAssertFalse(DistrictChoice.leftUpperLimb.contains(any: map.places(of: "P")))
        XCTAssertFalse(DistrictChoice.head.contains(any: map.places(of: "T")))
        XCTAssertTrue(map.places(of: "assente").isEmpty)
    }

    /// Le mappe scritte prima dei distretti secondari non hanno il campo:
    /// devono continuare a leggersi.
    func testMapWithoutSecondaryDistrictsStillDecodes() throws {
        let json = #"{"dataset":"x","entries":{"A":{"district":"neck","side":""}}}"#
        let map = try JSONDecoder().decode(DistrictMap.self, from: Data(json.utf8))
        XCTAssertNil(map.extra)
        XCTAssertEqual(map.places(of: "A").map(\.district), [.neck])
    }

    /// Nella mappa distribuita i muscoli che attraversano i confini compaiono
    /// in tutti i loro distretti, e i tendini seguono il loro muscolo.
    func testBundledMapPlacesCrossingMusclesInEveryDistrict() throws {
        let map = try XCTUnwrap(DistrictMap.load(dataset: "bodyparts3d-4.0"))
        // Parte sternocostale del gran pettorale destro: braccio e torace.
        let pec = map.places(of: "FMA79979").map(\.district)
        XCTAssertTrue(pec.contains(.upperLimb) && pec.contains(.thorax))
        // Sternocleidomastoideo destro: collo e testa.
        let scm = map.places(of: "FMA13408").map(\.district)
        XCTAssertTrue(scm.contains(.neck) && scm.contains(.head))
        for (id, extra) in map.extra ?? [:] {
            XCTAssertFalse(extra.contains { $0.district == map.entries[id]?.district },
                           "\(id): il distretto principale non va ripetuto fra i secondari")
        }
    }
}
