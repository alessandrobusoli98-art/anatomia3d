import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum DBError: Error, LocalizedError {
    case open(String)
    case sql(String)

    public var errorDescription: String? {
        switch self {
        case .open(let m): return "Impossibile aprire il database anatomico: \(m)"
        case .sql(let m):  return "Errore SQL: \(m)"
        }
    }
}

/// Database anatomico locale (SQLite + FTS5). Nessun servizio di rete.
public final class AnatomyDB {
    private var handle: OpaquePointer?
    public let url: URL
    /// true se la ricerca full-text è disponibile; in caso contrario si usa LIKE.
    public private(set) var hasFTS = false
    /// Gli atlanti anteriori alla r16 non hanno la tabella della provenienza
    /// dei campi: lì la provenienza si deduce e basta.
    public private(set) var hasFieldSources = false
    private let readOnly: Bool

    public init(url: URL, readOnly: Bool = false) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                               withIntermediateDirectories: true)
        // Una connessione in sola lettura non può riversare un registro WAL
        // rimasto pieno, e allora vede il database com'era prima delle
        // ultime scritture: `a3dtool structure` non trovava strutture appena
        // importate. Chi scrive riversa il registro chiudendo, ma un processo
        // che termina con exit() non arriva mai al deinit. Così, prima di
        // aprire in lettura, si riversa qui l'eventuale registro rimasto.
        if readOnly {
            let wal = url.path + "-wal"
            if let size = (try? FileManager.default.attributesOfItem(atPath: wal))?[.size] as? NSNumber,
               size.intValue > 0 {
                var writer: OpaquePointer?
                if sqlite3_open_v2(url.path, &writer, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK {
                    sqlite3_exec(writer, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
                }
                sqlite3_close_v2(writer)
            }
        }
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, handle != nil else {
            let msg = handle != nil ? String(cString: sqlite3_errmsg(handle)) : "open failed"
            throw DBError.open(msg)
        }
        self.readOnly = readOnly
        exec("PRAGMA journal_mode=WAL;")
        exec("PRAGMA synchronous=NORMAL;")
        exec("PRAGMA foreign_keys=ON;")
        hasFTS = (try? tableExists("structures_fts")) ?? false
        hasFieldSources = (try? tableExists("field_sources")) ?? false
    }

    /// Chiudendo si riversa il registro di scrittura nel file principale.
    /// Senza, una coda WAL rimasta sul disco fa vedere a una connessione in
    /// sola lettura un database vuoto: `a3dtool export-gltf` rispondeva
    /// «Nessuna struttura da esportare» su un dataset intatto.
    deinit {
        if handle != nil {
            if !readOnly { sqlite3_exec(handle, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil) }
            sqlite3_close_v2(handle)
        }
    }

    // MARK: - Primitive

    @discardableResult
    /// Provenienza registrata dei campi di una struttura, per nome di campo
    /// («name_it» → .wikidata). I campi senza riga si deducono con
    /// `AnatomyStructure.source(of:recorded:)`.
    public func fieldSources(of concept: String) -> [String: FieldSource] {
        guard hasFieldSources, let stmt = try? prepare("SELECT field, source FROM field_sources WHERE concept_id = ?1") else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept)
        var out: [String: FieldSource] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let f = text(stmt, 0), let s = text(stmt, 1).flatMap(FieldSource.init(rawValue:)) { out[f] = s }
        }
        return out
    }

    /// Copia segnalibri, note e viste salvate da un database precedente: un
    /// aggiornamento dell'atlante sostituisce il database intero, e quei dati
    /// sono dell'utente, non del dataset.
    ///
    /// Tutto o niente, in una transazione, con le colonne nominate una per una:
    /// un database precedente con colonne in più o in ordine diverso non fa
    /// fallire la copia. Ripetibile senza doppioni: di una nota vince la
    /// versione più recente, segnalibri e viste già presenti non si ricopiano.
    public func importUserData(from previous: URL) throws {
        let path = previous.path.replacingOccurrences(of: "'", with: "''")
        try must("ATTACH DATABASE '\(path)' AS previous")
        defer { _ = exec("DETACH DATABASE previous") }

        var tables = Set<String>()
        let list = try prepare("SELECT name FROM previous.sqlite_master WHERE type='table'")
        while sqlite3_step(list) == SQLITE_ROW { if let n = text(list, 0) { tables.insert(n) } }
        sqlite3_finalize(list)

        try must("BEGIN IMMEDIATE")
        do {
            if tables.contains("notes") {
                try must("""
                    INSERT INTO notes(concept_id, body, updated_at)
                        SELECT concept_id, body, updated_at FROM previous.notes WHERE true
                    ON CONFLICT(concept_id) DO UPDATE SET body = excluded.body, updated_at = excluded.updated_at
                        WHERE excluded.updated_at > notes.updated_at
                    """)
            }
            if tables.contains("bookmarks") {
                try must("""
                    INSERT OR IGNORE INTO bookmarks(concept_id, created_at)
                        SELECT concept_id, created_at FROM previous.bookmarks
                    """)
            }
            if tables.contains("saved_views") {
                try must("""
                    INSERT INTO saved_views(name, payload, created_at)
                        SELECT p.name, p.payload, p.created_at FROM previous.saved_views p
                        WHERE NOT EXISTS (SELECT 1 FROM saved_views s
                            WHERE s.name = p.name AND s.payload = p.payload AND s.created_at = p.created_at)
                    """)
            }
            try must("COMMIT")
        } catch {
            _ = exec("ROLLBACK")
            throw error
        }
    }

    // MARK: - Archivio personale

    /// Tabelle dei dati dell'utente. Stanno nell'archivio personale
    /// (`AppPaths.userDataURL`), separato dall'atlante: un aggiornamento
    /// dell'atlante sostituisce il suo database senza toccarle.
    static let userTablesSQL = """
        CREATE TABLE IF NOT EXISTS notes(
            concept_id TEXT PRIMARY KEY, body TEXT NOT NULL, updated_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS bookmarks(
            concept_id TEXT PRIMARY KEY, created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS saved_views(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL, payload TEXT NOT NULL, created_at REAL NOT NULL
        );
        """

    /// Apre (e se serve crea) l'archivio personale di segnalibri, note e viste.
    public static func openUserStore(at url: URL) throws -> AnatomyDB {
        let store = try AnatomyDB(url: url)
        try store.must(userTablesSQL)
        return store
    }

    /// Porta in questo archivio personale i dati dell'utente rimasti nel
    /// database di un atlante (le versioni dell'app fino alla 1.0.5 li
    /// scrivevano lì). Una volta sola per database: dopo la copia l'atlante
    /// riceve una marcatura, così un segnalibro tolto in seguito non torna.
    /// I dati originali restano nell'atlante.
    public func adoptUserData(fromAtlas atlas: AnatomyDB) throws {
        guard !((try? atlas.tableExists("user_data_adopted")) ?? false) else { return }
        try importUserData(from: atlas.url)
        try atlas.must("""
            CREATE TABLE IF NOT EXISTS user_data_adopted(at REAL NOT NULL);
            INSERT INTO user_data_adopted(at) VALUES (\(Date().timeIntervalSince1970));
            """)
    }

    /// Vero se i dati dell'utente di questo atlante sono già passati
    /// all'archivio personale.
    public var hasAdoptedUserData: Bool { (try? tableExists("user_data_adopted")) ?? false }

    /// Numero di strutture: zero vuol dire un atlante inutilizzabile.
    public func structureCount() -> Int {
        guard let stmt = try? prepare("SELECT count(*) FROM structures") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    /// Cancella segnalibri, note e viste: si usa sulla copia che finisce in
    /// un archivio distribuito, mai sul database in uso.
    public func clearUserData() throws {
        for table in ["notes", "bookmarks", "saved_views"] where (try? tableExists(table)) == true {
            try must("DELETE FROM \(table)")
        }
        // Anche la marcatura: in un atlante distribuito impedirebbe all'app
        // di adottare i dati che l'installazione vi ha appena copiato.
        try must("DROP TABLE IF EXISTS user_data_adopted")
    }

    /// Riscrive il file senza le pagine liberate dalle cancellazioni.
    public func vacuum() throws { try must("VACUUM") }

    /// Righe di dati dell'utente presenti in questo database.
    public func userDataRowCount() -> Int {
        var total = 0
        for table in ["notes", "bookmarks", "saved_views"] {
            guard (try? tableExists(table)) == true,
                  let stmt = try? prepare("SELECT count(*) FROM \(table)") else { continue }
            if sqlite3_step(stmt) == SQLITE_ROW { total += Int(sqlite3_column_int64(stmt, 0)) }
            sqlite3_finalize(stmt)
        }
        return total
    }

    private func exec(_ sql: String) -> Bool {
        sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK
    }

    private func must(_ sql: String) throws {
        if sqlite3_exec(handle, sql, nil, nil, nil) != SQLITE_OK {
            throw DBError.sql("\(String(cString: sqlite3_errmsg(handle))) — \(sql.prefix(160))")
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw DBError.sql("\(String(cString: sqlite3_errmsg(handle))) — \(sql.prefix(160))")
        }
        return s
    }

    private func bind(_ stmt: OpaquePointer, _ i: Int32, _ v: String?) {
        if let v { sqlite3_bind_text(stmt, i, v, -1, SQLITE_TRANSIENT) } else { sqlite3_bind_null(stmt, i) }
    }
    private func bind(_ stmt: OpaquePointer, _ i: Int32, _ v: Int?) {
        if let v { sqlite3_bind_int64(stmt, i, Int64(v)) } else { sqlite3_bind_null(stmt, i) }
    }
    private func text(_ stmt: OpaquePointer, _ i: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, i) else { return nil }
        let s = String(cString: c)
        return s.isEmpty ? nil : s
    }
    private func int(_ stmt: OpaquePointer, _ i: Int32) -> Int? {
        sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, i))
    }

    private func tableExists(_ name: String) throws -> Bool {
        let stmt = try prepare("SELECT 1 FROM sqlite_master WHERE name=? LIMIT 1")
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, name)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    public func transaction<T>(_ body: () throws -> T) throws -> T {
        try must("BEGIN IMMEDIATE")
        do {
            let r = try body()
            try must("COMMIT")
            return r
        } catch {
            exec("ROLLBACK")
            throw error
        }
    }

    // MARK: - Schema

    public func createSchema() throws {
        try must("""
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT);

        CREATE TABLE IF NOT EXISTS structures(
            concept_id     TEXT PRIMARY KEY,
            mesh_index     INTEGER,
            name_en        TEXT NOT NULL,
            name_la        TEXT,
            name_it        TEXT,
            synonyms       TEXT,
            system         INTEGER NOT NULL DEFAULT 0,
            region         INTEGER NOT NULL DEFAULT 0,
            laterality     INTEGER NOT NULL DEFAULT 0,
            description    TEXT,
            function       TEXT,
            origin         TEXT,
            insertion      TEXT,
            innervation    TEXT,
            blood_supply   TEXT,
            clinical       TEXT,
            content_source TEXT NOT NULL DEFAULT 'dataset',
            dataset        TEXT NOT NULL DEFAULT ''
        );
        CREATE INDEX IF NOT EXISTS idx_struct_system ON structures(system);
        CREATE INDEX IF NOT EXISTS idx_struct_mesh ON structures(mesh_index);
        CREATE INDEX IF NOT EXISTS idx_struct_name_en ON structures(name_en);

        CREATE TABLE IF NOT EXISTS taxonomy(
            parent TEXT NOT NULL, child TEXT NOT NULL, kind TEXT NOT NULL,
            PRIMARY KEY(parent, child, kind)
        );
        CREATE INDEX IF NOT EXISTS idx_tax_child ON taxonomy(child, kind);

        CREATE TABLE IF NOT EXISTS concepts(
            concept_id TEXT PRIMARY KEY,
            name_en TEXT NOT NULL,
            name_it TEXT,
            system INTEGER NOT NULL DEFAULT 0,
            mesh_descendants INTEGER NOT NULL DEFAULT 0,
            has_mesh INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE IF NOT EXISTS concept_meshes(
            concept_id TEXT NOT NULL, mesh_index INTEGER NOT NULL,
            PRIMARY KEY(concept_id, mesh_index)
        );

        CREATE TABLE IF NOT EXISTS relations(
            src TEXT NOT NULL, dst TEXT NOT NULL, kind TEXT NOT NULL, source TEXT NOT NULL,
            PRIMARY KEY(src, dst, kind)
        );
        CREATE INDEX IF NOT EXISTS idx_rel_dst ON relations(dst);

        CREATE TABLE IF NOT EXISTS notes(
            concept_id TEXT PRIMARY KEY, body TEXT NOT NULL, updated_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS bookmarks(
            concept_id TEXT PRIMARY KEY, created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS saved_views(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL, payload TEXT NOT NULL, created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS field_sources(
            concept_id TEXT NOT NULL, field TEXT NOT NULL, source TEXT NOT NULL, note TEXT,
            PRIMARY KEY(concept_id, field)
        );
        """)
        hasFieldSources = true

        // FTS5 è presente nel SQLite di sistema su macOS; se mancasse si ricade su LIKE.
        if (try? must("""
            CREATE VIRTUAL TABLE IF NOT EXISTS structures_fts USING fts5(
                concept_id UNINDEXED, body,
                tokenize='unicode61 remove_diacritics 2'
            );
            """)) != nil {
            hasFTS = true
        } else {
            hasFTS = false
        }
    }

    // MARK: - Scrittura (importazione)

    /// Testo indicizzato dalla ricerca per una struttura: nomi, sinonimi,
    /// sistema, regione, identificativo, funzione e descrizione.
    static func searchBodyParts(of s: AnatomyStructure) -> [String] {
        [s.nameEN, s.nameIT ?? "", s.nameLA ?? "", s.synonyms.joined(separator: " "),
         s.system.italianName, s.region.italianName, s.conceptID,
         s.function ?? "", s.descriptionText ?? ""]
    }

    /// Ricostruisce l'indice di ricerca da `structures`. Serve dopo ogni
    /// modifica fatta con SQL diretto (rinomine, correzioni di lato): l'indice
    /// è una tabella FTS5 con contenuto proprio e non segue gli UPDATE.
    public func rebuildSearchIndex() throws {
        guard hasFTS else { return }
        guard exec("DELETE FROM structures_fts") else { throw DBError.sql("DELETE structures_fts") }
        let f = try prepare("INSERT INTO structures_fts(concept_id, body) VALUES (?1, ?2)")
        defer { sqlite3_finalize(f) }
        for s in allStructures() {
            sqlite3_reset(f)
            bind(f, 1, s.conceptID)
            bind(f, 2, Self.searchBodyParts(of: s).filter { !$0.isEmpty }.joined(separator: " · "))
            guard sqlite3_step(f) == SQLITE_DONE else { throw DBError.sql(String(cString: sqlite3_errmsg(handle))) }
        }
        _ = exec("INSERT INTO structures_fts(structures_fts) VALUES('optimize')")
    }

    public func insert(structures: [AnatomyStructure]) throws {
        let sql = """
        INSERT OR REPLACE INTO structures
        (concept_id, mesh_index, name_en, name_la, name_it, synonyms, system, region, laterality,
         description, function, origin, insertion, innervation, blood_supply, clinical,
         content_source, dataset)
        VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18)
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var ftsStmt: OpaquePointer?
        if hasFTS {
            ftsStmt = try prepare("INSERT INTO structures_fts(concept_id, body) VALUES (?1, ?2)")
        }
        defer { if let f = ftsStmt { sqlite3_finalize(f) } }

        for s in structures {
            sqlite3_reset(stmt)
            bind(stmt, 1, s.conceptID)
            bind(stmt, 2, s.meshIndex)
            bind(stmt, 3, s.nameEN)
            bind(stmt, 4, s.nameLA)
            bind(stmt, 5, s.nameIT)
            bind(stmt, 6, s.synonyms.isEmpty ? nil : s.synonyms.joined(separator: " | "))
            sqlite3_bind_int64(stmt, 7, Int64(s.system.rawValue))
            sqlite3_bind_int64(stmt, 8, Int64(s.region.rawValue))
            sqlite3_bind_int64(stmt, 9, Int64(s.laterality.rawValue))
            bind(stmt, 10, s.descriptionText)
            bind(stmt, 11, s.function)
            bind(stmt, 12, s.origin)
            bind(stmt, 13, s.insertion)
            bind(stmt, 14, s.innervation)
            bind(stmt, 15, s.bloodSupply)
            bind(stmt, 16, s.clinicalNotes)
            bind(stmt, 17, s.contentSource.rawValue)
            bind(stmt, 18, s.datasetName)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DBError.sql(String(cString: sqlite3_errmsg(handle)))
            }
            if let f = ftsStmt {
                let parts = Self.searchBodyParts(of: s)
                sqlite3_reset(f)
                bind(f, 1, s.conceptID)
                bind(f, 2, parts.filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                guard sqlite3_step(f) == SQLITE_DONE else {
                    throw DBError.sql(String(cString: sqlite3_errmsg(handle)))
                }
            }
        }
    }

    public func insert(concepts: [TaxonomyNode]) throws {
        let stmt = try prepare("""
            INSERT OR REPLACE INTO concepts(concept_id, name_en, name_it, system, mesh_descendants, has_mesh)
            VALUES (?1,?2,?3,?4,?5,?6)
            """)
        defer { sqlite3_finalize(stmt) }
        for c in concepts {
            sqlite3_reset(stmt)
            bind(stmt, 1, c.id)
            bind(stmt, 2, c.name)
            bind(stmt, 3, c.nameIT)
            sqlite3_bind_int64(stmt, 4, Int64(c.system.rawValue))
            sqlite3_bind_int64(stmt, 5, Int64(c.meshDescendants))
            sqlite3_bind_int64(stmt, 6, c.hasMesh ? 1 : 0)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DBError.sql(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    /// Copertura geometrica di ogni concetto: quali strutture (indici nel pack)
    /// ricadono sotto un nodo qualsiasi dei due alberi. Ricavata dagli element
    /// file del dataset, non dalla gerarchia: funziona anche quando un concetto
    /// non è antenato diretto delle strutture che contiene.
    public func insertConceptMeshes(_ pairs: [(concept: String, meshIndex: Int)]) throws {
        let stmt = try prepare("INSERT OR IGNORE INTO concept_meshes(concept_id, mesh_index) VALUES (?1,?2)")
        defer { sqlite3_finalize(stmt) }
        for p in pairs {
            sqlite3_reset(stmt)
            bind(stmt, 1, p.concept)
            sqlite3_bind_int64(stmt, 2, Int64(p.meshIndex))
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DBError.sql(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    public func insertTaxonomy(_ edges: [(parent: String, child: String, kind: String)]) throws {
        let stmt = try prepare("INSERT OR IGNORE INTO taxonomy(parent, child, kind) VALUES (?1,?2,?3)")
        defer { sqlite3_finalize(stmt) }
        for e in edges {
            sqlite3_reset(stmt)
            bind(stmt, 1, e.parent); bind(stmt, 2, e.child); bind(stmt, 3, e.kind)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DBError.sql(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    public func insert(relations: [AnatomyRelation]) throws {
        let stmt = try prepare("INSERT OR IGNORE INTO relations(src, dst, kind, source) VALUES (?1,?2,?3,?4)")
        defer { sqlite3_finalize(stmt) }
        for r in relations {
            sqlite3_reset(stmt)
            bind(stmt, 1, r.from); bind(stmt, 2, r.to)
            bind(stmt, 3, r.kind.rawValue); bind(stmt, 4, r.source.rawValue)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DBError.sql(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    public func setMeta(_ key: String, _ value: String) throws {
        let stmt = try prepare("INSERT OR REPLACE INTO meta(key, value) VALUES (?1, ?2)")
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, key); bind(stmt, 2, value)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DBError.sql(String(cString: sqlite3_errmsg(handle)))
        }
    }

    public func meta(_ key: String) -> String? {
        guard let stmt = try? prepare("SELECT value FROM meta WHERE key=?1") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, key)
        return sqlite3_step(stmt) == SQLITE_ROW ? text(stmt, 0) : nil
    }

    // MARK: - Lettura

    private func structure(from stmt: OpaquePointer) -> AnatomyStructure {
        AnatomyStructure(
            conceptID: text(stmt, 0) ?? "",
            meshIndex: int(stmt, 1),
            nameEN: text(stmt, 2) ?? "",
            nameLA: text(stmt, 3),
            nameIT: text(stmt, 4),
            synonyms: (text(stmt, 5) ?? "").components(separatedBy: " | ").filter { !$0.isEmpty },
            system: AnatomySystem(rawValue: UInt32(int(stmt, 6) ?? 0)) ?? .unclassified,
            region: BodyRegion(rawValue: UInt32(int(stmt, 7) ?? 0)) ?? .unknown,
            laterality: Laterality(rawValue: UInt32(int(stmt, 8) ?? 0)) ?? .unpaired,
            descriptionText: text(stmt, 9),
            function: text(stmt, 10),
            origin: text(stmt, 11),
            insertion: text(stmt, 12),
            innervation: text(stmt, 13),
            bloodSupply: text(stmt, 14),
            clinicalNotes: text(stmt, 15),
            contentSource: FieldSource(rawValue: text(stmt, 16) ?? "dataset") ?? .dataset,
            datasetName: text(stmt, 17) ?? ""
        )
    }

    private static let selectColumns = """
        concept_id, mesh_index, name_en, name_la, name_it, synonyms, system, region, laterality,
        description, function, origin, insertion, innervation, blood_supply, clinical,
        content_source, dataset
        """

    public func structure(conceptID: String) -> AnatomyStructure? {
        guard let stmt = try? prepare("SELECT \(Self.selectColumns) FROM structures WHERE concept_id=?1") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, conceptID)
        return sqlite3_step(stmt) == SQLITE_ROW ? structure(from: stmt) : nil
    }

    /// Indici nel pack delle strutture il cui nome inglese corrisponde a uno
    /// dei modelli indicati (sintassi LIKE di SQL).
    public func meshIndices(nameLike patterns: [String]) -> [Int] {
        guard !patterns.isEmpty else { return [] }
        let clause = patterns.map { _ in "name_en LIKE ?" }.joined(separator: " OR ")
        let sql = "SELECT mesh_index FROM structures WHERE mesh_index IS NOT NULL AND (" + clause + ")"
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in patterns.enumerated() { bind(stmt, Int32(i + 1), p) }
        var out: [Int] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(Int(sqlite3_column_int64(stmt, 0))) }
        return out
    }

    public func allStructures() -> [AnatomyStructure] {
        guard let stmt = try? prepare("SELECT \(Self.selectColumns) FROM structures ORDER BY name_en") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [AnatomyStructure] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(structure(from: stmt)) }
        return out
    }

    public struct SearchHit: Identifiable, Sendable, Hashable {
        public var id: String { conceptID }
        public var conceptID: String
        public var nameEN: String
        public var nameIT: String?
        public var system: AnatomySystem
        public var meshIndex: Int?

        public init(conceptID: String, nameEN: String, nameIT: String?, system: AnatomySystem, meshIndex: Int?) {
            self.conceptID = conceptID; self.nameEN = nameEN; self.nameIT = nameIT
            self.system = system; self.meshIndex = meshIndex
        }
    }

    /// Ricerca intelligente: FTS5 su nomi (IT/EN/latino), sinonimi, sistema,
    /// regione, funzione e ID del concetto; prefix matching su ogni termine.
    public func search(_ raw: String, limit: Int = 60) -> [SearchHit] {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        var hits: [SearchHit] = []

        if hasFTS {
            let terms = query.components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 1 }
                .map { "\"\($0)\"*" }
            if !terms.isEmpty {
                let match = terms.joined(separator: " AND ")
                // Il full-text trova i candidati (anche per sinonimi e testo
                // delle schede); l'ordine lo decide SearchRanking, lo stesso
                // del sito. Chi corrisponde solo nel testo viene dopo, nel
                // proprio ordine di pertinenza.
                let sql = """
                SELECT s.concept_id, s.name_en, s.name_it, s.system, s.mesh_index, s.name_la, s.content_source
                FROM structures_fts f JOIN structures s ON s.concept_id = f.concept_id
                WHERE structures_fts MATCH ?1
                ORDER BY bm25(structures_fts), length(s.name_en) LIMIT ?2
                """
                if let stmt = try? prepare(sql) {
                    defer { sqlite3_finalize(stmt) }
                    bind(stmt, 1, match)
                    sqlite3_bind_int64(stmt, 2, Int64(max(limit * 5, 300)))
                    let rankTerms = SearchRanking.terms(query)
                    var ranked: [(hit: SearchHit, score: Double?, order: Int)] = []
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        let system = AnatomySystem(rawValue: UInt32(int(stmt, 3) ?? 0)) ?? .unclassified
                        let hit = SearchHit(conceptID: text(stmt, 0) ?? "",
                                            nameEN: text(stmt, 1) ?? "",
                                            nameIT: text(stmt, 2),
                                            system: system,
                                            meshIndex: int(stmt, 4))
                        let names = [hit.nameIT, hit.nameEN, text(stmt, 5), hit.conceptID,
                                     system.italianName, system.englishName].compactMap { $0 }
                        let candidate = SearchRanking.Candidate(names: names, curated: text(stmt, 6) == FieldSource.curated.rawValue,
                                                                displayName: hit.nameIT ?? hit.nameEN)
                        ranked.append((hit, SearchRanking.score(candidate, terms: rankTerms), ranked.count))
                    }
                    ranked.sort { a, b in
                        switch (a.score, b.score) {
                        case let (x?, y?): return x != y ? x > y : a.order < b.order
                        case (.some, .none): return true
                        case (.none, .some): return false
                        default: return a.order < b.order
                        }
                    }
                    hits = ranked.prefix(limit).map(\.hit)
                }
            }
        }
        if hits.isEmpty {
            // Senza riscontri nel full-text si confrontano tutti i nomi con le
            // regole del sito: «muscolo deltoide» trova il deltoide attraverso
            // il nome del sistema, che il full-text non indicizza.
            hits = rankAllStructures(query, limit: limit)
        }
        if hits.isEmpty {
            let sql = """
            SELECT concept_id, name_en, name_it, system, mesh_index FROM structures
            WHERE name_en LIKE ?1 OR name_it LIKE ?1 OR name_la LIKE ?1 OR synonyms LIKE ?1 OR concept_id LIKE ?1
            ORDER BY length(name_en) LIMIT ?2
            """
            if let stmt = try? prepare(sql) {
                defer { sqlite3_finalize(stmt) }
                bind(stmt, 1, "%\(query)%")
                sqlite3_bind_int64(stmt, 2, Int64(limit))
                while sqlite3_step(stmt) == SQLITE_ROW {
                    hits.append(SearchHit(conceptID: text(stmt, 0) ?? "",
                                          nameEN: text(stmt, 1) ?? "",
                                          nameIT: text(stmt, 2),
                                          system: AnatomySystem(rawValue: UInt32(int(stmt, 3) ?? 0)) ?? .unclassified,
                                          meshIndex: int(stmt, 4)))
                }
            }
        }
        return hits
    }

    /// Tutte le strutture ordinate con SearchRanking: poche migliaia di righe,
    /// pochi millisecondi.
    private func rankAllStructures(_ query: String, limit: Int) -> [SearchHit] {
        let terms = SearchRanking.terms(query)
        guard !terms.isEmpty, let stmt = try? prepare("""
            SELECT concept_id, name_en, name_it, system, mesh_index, name_la, content_source FROM structures
            """) else { return [] }
        defer { sqlite3_finalize(stmt) }
        var ranked: [(hit: SearchHit, score: Double)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let system = AnatomySystem(rawValue: UInt32(int(stmt, 3) ?? 0)) ?? .unclassified
            let hit = SearchHit(conceptID: text(stmt, 0) ?? "", nameEN: text(stmt, 1) ?? "",
                                nameIT: text(stmt, 2), system: system, meshIndex: int(stmt, 4))
            let names = [hit.nameIT, hit.nameEN, text(stmt, 5), hit.conceptID,
                         system.italianName, system.englishName].compactMap { $0 }
            let candidate = SearchRanking.Candidate(names: names, curated: text(stmt, 6) == FieldSource.curated.rawValue,
                                                    displayName: hit.nameIT ?? hit.nameEN)
            if let score = SearchRanking.score(candidate, terms: terms) { ranked.append((hit, score)) }
        }
        return ranked.sorted { $0.score > $1.score }.prefix(limit).map(\.hit)
    }

    /// Figli di un concetto nell'albero indicato, solo rami che contengono geometria.
    public func children(of parent: String, kind: String = "isA") -> [TaxonomyNode] {
        let sql = """
        SELECT c.concept_id, c.name_en, c.name_it, c.has_mesh, c.mesh_descendants, c.system
        FROM taxonomy t JOIN concepts c ON c.concept_id = t.child
        WHERE t.parent = ?1 AND t.kind = ?2 AND (c.has_mesh = 1 OR c.mesh_descendants > 0)
        ORDER BY c.name_en
        """
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, parent); bind(stmt, 2, kind)
        var out: [TaxonomyNode] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(TaxonomyNode(id: text(stmt, 0) ?? "",
                                    name: text(stmt, 1) ?? "",
                                    nameIT: text(stmt, 2),
                                    hasMesh: (int(stmt, 3) ?? 0) == 1,
                                    meshDescendants: int(stmt, 4) ?? 0,
                                    system: AnatomySystem(rawValue: UInt32(int(stmt, 5) ?? 0)) ?? .unclassified))
        }
        return out
    }

    /// Indici nel pack di tutte le strutture coperte da un concetto.
    public func meshIndices(ofConcept concept: String) -> [Int] {
        guard let stmt = try? prepare("SELECT mesh_index FROM concept_meshes WHERE concept_id=?1") else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept)
        var out: [Int] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(Int(sqlite3_column_int64(stmt, 0))) }
        return out
    }

    /// Tendini che fanno parte di un muscolo (relazione partOf).
    public func tendons(ofMuscle concept: String) -> [String] {
        guard let stmt = try? prepare("""
            SELECT r.src FROM relations r JOIN structures s ON s.concept_id = r.src
            WHERE r.dst = ?1 AND r.kind = 'partOf' AND s.system = \(AnatomySystem.tendon.rawValue)
            """) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept)
        var out: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW { if let c = text(stmt, 0) { out.append(c) } }
        return out
    }

    /// Impronte di origine e inserzione di un muscolo: concetto dell'impronta,
    /// se è un'origine (nil quando il nome non lo dice) e osso su cui sta.
    public func footprints(ofMuscle concept: String) -> [(concept: String, isOrigin: Bool?, bone: String?)] {
        guard let stmt = try? prepare("""
            SELECT s.concept_id, s.name_it,
                   (SELECT dst FROM relations b WHERE b.src = s.concept_id AND b.kind = 'attachesTo' LIMIT 1)
            FROM relations r JOIN structures s ON s.concept_id = r.src
            WHERE r.dst = ?1 AND r.kind = 'attachmentOf'
            """) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept)
        var out: [(String, Bool?, String?)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let c = text(stmt, 0) else { continue }
            let name = (text(stmt, 1) ?? "").lowercased()
            let isOrigin: Bool? = name.hasPrefix("origine") ? true : name.hasPrefix("inserzione") ? false : nil
            out.append((c, isOrigin, text(stmt, 2)))
        }
        return out
    }

    /// Strutture coperte da un concetto, con i dati minimi per elenchi e selezione.
    public func structures(ofConcept concept: String, limit: Int = 4000) -> [SearchHit] {
        let sql = """
        SELECT s.concept_id, s.name_en, s.name_it, s.system, s.mesh_index
        FROM concept_meshes cm JOIN structures s ON s.mesh_index = cm.mesh_index
        WHERE cm.concept_id = ?1 ORDER BY s.name_en LIMIT ?2
        """
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept)
        sqlite3_bind_int64(stmt, 2, Int64(limit))
        var out: [SearchHit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(SearchHit(conceptID: text(stmt, 0) ?? "",
                                 nameEN: text(stmt, 1) ?? "",
                                 nameIT: text(stmt, 2),
                                 system: AnatomySystem(rawValue: UInt32(int(stmt, 3) ?? 0)) ?? .unclassified,
                                 meshIndex: int(stmt, 4)))
        }
        return out
    }

    /// Radici dell'albero indicato: concetti con figli e senza genitori.
    public func roots(kind: String) -> [TaxonomyNode] {
        let sql = """
        SELECT c.concept_id, c.name_en, c.name_it, c.has_mesh, c.mesh_descendants, c.system
        FROM concepts c
        WHERE EXISTS (SELECT 1 FROM taxonomy t WHERE t.parent = c.concept_id AND t.kind = ?1)
          AND NOT EXISTS (SELECT 1 FROM taxonomy t2 WHERE t2.child = c.concept_id AND t2.kind = ?1)
        ORDER BY c.mesh_descendants DESC
        """
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, kind)
        var out: [TaxonomyNode] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(TaxonomyNode(id: text(stmt, 0) ?? "", name: text(stmt, 1) ?? "",
                                    nameIT: text(stmt, 2), hasMesh: (int(stmt, 3) ?? 0) == 1,
                                    meshDescendants: int(stmt, 4) ?? 0,
                                    system: AnatomySystem(rawValue: UInt32(int(stmt, 5) ?? 0)) ?? .unclassified))
        }
        return out
    }

    public func structures(system: AnatomySystem, region: BodyRegion? = nil) -> [SearchHit] {
        var sql = """
        SELECT concept_id, name_en, name_it, system, mesh_index FROM structures
        WHERE system = ?1 AND mesh_index IS NOT NULL
        """
        if region != nil { sql += " AND region = ?2" }
        sql += " ORDER BY name_en"
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(system.rawValue))
        if let r = region { sqlite3_bind_int64(stmt, 2, Int64(r.rawValue)) }
        var out: [SearchHit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(SearchHit(conceptID: text(stmt, 0) ?? "",
                                 nameEN: text(stmt, 1) ?? "",
                                 nameIT: text(stmt, 2),
                                 system: system,
                                 meshIndex: int(stmt, 4)))
        }
        return out
    }

    public struct RelatedStructure: Identifiable, Sendable, Hashable {
        public var id: String { conceptID + kind.rawValue }
        public var conceptID: String
        public var name: String
        public var kind: AnatomyRelation.Kind
        public var source: FieldSource
        public var incoming: Bool
    }

    public func related(to concept: String) -> [RelatedStructure] {
        // Il nome si cerca anche fra i concetti, non solo fra le strutture con
        // geometria: le relazioni puntano spesso a un raggruppamento — «coscia
        // destra», «arto inferiore» — che non ha una mesh propria. Cercando
        // nelle sole strutture, quei nomi mancavano e al loro posto restava
        // l'identificativo FMA, che a chi legge non dice niente.
        let sql = """
        SELECT r.dst, COALESCE(s.name_it, s.name_en, c.name_it, c.name_en), r.kind, r.source, 0
            FROM relations r
            LEFT JOIN structures s ON s.concept_id = r.dst
            LEFT JOIN concepts c ON c.concept_id = r.dst
            WHERE r.src = ?1
        UNION ALL
        SELECT r.src, COALESCE(s.name_it, s.name_en, c.name_it, c.name_en), r.kind, r.source, 1
            FROM relations r
            LEFT JOIN structures s ON s.concept_id = r.src
            LEFT JOIN concepts c ON c.concept_id = r.src
            WHERE r.dst = ?1
        LIMIT 200
        """
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept)
        var out: [RelatedStructure] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let id = text(stmt, 0), let kindRaw = text(stmt, 2),
                  let kind = AnatomyRelation.Kind(rawValue: kindRaw) else { continue }
            out.append(RelatedStructure(conceptID: id,
                                        name: text(stmt, 1) ?? id,
                                        kind: kind,
                                        source: FieldSource(rawValue: text(stmt, 3) ?? "dataset") ?? .dataset,
                                        incoming: (int(stmt, 4) ?? 0) == 1))
        }
        return out
    }

    /// Tutte le coppie (origine, destinazione) di un tipo di relazione.
    public func relationPairs(kind: AnatomyRelation.Kind) -> [(src: String, dst: String)] {
        guard let stmt = try? prepare("SELECT src, dst FROM relations WHERE kind = ?1") else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, kind.rawValue)
        var out: [(src: String, dst: String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let s = text(stmt, 0), let d = text(stmt, 1) { out.append((s, d)) }
        }
        return out
    }

    /// Catena di appartenenza (PART-OF se disponibile, altrimenti IS-A) verso la radice.
    public func ancestry(of concept: String, kind: String = "partOf", maxDepth: Int = 12) -> [TaxonomyNode] {
        var out: [TaxonomyNode] = []
        var current = concept
        for _ in 0..<maxDepth {
            let sql = """
            SELECT c.concept_id, c.name_en, c.name_it, c.has_mesh, c.mesh_descendants, c.system
            FROM taxonomy t JOIN concepts c ON c.concept_id = t.parent
            WHERE t.child = ?1 AND t.kind = ?2 LIMIT 1
            """
            guard let stmt = try? prepare(sql) else { break }
            bind(stmt, 1, current); bind(stmt, 2, kind)
            guard sqlite3_step(stmt) == SQLITE_ROW, let pid = text(stmt, 0) else {
                sqlite3_finalize(stmt); break
            }
            out.append(TaxonomyNode(id: pid, name: text(stmt, 1) ?? "", nameIT: text(stmt, 2),
                                    hasMesh: (int(stmt, 3) ?? 0) == 1,
                                    meshDescendants: int(stmt, 4) ?? 0,
                                    system: AnatomySystem(rawValue: UInt32(int(stmt, 5) ?? 0)) ?? .unclassified))
            sqlite3_finalize(stmt)
            current = pid
        }
        return out
    }

    public func counts(bySystem: Bool = true) -> [AnatomySystem: Int] {
        var out: [AnatomySystem: Int] = [:]
        guard let stmt = try? prepare("""
            SELECT system, COUNT(*) FROM structures WHERE mesh_index IS NOT NULL GROUP BY system
            """) else { return out }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let s = AnatomySystem(rawValue: UInt32(int(stmt, 0) ?? 0)) ?? .unclassified
            out[s] = int(stmt, 1) ?? 0
        }
        return out
    }

    /// Quante strutture hanno una scheda estesa redazionale: usato per dichiarare
    /// la copertura reale in interfaccia.
    public func curatedCount() -> Int {
        guard let stmt = try? prepare("SELECT COUNT(*) FROM structures WHERE content_source='curated'") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? (int(stmt, 0) ?? 0) : 0
    }

    public func italianNameCount() -> Int {
        guard let stmt = try? prepare("SELECT COUNT(*) FROM structures WHERE name_it IS NOT NULL AND mesh_index IS NOT NULL") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? (int(stmt, 0) ?? 0) : 0
    }

    // MARK: - Contenuti dell'utente

    public func note(for concept: String) -> String? {
        guard let stmt = try? prepare("SELECT body FROM notes WHERE concept_id=?1") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept)
        return sqlite3_step(stmt) == SQLITE_ROW ? text(stmt, 0) : nil
    }

    public func setNote(_ body: String, for concept: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if let stmt = try? prepare("DELETE FROM notes WHERE concept_id=?1") {
                bind(stmt, 1, concept); sqlite3_step(stmt); sqlite3_finalize(stmt)
            }
            return
        }
        guard let stmt = try? prepare("INSERT OR REPLACE INTO notes(concept_id, body, updated_at) VALUES (?1,?2,?3)") else { return }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, concept); bind(stmt, 2, trimmed)
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    public func bookmarks() -> [String] {
        guard let stmt = try? prepare("SELECT concept_id FROM bookmarks ORDER BY created_at DESC") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(text(stmt, 0) ?? "") }
        return out
    }

    public func toggleBookmark(_ concept: String) -> Bool {
        let existing = bookmarks().contains(concept)
        if existing {
            if let stmt = try? prepare("DELETE FROM bookmarks WHERE concept_id=?1") {
                bind(stmt, 1, concept); sqlite3_step(stmt); sqlite3_finalize(stmt)
            }
            return false
        }
        if let stmt = try? prepare("INSERT OR REPLACE INTO bookmarks(concept_id, created_at) VALUES (?1,?2)") {
            bind(stmt, 1, concept)
            sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
            sqlite3_step(stmt); sqlite3_finalize(stmt)
        }
        return true
    }

    public struct SavedView: Identifiable, Sendable, Hashable {
        public var id: Int
        public var name: String
        public var payload: String
        public var createdAt: Date
    }

    public func savedViews() -> [SavedView] {
        guard let stmt = try? prepare("SELECT id, name, payload, created_at FROM saved_views ORDER BY created_at DESC") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [SavedView] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(SavedView(id: int(stmt, 0) ?? 0,
                                 name: text(stmt, 1) ?? "",
                                 payload: text(stmt, 2) ?? "",
                                 createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3))))
        }
        return out
    }

    @discardableResult
    public func saveView(name: String, payload: String) -> Int {
        guard let stmt = try? prepare("INSERT INTO saved_views(name, payload, created_at) VALUES (?1,?2,?3)") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, name); bind(stmt, 2, payload)
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        sqlite3_step(stmt)
        return Int(sqlite3_last_insert_rowid(handle))
    }

    public func deleteView(id: Int) {
        guard let stmt = try? prepare("DELETE FROM saved_views WHERE id=?1") else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(id))
        sqlite3_step(stmt)
    }
}
