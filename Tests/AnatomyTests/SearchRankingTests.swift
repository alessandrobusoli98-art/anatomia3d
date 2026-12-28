import XCTest
@testable import AnatomyCore

/// La classifica dell'app deve coincidere con quella del sito: stessi casi
/// (web/tests/search-cases.json), stesso campione di dati.
final class SearchRankingTests: XCTestCase {
    private var web: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("web/tests")
    }

    func testNormalizationMatchesTheSite() {
        XCTAssertEqual(SearchRanking.normalize("Tendine d’Achille"), "tendine d achille")
        XCTAssertEqual(SearchRanking.normalize("Nervo dell'Avambraccio"), "nervo dell avambraccio")
        XCTAssertEqual(SearchRanking.normalize("Ulnare è"), "ulnare e")
        XCTAssertEqual(SearchRanking.terms("tendine d'Achille tendine"), ["tendine", "achille"])
        XCTAssertEqual(SearchRanking.terms(String(repeating: "ab ", count: 50) + "cd ef gh ij kl mn op qr st").count, 8)
    }

    func testSharedCasesOnTheSample() throws {
        struct Entry: Decodable { let fma: String; let it: String?; let en: String; let la: String?; let sys: Int; let c: Int }
        struct System: Decodable { let key: Int; let name: String; let nameEN: String? }
        struct Case: Decodable { let q: String; let top: String }
        struct Cases: Decodable { let cases: [Case] }
        let data = web.appendingPathComponent("fixtures/public/data")
        let index = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: data.appendingPathComponent("index.json")))
        let systems = try JSONDecoder().decode([System].self, from: Data(contentsOf: data.appendingPathComponent("systems.json")))
        let systemNames = Dictionary(uniqueKeysWithValues: systems.map { ($0.key, [$0.name] + ($0.nameEN.map { [$0] } ?? [])) })
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: web.appendingPathComponent("search-cases.json"))).cases
        XCTAssertFalse(cases.isEmpty)

        for c in cases {
            let terms = SearchRanking.terms(c.q)
            let ranked = index.compactMap { e -> (String, Double)? in
                let names = [e.it, e.en, e.la, e.fma].compactMap { $0 } + (systemNames[e.sys] ?? [])
                let candidate = SearchRanking.Candidate(names: names, curated: e.c == 1, displayName: e.it ?? e.en)
                return SearchRanking.score(candidate, terms: terms).map { (e.fma, $0) }
            }.sorted { $0.1 > $1.1 }
            XCTAssertEqual(ranked.first?.0, c.top, c.q)
        }
    }
}
