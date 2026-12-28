import XCTest
@testable import AnatomyCore

/// La scheda dichiara da dove viene ogni campo. Fino alla 1.0.2 ogni nome e
/// ogni descrizione portava l'etichetta «scheda», anche quando era composto
/// dal procedimento di importazione o ricostruito: qui si tiene ferma la
/// regola che lo ha corretto.
final class FieldSourceTests: XCTestCase {

    private func structure(_ id: String, source: FieldSource) -> AnatomyStructure {
        AnatomyStructure(conceptID: id, meshIndex: 0, nameEN: "x", nameLA: nil, nameIT: "x", synonyms: [],
                         system: .muscular, region: .unknown, laterality: .unpaired,
                         descriptionText: "x", function: nil, origin: nil, insertion: nil,
                         innervation: nil, bloodSupply: nil, clinicalNotes: nil,
                         contentSource: source, datasetName: "test")
    }

    func testOnlyCuratedEntriesAreCurated() {
        let curated = structure("FMA1", source: .curated)
        XCTAssertEqual(curated.source(of: .nameIT), .curated)
        XCTAssertEqual(curated.source(of: .description), .curated)
        XCTAssertEqual(curated.source(of: .nameEN), .dataset)

        let plain = structure("FMA2", source: .dataset)
        XCTAssertEqual(plain.source(of: .nameIT), .derived)
        XCTAssertEqual(plain.source(of: .description), .derived)
        XCTAssertEqual(plain.source(of: .synonyms), .dataset)
    }

    func testComposedEnglishNamesOfTendons() {
        XCTAssertEqual(structure("TD578F07", source: .dataset).source(of: .nameEN), .derived)
        XCTAssertEqual(structure("TB85D93A", source: .reconstructed).source(of: .nameEN), .derived)
        XCTAssertEqual(structure("ZA743A4B", source: .dataset).source(of: .nameEN), .dataset)
    }

    func testReconstructionsAndRecordedSourcesWin() {
        let sheet = structure("ZA743A4B", source: .reconstructed)
        XCTAssertEqual(sheet.source(of: .description), .reconstructed)
        XCTAssertEqual(sheet.source(of: .nameIT), .derived)
        let named = structure("FMA13326", source: .dataset)
        XCTAssertEqual(named.source(of: .nameIT, recorded: ["name_it": .wikidata]), .wikidata)
    }

    /// Un atlante nuovo letto da un'app vecchia, e viceversa: i valori
    /// sconosciuti non devono rompere niente.
    func testSourcesRoundTripThroughTheirRawValues() {
        for s in [FieldSource.dataset, .curated, .reconstructed, .wikidata, .derived] {
            XCTAssertEqual(FieldSource(rawValue: s.rawValue), s)
        }
        XCTAssertNil(FieldSource(rawValue: "sconosciuta"))
    }
}
