import Foundation
import AnatomyCore

/// Contenuti redazionali (nome italiano, nome latino, origine, inserzione,
/// innervazione, vascolarizzazione, note cliniche) distribuiti con l'app come
/// file dati. Vengono agganciati alle strutture del dataset per ID FMA oppure
/// per nome inglese esatto, ignorando i termini di lato.
///
/// Le strutture senza voce redazionale restano con i soli dati del dataset:
/// l'interfaccia dichiara la differenza invece di riempire i campi vuoti.
public struct CuratedEntry: Sendable {
    public var key: String
    public var nameIT: String?
    public var nameLA: String?
    public var synonyms: [String]
    public var descriptionText: String?
    public var function: String?
    public var origin: String?
    public var insertion: String?
    public var innervation: String?
    public var bloodSupply: String?
    public var clinical: String?
    /// Suffisso di lato da applicare al nome italiano (nil per le impari).
    public var lateralSuffix: String?

    public var relations: [AnatomyRelation] { [] }

    func applying(laterality: Laterality) -> CuratedEntry {
        guard laterality != .unpaired, let it = nameIT else { return self }
        var copy = self
        let first = it.split(separator: " ").first.map(String.init)?.lowercased() ?? ""
        let feminineWords: Set<String> = ["parte", "cartilagine", "falange", "superficie", "radice", "porzione"]
        let feminine = first.hasSuffix("a") || feminineWords.contains(first)
        let suffix: String
        switch laterality {
        case .right: suffix = feminine ? " destra" : " destro"
        case .left:  suffix = feminine ? " sinistra" : " sinistro"
        case .unpaired: suffix = ""
        }
        copy.nameIT = it + suffix
        return copy
    }

    public func apply(to s: inout AnatomyStructure) {
        let e = applying(laterality: s.laterality)
        if let v = e.nameIT { s.nameIT = v }
        if let v = e.nameLA { s.nameLA = v }
        if !e.synonyms.isEmpty { s.synonyms = e.synonyms }
        if let v = e.descriptionText { s.descriptionText = v }
        if let v = e.function { s.function = v }
        if let v = e.origin { s.origin = v }
        if let v = e.insertion { s.insertion = v }
        if let v = e.innervation { s.innervation = v }
        if let v = e.bloodSupply { s.bloodSupply = v }
        if let v = e.clinical { s.clinicalNotes = v }
        s.contentSource = .curated
    }
}

public enum CuratedContent {

    /// Tabella indicizzata per chiave normalizzata.
    public struct Table: Sendable {
        var byKey: [String: CuratedEntry] = [:]

        public var count: Int { byKey.count }

        /// Cerca per ID del concetto e, in subordine, per nome inglese
        /// privato dei termini di lato.
        public subscript(_ conceptID: String) -> CuratedEntry? {
            byKey[conceptID.lowercased()]
        }

        public func entry(conceptID: String, nameEN: String) -> CuratedEntry? {
            if let e = byKey[conceptID.lowercased()] { return e }
            return byKey[CuratedContent.normalizeName(nameEN)]
        }
    }

    static func normalizeName(_ s: String) -> String {
        var t = " " + s.lowercased() + " "
        for w in [" right ", " left "] {
            while let r = t.range(of: w) { t.replaceSubrange(r, with: " ") }
        }
        return t.split(separator: " ").joined(separator: " ")
    }

    /// Contenuti inglesi, tenuti in un file separato: l'app lavora in
    /// italiano, il sito pubblico serve entrambe le lingue.
    public static func loadEnglish() -> Table {
        guard let f = Bundle.module.url(forResource: "curated_en", withExtension: "tsv"),
              let text = try? String(contentsOf: f, encoding: .utf8) else { return Table() }
        var table = Table()
        var columns: [String] = []
        text.enumerateLines { line, _ in
            if line.hasPrefix("#") || line.isEmpty { return }
            let parts = line.components(separatedBy: "\t")
            if columns.isEmpty { columns = parts; return }
            func value(_ name: String) -> String? {
                guard let idx = columns.firstIndex(of: name), idx < parts.count else { return nil }
                let v = parts[idx].trimmingCharacters(in: .whitespaces)
                return v.isEmpty ? nil : v
            }
            guard let key = value("key") else { return }
            let entry = CuratedEntry(
                key: key, nameIT: nil, nameLA: nil, synonyms: [],
                descriptionText: value("description"), function: value("function"),
                origin: value("origin"), insertion: value("insertion"),
                innervation: value("innervation"), bloodSupply: value("blood_supply"),
                clinical: value("clinical"), lateralSuffix: nil)
            table.byKey[normalizeName(key)] = entry
            table.byKey[key.lowercased()] = entry
        }
        return table
    }

    public static func load(url: URL?) -> Table {
        let fileURL: URL?
        if let u = url {
            fileURL = u
        } else {
            fileURL = Bundle.module.url(forResource: "curated_it_la", withExtension: "tsv")
        }
        guard let f = fileURL, let text = try? String(contentsOf: f, encoding: .utf8) else {
            return Table()
        }
        var table = Table()
        var columns: [String] = []
        text.enumerateLines { line, _ in
            if line.hasPrefix("#") || line.isEmpty { return }
            let parts = line.components(separatedBy: "\t")
            if columns.isEmpty {
                columns = parts
                return
            }
            func value(_ name: String) -> String? {
                guard let idx = columns.firstIndex(of: name), idx < parts.count else { return nil }
                let v = parts[idx].trimmingCharacters(in: .whitespaces)
                return v.isEmpty ? nil : v
            }
            guard let key = value("key") else { return }
            let entry = CuratedEntry(
                key: key,
                nameIT: value("name_it"),
                nameLA: value("name_la"),
                synonyms: (value("synonyms") ?? "").components(separatedBy: ";")
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
                descriptionText: value("description"),
                function: value("function"),
                origin: value("origin"),
                insertion: value("insertion"),
                innervation: value("innervation"),
                bloodSupply: value("blood_supply"),
                clinical: value("clinical"),
                lateralSuffix: nil
            )
            table.byKey[normalizeName(key)] = entry
            table.byKey[key.lowercased()] = entry
        }
        return table
    }
}
