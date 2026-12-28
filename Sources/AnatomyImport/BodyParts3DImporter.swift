import Foundation
import simd
import AnatomyCore

public struct ImportProgress: Sendable {
    public var fraction: Double
    public var message: String
    public init(_ fraction: Double, _ message: String) {
        self.fraction = fraction; self.message = message
    }
}

public enum ImportError: Error, LocalizedError {
    case missingMetadata(String)
    case noOBJFiles(String)
    case noStructures
    case orientationUndetermined

    public var errorDescription: String? {
        switch self {
        case .missingMetadata(let f): return "File di metadati assente: \(f)"
        case .noOBJFiles(let d):      return "Nessun file .obj trovato in \(d)"
        case .noStructures:           return "Nessuna struttura anatomica ricostruita dal dataset."
        case .orientationUndetermined: return "Orientamento del dataset non determinabile dai nomi delle strutture."
        }
    }
}

/// Importatore del dataset BodyParts3D 4.0 (Database Center for Life Science).
///
/// Il dataset distribuisce una mesh OBJ per *element file* e un albero di
/// concetti FMA: ogni concetto foglia diventa una struttura selezionabile
/// dell'app, ottenuta unendo i suoi element file.
public final class BodyParts3DImporter {

    public struct Options {
        public var metadataDir: URL
        public var objDir: URL
        public var datasetID: String
        public var weldTolerance: Float
        public var generateLODs: Bool
        public var curatedTSV: URL?

        public init(metadataDir: URL, objDir: URL, datasetID: String = "bodyparts3d-4.0",
                    weldTolerance: Float = 0.02, generateLODs: Bool = true, curatedTSV: URL? = nil) {
            self.metadataDir = metadataDir; self.objDir = objDir; self.datasetID = datasetID
            self.weldTolerance = weldTolerance; self.generateLODs = generateLODs
            self.curatedTSV = curatedTSV
        }
    }

    public static let attribution = "BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International"
    public static let sourceURL = "https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html"

    private let opt: Options
    public init(options: Options) { self.opt = options }

    // MARK: - Metadati

    private struct Metadata {
        var names: [String: String] = [:]                    // conceptID -> nome inglese
        var isaChildren: [String: [String]] = [:]
        var isaParents: [String: String] = [:]
        var partofChildren: [String: [String]] = [:]
        var partofParents: [String: String] = [:]
        var elements: [String: [String]] = [:]               // conceptID -> element file id
        var partofElements: [String: [String]] = [:]
        var partofNames: [String: String] = [:]
    }

