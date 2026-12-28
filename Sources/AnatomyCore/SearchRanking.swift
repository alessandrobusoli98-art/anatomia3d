import Foundation

/// Classifica dei risultati di ricerca, la stessa del sito e dell'endpoint MCP
/// (`web/lib/data.ts`): chi cerca «soleo» nell'app, su anatomia3d.app o da
/// Claude deve vedere per primo lo stesso muscolo.
///
/// Per ogni termine conta la corrispondenza migliore fra i nomi della
/// struttura (italiano, inglese, latino, codice, sistema): nome identico 100,
/// inizio del nome 70, stessa parola salvo la desinenza 60, inizio di parola
/// 50, contenuto 25. Una struttura vale solo se ogni termine trova riscontro.
/// A parità vincono le schede redazionali e i nomi più brevi.
public enum SearchRanking {
    public struct Candidate {
        public var names: [String]
        public var curated: Bool
        public var displayName: String

        public init(names: [String], curated: Bool, displayName: String) {
            self.names = names; self.curated = curated; self.displayName = displayName
        }
    }

    /// Testo confrontabile: senza accenti, minuscolo, con l'elisione sciolta
    /// («d'Achille» → «d achille»), come `normalize` nel sito.
    public static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive], locale: nil)
        let spaced = folded.replacingOccurrences(of: "['’ʼ`]", with: " ", options: .regularExpression)
        return spaced.lowercased()
    }

    /// Termini della domanda: al massimo 8, senza doppioni né lettere isolate.
    public static func terms(_ query: String) -> [String] {
        var seen = Set<String>()
        return normalize(String(query.prefix(200)))
            .split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.count >= 2 && seen.insert($0).inserted }
            .prefix(8).map { $0 }
    }

    /// Punteggio di una struttura; nil se qualche termine non trova riscontro.
    public static func score(_ c: Candidate, terms: [String]) -> Double? {
        guard !terms.isEmpty else { return nil }
        let names = c.names.map(normalize)
        var total = 0.0
        for t in terms {
            let best = names.map { termScore(t, $0) }.max() ?? 0
            if best == 0 { return nil }
            total += best
        }
        total += c.curated ? 8 : 0
        total -= Double(min(c.displayName.count, 60)) / 12
        return total
    }

    static func termScore(_ t: String, _ h: String) -> Double {
        if h == t { return 100 }
        if h.hasPrefix(t) { return 70 }
        if startsWord(t, in: h) { return 50 }
        if h.contains(t) { return 25 }
        if sameStem(t, h) { return 60 }
        return 0
    }

    /// Vero se `t` compare all'inizio di una parola di `h` (il `\b` del sito).
    static func startsWord(_ t: String, in h: String) -> Bool {
        var search = h.startIndex..<h.endIndex
        while let r = h.range(of: t, range: search) {
            if r.lowerBound == h.startIndex { return true }
            let before = h[h.index(before: r.lowerBound)]
            if !(before.isLetter || before.isNumber || before == "_") { return true }
            search = h.index(after: r.lowerBound)..<h.endIndex
        }
        return false
    }

    /// Parole che differiscono solo nell'ultima lettera: «legamento» e «legamenti».
    static func sameStem(_ a: String, _ b: String) -> Bool {
        guard a.count >= 5, b.count >= 5, abs(a.count - b.count) <= 1 else { return false }
        let stem = min(a.count, b.count) - 1
        return a.prefix(stem) == b.prefix(stem)
    }
}
