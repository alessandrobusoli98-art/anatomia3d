import XCTest
import AnatomyCore

/// La prima schermata è l'unica che ogni utente vede per forza: vale la pena
/// bloccarne le proprietà invece di riscoprirle a ogni modifica.
final class OpeningViewTests: XCTestCase {

    func testOpeningViewIsTheSkeleton() {
        let visible = AnatomySystem.defaultVisible
        XCTAssertTrue(visible.contains(.skeletal))
        XCTAssertFalse(visible.contains(.muscular),
                       "l'app non deve aprirsi su un corpo scorticato")
        XCTAssertTrue(visible.isDisjoint(with: AnatomySystem.facialContext),
                      "all'apertura non c'è tessuto molle in scena")
    }

    /// La barra dei preset indica una vista: deve essere quella in scena.
    func testOpeningPresetMatchesTheDefaultSystems() {
        let preset = SystemPreset.opening
        XCTAssertEqual(preset.configuration.visible, AnatomySystem.defaultVisible,
                       "il preset «\(preset.italianName)» accende sistemi diversi dalla vista iniziale")
        XCTAssertTrue(preset.configuration.faded.isEmpty,
                      "la vista d'apertura non sfuma nulla: niente strutture a metà")
    }

    /// Occhi e gengive compaiono solo quando hanno un contesto attorno.
    func testFacialDetailsFollowTheVisibleSystems() {
        XCTAssertEqual(AnatomyDetails.patterns(forVisible: AnatomySystem.defaultVisible),
                       AnatomyDetails.dentition,
                       "sul solo scheletro devono restare i soli denti")
        XCTAssertEqual(AnatomyDetails.patterns(forVisible: [.skeletal, .muscular]),
                       AnatomyDetails.all,
                       "con i muscoli in scena tornano occhi e gengive")
        XCTAssertEqual(AnatomyDetails.patterns(forVisible: [.skeletal, .ligament, .cartilage]),
                       AnatomyDetails.dentition,
                       "cartilagini e legamenti non giustificano un occhio in un'orbita vuota")
    }
}

/// Il pack e il database condividono l'indice della mesh: se i due ordini si
/// disallineano ogni scheda dell'atlante mostra la geometria di un'altra
/// struttura, e il modello resta valido in ogni altro controllo. È già
/// successo rigenerando i livelli di dettaglio con un riordino di mezzo.
final class PackOrderTests: XCTestCase {
    func testTheDatasetOnThisMachineKeepsConceptsAndMeshesAligned() throws {
        let installed = DatasetManifest.installed()
        try XCTSkipIf(installed.isEmpty, "nessun dataset installato")
        let id = installed[0].id
        let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
        let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)

        var misplaced: [String] = []
        for i in 0..<pack.structureCount {
            let concept = pack.conceptID(of: i)
            guard let record = db.structure(conceptID: concept) else { continue }
            if record.meshIndex != i {
                misplaced.append("\(concept): database \(record.meshIndex.map(String.init) ?? "—"), pack \(i)")
            }
        }
        XCTAssertTrue(misplaced.isEmpty,
                      "\(misplaced.count) strutture disallineate, per esempio \(misplaced.prefix(3).joined(separator: "; "))")
    }
}