    private func rows(_ url: URL, skipHeader: Bool = true) throws -> [[String]] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw ImportError.missingMetadata(url.lastPathComponent)
        }
        var out: [[String]] = []
        var first = true
        text.enumerateLines { line, _ in
            if first && skipHeader { first = false; return }
            first = false
            if line.isEmpty { return }
            out.append(line.components(separatedBy: "\t"))
        }
        return out
    }

    private func loadMetadata(progress: (ImportProgress) -> Void) throws -> Metadata {
        var m = Metadata()
        progress(ImportProgress(0.01, "Lettura dei metadati FMA…"))
        for r in try rows(opt.metadataDir.appendingPathComponent("isa_parts_list_e.txt")) where r.count >= 3 {
            m.names[r[0]] = r[2]
        }
        for r in try rows(opt.metadataDir.appendingPathComponent("isa_inclusion_relation_list.txt")) where r.count >= 4 {
            m.isaChildren[r[0], default: []].append(r[2])
            if m.isaParents[r[2]] == nil { m.isaParents[r[2]] = r[0] }
            if m.names[r[0]] == nil { m.names[r[0]] = r[1] }
            if m.names[r[2]] == nil { m.names[r[2]] = r[3] }
        }
        for r in try rows(opt.metadataDir.appendingPathComponent("isa_element_parts.txt")) where r.count >= 3 {
            m.elements[r[0], default: []].append(r[2])
        }
        // L'albero PART-OF è anatomicamente più utile per la navigazione e per
        // ricavare la regione corporea, ma copre meno concetti.
        let partofList = opt.metadataDir.appendingPathComponent("partof_parts_list_e.txt")
        if FileManager.default.fileExists(atPath: partofList.path) {
            for r in try rows(partofList) where r.count >= 3 { m.partofNames[r[0]] = r[2] }
        }
        let partofElem = opt.metadataDir.appendingPathComponent("partof_element_parts.txt")
        if FileManager.default.fileExists(atPath: partofElem.path) {
            for r in try rows(partofElem) where r.count >= 3 {
                m.partofElements[r[0], default: []].append(r[2])
                if m.names[r[0]] == nil { m.names[r[0]] = r[1] }
            }
        }
        let partofRel = opt.metadataDir.appendingPathComponent("partof_inclusion_relation_list.txt")
        if FileManager.default.fileExists(atPath: partofRel.path) {
            for r in try rows(partofRel) where r.count >= 4 {
                m.partofChildren[r[0], default: []].append(r[2])
                if m.partofParents[r[2]] == nil { m.partofParents[r[2]] = r[0] }
                if m.names[r[0]] == nil { m.names[r[0]] = r[1] }
                if m.names[r[2]] == nil { m.names[r[2]] = r[3] }
            }
        }
        return m
    }

    /// Concetti che rappresentano una struttura selezionabile: foglie dell'albero
    /// IS-A che possiedono geometria, più i concetti minimali che possiedono
    /// element file non coperti da nessuna foglia.
    private func structureConcepts(_ m: Metadata) -> [String] {
        var leaves = m.elements.keys.filter { (m.isaChildren[$0]?.isEmpty ?? true) }
        var covered = Set<String>()
        for c in leaves { covered.formUnion(m.elements[c] ?? []) }
        let all = Set(m.elements.values.flatMap { $0 })
        let orphans = all.subtracting(covered)
        if !orphans.isEmpty {
            // Per ogni file orfano si prende il concetto che ne possiede meno:
            // è il più specifico fra quelli che lo contengono.
            var owners: [String: [String]] = [:]
            for (c, files) in m.elements {
                for f in files where orphans.contains(f) { owners[f, default: []].append(c) }
            }
            var extra = Set<String>()
            for (_, cs) in owners {
                if let best = cs.min(by: { (m.elements[$0]?.count ?? 0) < (m.elements[$1]?.count ?? 0) }) {
                    extra.insert(best)
                }
            }
            leaves.append(contentsOf: extra.subtracting(leaves))
        }
        return leaves.sorted()
    }

    private func ancestorNames(_ concept: String, _ m: Metadata, limit: Int = 12) -> [String] {
        var out: [String] = []
        var cur = concept
        for _ in 0..<limit {
            guard let p = m.isaParents[cur] else { break }
            if let n = m.names[p] { out.append(n) }
            cur = p
        }
        if let pp = m.partofParents[concept], let n = m.names[pp] ?? m.partofNames[pp] {
            out.append(n)
        }
        return out
    }

    // MARK: - Orientamento e unità

    /// Base canonica dell'app: X = sinistra del soggetto, Y = superiore,
    /// Z = anteriore (destrorsa). Viene ricavata dai baricentri di strutture
    /// note, non assunta a priori.
    struct Orientation {
        var matrix: simd_float3x3
        var flipsWinding: Bool
        var note: String
    }

    private func detectOrientation(centroids: [String: SIMD3<Float>], names: [String: String]) -> Orientation {
        func centroid(_ name: String) -> SIMD3<Float>? {
            let target = name.lowercased()
            for (cid, n) in names where n.lowercased() == target {
                if let c = centroids[cid] { return c }
            }
            return nil
        }
        func dominantAxis(_ v: SIMD3<Float>, excluding used: Set<Int>) -> (axis: Int, sign: Float)? {
            var best = -1
            var bestVal: Float = 0
            for a in 0..<3 where !used.contains(a) {
                let m = abs(v[a])
                if m > bestVal { bestVal = m; best = a }
            }
            guard best >= 0, bestVal > 0 else { return nil }
            return (best, v[best] >= 0 ? 1 : -1)
        }

        var used = Set<Int>()
        var axes = [Int](repeating: -1, count: 3)      // canonical slot -> source axis
        var signs = [Float](repeating: 1, count: 3)
        var notes: [String] = []

        // 1. Asse latero-laterale da una coppia destra/sinistra.
        var lateral: SIMD3<Float>?
        for pair in [("left humerus", "right humerus"), ("left femur", "right femur"),
                     ("left scapula", "right scapula"), ("left lung", "right lung"),
                     ("left clavicle", "right clavicle"), ("left eyeball", "right eyeball")] {
            if let l = centroid(pair.0), let r = centroid(pair.1) {
                lateral = l - r
                notes.append("asse latero-laterale da \(pair.0) / \(pair.1)")
                break
            }
        }
        if let lat = lateral, let d = dominantAxis(lat, excluding: used) {
            axes[0] = d.axis; signs[0] = d.sign; used.insert(d.axis)
        }

        // 2. Asse cranio-caudale: struttura craniale meno struttura podalica.
        var vertical: SIMD3<Float>?
        for pair in [("skull", "right calcaneus"), ("skull", "left calcaneus"),
                     ("mandible", "right talus"), ("skull", "sacrum"),
                     ("frontal bone", "right femur")] {
            if let up = centroid(pair.0), let down = centroid(pair.1) {
                vertical = up - down
                notes.append("asse cranio-caudale da \(pair.0) / \(pair.1)")
                break
            }
        }
        if let v = vertical, let d = dominantAxis(v, excluding: used) {
            axes[1] = d.axis; signs[1] = d.sign; used.insert(d.axis)
        }

        // 3. Asse antero-posteriore: sterno meno colonna vertebrale.
        var anterior: SIMD3<Float>?
        for pair in [("sternum", "vertebral column"), ("sternum", "thoracic vertebral column"),
                     ("body of sternum", "thoracic vertebral column"), ("sternum", "sacrum"),
                     ("mandible", "occipital bone")] {
            if let front = centroid(pair.0), let back = centroid(pair.1) {
                anterior = front - back
                notes.append("asse antero-posteriore da \(pair.0) / \(pair.1)")
                break
            }
        }
        if let a = anterior, let d = dominantAxis(a, excluding: used) {
            axes[2] = d.axis; signs[2] = d.sign; used.insert(d.axis)
        }

        // Completa gli assi mancanti con quelli non ancora assegnati.
        for slot in 0..<3 where axes[slot] < 0 {
            if let free = (0..<3).first(where: { !used.contains($0) }) {
                axes[slot] = free; used.insert(free)
                notes.append("asse \(slot) assegnato per esclusione")
            }
        }

        var m = simd_float3x3(0)
        for slot in 0..<3 {
            var col = SIMD3<Float>(repeating: 0)
            col[slot] = signs[slot]
            // riga `slot` della matrice: proietta l'asse sorgente sullo slot canonico
            m[axes[slot]] = col
        }
        let det = simd_determinant(m)
        if det < 0 {
            // Mantiene la terna destrorsa invertendo l'asse antero-posteriore,
            // e segnala che il senso di avvolgimento dei triangoli va invertito.
            notes.append("terna sinistrorsa corretta invertendo l'avvolgimento")
        }
        return Orientation(matrix: m, flipsWinding: det < 0, note: notes.joined(separator: "; "))
    }

    // MARK: - Esecuzione

    public struct Result {
        public var manifest: DatasetManifest
        public var packURL: URL
        public var databaseURL: URL
        public var unclassified: [String]
        public var missingOBJ: [String]
    }

    public func run(progress: (ImportProgress) -> Void) throws -> Result {
        let m = try loadMetadata(progress: progress)

        progress(ImportProgress(0.03, "Indicizzazione dei file OBJ…"))
        var objByID: [String: URL] = [:]
        if let e = FileManager.default.enumerator(at: opt.objDir, includingPropertiesForKeys: nil) {
            for case let url as URL in e where url.pathExtension.lowercased() == "obj" {
                objByID[url.deletingPathExtension().lastPathComponent] = url
            }
        }
        guard !objByID.isEmpty else { throw ImportError.noOBJFiles(opt.objDir.path) }

        let concepts = structureConcepts(m)
        guard !concepts.isEmpty else { throw ImportError.noStructures }

        // --- Passo 1: carica tutte le mesh nello spazio del dataset.
        struct Loaded {
            var conceptID: String
            var name: String
            var positions: [SIMD3<Float>]
            var indices: [UInt32]
        }
        var loaded: [Loaded] = []
        loaded.reserveCapacity(concepts.count)
        var missingOBJ: [String] = []
        var centroids: [String: SIMD3<Float>] = [:]

        for (i, cid) in concepts.enumerated() {
            if i % 40 == 0 {
                progress(ImportProgress(0.05 + 0.45 * Double(i) / Double(concepts.count),
                                        "Lettura geometria \(i)/\(concepts.count)…"))
            }
            let files = m.elements[cid] ?? []
            var merged = RawMesh(name: m.names[cid] ?? cid)
            var anyMissing = false
            for f in files {
                guard let url = objByID[f] else { anyMissing = true; continue }
                guard let r = try? OBJLoader.load(url: url) else { anyMissing = true; continue }
                var piece = RawMesh(name: merged.name, positions: r.positions, normals: [], indices: r.allIndices)
                if piece.isEmpty { continue }
                piece.normals = []
                merged.append(piece)
            }
            if anyMissing { missingOBJ.append(cid) }
            guard !merged.isEmpty else { continue }
            let welded = MeshGeometry.weld(positions: merged.positions, indices: merged.indices,
                                           tolerance: opt.weldTolerance)
            guard welded.indices.count >= 3 else { continue }
            var sum = SIMD3<Float>(repeating: 0)
            for p in welded.positions { sum += p }
            centroids[cid] = sum / Float(welded.positions.count)
            loaded.append(Loaded(conceptID: cid, name: m.names[cid] ?? cid,
                                 positions: welded.positions, indices: welded.indices))
        }
        guard !loaded.isEmpty else { throw ImportError.noStructures }

        // --- Passo 2: orientamento e unità, ricavati dai dati.
        progress(ImportProgress(0.52, "Determinazione di orientamento e scala…"))
        let orientation = detectOrientation(centroids: centroids, names: m.names)
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for l in loaded {
            for p in l.positions {
                let q = simd_mul(orientation.matrix, p)
                lo = simd_min(lo, q); hi = simd_max(hi, q)
            }
        }
        let extent = hi - lo
        // Altezza corporea attesa ~1,5–2,0 m: da qui si deduce l'unità di misura.
        let height = extent.y
        let scaleToMM: Float
        let unitNote: String
        switch height {
        case 500...4000:  scaleToMM = 1;    unitNote = "unità del dataset interpretate come millimetri"
        case 50..<500:    scaleToMM = 10;   unitNote = "unità del dataset interpretate come centimetri"
        case 0.5..<50:    scaleToMM = 100;  unitNote = "unità del dataset interpretate come decimetri"
        default:          scaleToMM = 1000; unitNote = "unità del dataset interpretate come metri"
        }
        let centerSrc = (lo + hi) * 0.5

        // --- Passo 3: costruzione del pack.
        let builder = MeshPackBuilder()
        var structureRecords: [String: (system: AnatomySystem, region: BodyRegion, laterality: Laterality)] = [:]
        var unclassified: [String] = []

        for (i, l) in loaded.enumerated() {
            if i % 40 == 0 {
                progress(ImportProgress(0.55 + 0.3 * Double(i) / Double(loaded.count),
                                        "Costruzione geometria \(i)/\(loaded.count)…"))
            }
            var positions = [SIMD3<Float>]()
            positions.reserveCapacity(l.positions.count)
            for p in l.positions {
                positions.append((simd_mul(orientation.matrix, p) - centerSrc) * scaleToMM)
            }
            var indices = l.indices
            if orientation.flipsWinding {
                var k = 0
                while k + 2 < indices.count { indices.swapAt(k + 1, k + 2); k += 3 }
            }
            let normals = MeshGeometry.computeNormals(positions: positions, indices: indices)
            var lods: [[UInt32]] = [indices]
            if opt.generateLODs {
                var dlo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
                var dhi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
                for p in positions { dlo = simd_min(dlo, p); dhi = simd_max(dhi, p) }
                lods = MeshGeometry.buildLODs(positions: positions, indices: indices,
                                              diagonal: simd_length(dhi - dlo))
            }
            let ancestors = ancestorNames(l.conceptID, m)
            let system = AnatomyClassifier.system(name: l.name, ancestorNames: ancestors)
            let region = AnatomyClassifier.region(name: l.name, ancestorNames: ancestors)
            let lat = AnatomyClassifier.laterality(name: l.name)
            if system == .unclassified { unclassified.append("\(l.conceptID)\t\(l.name)") }
            structureRecords[l.conceptID] = (system, region, lat)
            builder.add(MeshPackBuilder.Mesh(conceptID: l.conceptID, name: l.name, system: system,
                                             region: region, laterality: lat,
                                             positions: positions, normals: normals, lodIndices: lods))
        }

        progress(ImportProgress(0.87, "Scrittura del pack geometrico…"))
        builder.sortForLocality()
        let packURL = AppPaths.packURL(dataset: opt.datasetID)
        try builder.write(to: packURL, datasetName: "BodyParts3D 4.0", attribution: Self.attribution)

        // --- Passo 4: database anatomico.
        progress(ImportProgress(0.9, "Costruzione del database anatomico…"))
        let pack = try MeshPack(url: packURL)
        let meshIndexByConcept = pack.indexByConceptID

        let dbURL = AppPaths.databaseURL(dataset: opt.datasetID)
        // SQLite chiama i file collaterali «anatomy.sqlite-wal» e «-shm»: un
        // database nuovo accanto al registro di quello vecchio si corrompe.
        for path in [dbURL.path, dbURL.path + "-wal", dbURL.path + "-shm"] {
            try? FileManager.default.removeItem(atPath: path)
        }
        let db = try AnatomyDB(url: dbURL)
        try db.createSchema()

        let curated = CuratedContent.load(url: opt.curatedTSV)

        var structures: [AnatomyStructure] = []
        for l in loaded {
            guard let rec = structureRecords[l.conceptID] else { continue }
            var s = AnatomyStructure(conceptID: l.conceptID,
                                     meshIndex: meshIndexByConcept[l.conceptID],
                                     nameEN: l.name,
                                     system: rec.system, region: rec.region, laterality: rec.laterality,
                                     datasetName: "BodyParts3D 4.0")
            if let c = curated.entry(conceptID: l.conceptID, nameEN: l.name) { c.apply(to: &s) }
            structures.append(s)
        }

        // Copertura geometrica di ogni concetto, ricavata dagli element file del
        // dataset: un nodo come "fegato" o "cuore" raggruppa così le strutture
        // che lo compongono anche quando non ne è antenato diretto nell'albero.
        var ownerOfFile: [String: String] = [:]
        for l in loaded {
            for f in m.elements[l.conceptID] ?? [] { ownerOfFile[f] = l.conceptID }
        }
        var coverage: [String: Set<Int>] = [:]
        func addCoverage(_ cid: String, _ files: [String]) {
            var set = coverage[cid] ?? Set<Int>()
            for f in files {
                if let owner = ownerOfFile[f], let mi = meshIndexByConcept[owner] { set.insert(mi) }
            }
            if !set.isEmpty { coverage[cid] = set }
        }
        for (cid, files) in m.elements { addCoverage(cid, files) }
        for (cid, files) in m.partofElements { addCoverage(cid, files) }

        var allNames = m.names
        for (k, v) in m.partofNames where allNames[k] == nil { allNames[k] = v }

        var conceptNodes: [TaxonomyNode] = []
        var conceptMeshPairs: [(concept: String, meshIndex: Int)] = []
        conceptNodes.reserveCapacity(coverage.count)
        for (cid, set) in coverage {
            let name = allNames[cid] ?? cid
            let sys = structureRecords[cid]?.system
                ?? AnatomyClassifier.system(name: name, ancestorNames: ancestorNames(cid, m))
            let lat = AnatomyClassifier.laterality(name: name)
            conceptNodes.append(TaxonomyNode(
                id: cid, name: name,
                nameIT: curated.entry(conceptID: cid, nameEN: name)?.applying(laterality: lat).nameIT,
                hasMesh: meshIndexByConcept[cid] != nil,
                meshDescendants: set.count, system: sys))
            for mi in set { conceptMeshPairs.append((cid, mi)) }
        }

        var isaEdges: [(parent: String, child: String, kind: String)] = []
        for (p, cs) in m.isaChildren {
            for c in cs where coverage[c] != nil { isaEdges.append((p, c, "isA")) }
        }
        var partofEdges: [(parent: String, child: String, kind: String)] = []
        for (p, cs) in m.partofChildren {
            for c in cs where coverage[c] != nil { partofEdges.append((p, c, "partOf")) }
        }

        var relations: [AnatomyRelation] = []
        for (p, cs) in m.partofChildren {
            for c in cs where meshIndexByConcept[c] != nil {
                relations.append(AnatomyRelation(from: c, to: p, kind: .partOf, source: .dataset))
            }
        }

        try db.transaction {
            try db.insert(structures: structures)
            try db.insert(concepts: conceptNodes)
            try db.insertTaxonomy(isaEdges)
            try db.insertTaxonomy(partofEdges)
            try db.insertConceptMeshes(conceptMeshPairs)
            try db.insert(relations: relations)
            try db.setMeta("dataset", "BodyParts3D 4.0")
            try db.setMeta("attribution", Self.attribution)
            try db.setMeta("license", "CC BY 4.0")
            try db.setMeta("sourceURL", Self.sourceURL)
            try db.setMeta("orientation", orientation.note)
            try db.setMeta("units", "millimetri; \(unitNote)")
            try db.setMeta("isaRoot", "FMA62955")
            try db.setMeta("partofRoot", "FMA20394")
            try db.setMeta("conceptCount", String(conceptNodes.count))
            try db.setMeta("bodyHeightMM", String(format: "%.1f", height * scaleToMM))
        }

        // --- Passo 5: manifest con la copertura reale.
        var systemCounts: [String: Int] = [:]
        for s in structures { systemCounts[String(s.system.rawValue), default: 0] += 1 }
        let present = Set(structures.map(\.system))
        let missing = AnatomySystem.allCases.filter { $0 != .unclassified && !present.contains($0) }
        let manifest = DatasetManifest(
            id: opt.datasetID,
            displayName: "BodyParts3D 4.0 (DBCLS)",
            version: "4.0",
            sourceURL: Self.sourceURL,
            license: "CC BY 4.0",
            attribution: Self.attribution,
            importedAt: Date(),
            structureCount: structures.count,
            triangleCount: pack.triangleCount,
            vertexCount: pack.vertexCount,
            systemCounts: systemCounts,
            missingSystems: missing.map(\.italianName),
            notes: [
                "Orientamento rilevato dai dati: \(orientation.note).",
                "Scala: \(unitNote); altezza del modello \(String(format: "%.0f", height * scaleToMM)) mm.",
                "Strutture senza sistema assegnato: \(unclassified.count).",
                missingOBJ.isEmpty ? "" : "Concetti con element file mancanti: \(missingOBJ.count).",
            ].filter { !$0.isEmpty }.joined(separator: " ")
        )
        try manifest.write(to: AppPaths.manifestURL(dataset: opt.datasetID))
        progress(ImportProgress(1.0, "Importazione completata."))

        return Result(manifest: manifest, packURL: packURL, databaseURL: dbURL,
                      unclassified: unclassified, missingOBJ: missingOBJ)
    }
}
