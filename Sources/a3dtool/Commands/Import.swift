#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Importazione di dataset e geometrie: comandi di a3dtool.

/// `a3dtool import-bodyparts3d`
func runImportBodyparts3D() throws {
    guard let meta = args.url("metadata"), let obj = args.url("obj") else { usage() }
    let options = BodyParts3DImporter.Options(
        metadataDir: meta, objDir: obj,
        datasetID: args.flags["id"] ?? "bodyparts3d-4.0",
        generateLODs: !args.bools.contains("no-lod"),
        curatedTSV: args.url("curated"))
    let t0 = Date()
    let result = try BodyParts3DImporter(options: options).run(progress: progressPrinter())
    FileHandle.standardError.write("\n".data(using: .utf8)!)
    let m = result.manifest
    print("""
    Importazione completata in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s
      dataset      \(m.displayName)  [\(m.id)]
      licenza      \(m.license)
      strutture    \(humanCount(m.structureCount))
      triangoli    \(humanCount(m.triangleCount))
      vertici      \(humanCount(m.vertexCount))
      pack         \(result.packURL.path)
      database     \(result.databaseURL.path)
      note         \(m.notes)
    """)
    if !m.missingSystems.isEmpty {
        print("  sistemi assenti nel dataset: \(m.missingSystems.joined(separator: ", "))")
    }
    if !result.unclassified.isEmpty {
        print("  strutture non classificate: \(result.unclassified.count)")
        if let out = args.url("report") {
            try result.unclassified.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
            print("  elenco scritto in \(out.path)")
        }
    }
    Preferences.shared.lastDatasetID = m.id
}

/// `a3dtool import`
func runImport() throws {
    guard let input = args.url("input"), let id = args.flags["id"],
          let name = args.flags["name"], let license = args.flags["license"],
          let attribution = args.flags["attribution"] else {
        print("Per importare un dataset servono --input, --id, --name, --license e --attribution:")
        print("la provenienza di ogni geometria va documentata.")
        usage()
    }
    let options = GenericDatasetImporter.Options(
        input: input, datasetID: id, displayName: name, license: license,
        attribution: attribution, sourceURL: args.flags["source"] ?? "",
        unitsPerMillimeter: args.flags["units-per-mm"].flatMap { Float($0) },
        weldTolerance: args.flags["weld"].flatMap { Float($0) } ?? 0,
        generateLODs: !args.bools.contains("no-lod"))
    let result = try GenericDatasetImporter(options: options).run(progress: progressPrinter())
    FileHandle.standardError.write("\n".data(using: .utf8)!)
    print("""
    Importazione completata
      strutture \(humanCount(result.manifest.structureCount))
      triangoli \(humanCount(result.manifest.triangleCount))
      pack      \(result.packURL.path)
    """)
    Preferences.shared.lastDatasetID = id
}

/// Rigenera i livelli di dettaglio di un dataset già importato, senza
/// bisogno dei file di partenza: il livello 0 nel pack è intatto, i
/// livelli ridotti si ricalcolano da lì.
/// `a3dtool import-attachments`
func runImportAttachments() throws {
    // Aggiunge al pack le impronte di origine e inserzione dei muscoli
    // (Z-Anatomy, CC BY-SA 4.0: vedi GeometryLicense). Le strutture esistenti restano in testa e
    // nello stesso ordine: il database conserva per ognuna l'indice della
    // sua mesh, e spostarle le farebbe puntare alla geometria di un'altra.
    guard let input = args.url("input") else { throw Fail("Serve --input <file.json>.") }
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    guard let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        throw Fail("Manifest illeggibile.")
    }

    struct Attachment: Decodable {
        var conceptID: String
        var nameEN: String
        var nameIT: String?
        var sourceName: String
        var kind: String
        var laterality: Int
        var region: Int
        var hostCID: String
        var muscleCIDs: [String]
        var adherenceMM: Double
        var positions: [Float]
        var indices: [UInt32]
    }
    let incoming = try JSONDecoder().decode([Attachment].self, from: Data(contentsOf: input))
    print("Impronte da importare: \(incoming.count)")

    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
    let packVertices = pack.vertices
    let packIndices = pack.indices

    // Si riparte dalle sole strutture del dataset di base: così il comando
    // si può rieseguire senza impilare le impronte una sopra l'altra.
    let arriving = Set(incoming.map(\.conceptID))
    var keep: [Int] = []
    for i in 0..<pack.structureCount where !arriving.contains(pack.conceptID(of: i)) {
        keep.append(i)
    }
    let expected = keep.compactMap { i -> (Int, Int)? in
        guard let m = db.structure(conceptID: pack.conceptID(of: i))?.meshIndex else { return nil }
        return (m, i)
    }
    guard expected.count == keep.count else {
        throw Fail("\(keep.count - expected.count) strutture senza indice nel database: importazione annullata.")
    }
    let order = expected.sorted { $0.0 < $1.0 }.map(\.1)

    let builder = MeshPackBuilder()
    for i in order {
        let record = pack.structures[i]
        let vStart = Int(record.vertexStart), vCount = Int(record.vertexCount)
        guard vCount > 0 else { continue }
        var positions = [SIMD3<Float>](); positions.reserveCapacity(vCount)
        var normals = [SIMD3<Float>](); normals.reserveCapacity(vCount)
        for v in vStart..<(vStart + vCount) {
            positions.append(packVertices[v].position)
            normals.append(packVertices[v].normal)
        }
        var levels: [[UInt32]] = []
        for level in 0..<max(1, pack.lodCount) where level < 4 {
            let start = Int(record.lodIndexStart(level)), count = Int(record.lodIndexCount(level))
            guard count >= 3 else { continue }
            var idx = [UInt32](); idx.reserveCapacity(count)
            for k in start..<(start + count) { idx.append(packIndices[k] - UInt32(vStart)) }
            levels.append(idx)
        }
        guard !levels.isEmpty else { continue }
        let concept = pack.conceptID(of: i)
        let structure = db.structure(conceptID: concept)
        builder.add(MeshPackBuilder.Mesh(
            conceptID: concept,
            name: structure?.displayName ?? pack.name(of: i),
            system: structure?.system ?? AnatomySystem(rawValue: record.system) ?? .unclassified,
            region: structure?.region ?? BodyRegion(rawValue: record.region) ?? .unknown,
            laterality: structure?.laterality ?? Laterality(rawValue: record.laterality) ?? .unpaired,
            positions: positions, normals: normals, lodIndices: levels))
    }
    let baseCount = builder.structureCount
    guard baseCount == keep.count else {
        throw Fail("Ricostruzione incompleta: \(baseCount) strutture invece di \(keep.count).")
    }

    var rows: [AnatomyStructure] = []
    var concepts: [TaxonomyNode] = []
    var relations: [AnatomyRelation] = []
    var meshPairs: [(concept: String, meshIndex: Int)] = []
    var added = 0, worstAdherence = 0.0

    for a in incoming {
        guard a.positions.count % 3 == 0, a.indices.count >= 3 else { continue }
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(a.positions.count / 3)
        for k in stride(from: 0, to: a.positions.count, by: 3) {
            positions.append(SIMD3(a.positions[k], a.positions[k + 1], a.positions[k + 2]))
        }
        // Normali per area dalle facce: le impronte arrivano senza.
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var tri = [UInt32](); tri.reserveCapacity(a.indices.count)
        for k in stride(from: 0, to: a.indices.count - 2, by: 3) {
            let i0 = Int(a.indices[k]), i1 = Int(a.indices[k + 1]), i2 = Int(a.indices[k + 2])
            guard i0 < positions.count, i1 < positions.count, i2 < positions.count else { continue }
            let n = simd_cross(positions[i1] - positions[i0], positions[i2] - positions[i0])
            normals[i0] += n; normals[i1] += n; normals[i2] += n
            tri.append(a.indices[k]); tri.append(a.indices[k + 1]); tri.append(a.indices[k + 2])
        }
        for k in normals.indices {
            let l = simd_length(normals[k])
            normals[k] = l > 1e-6 ? normals[k] / l : SIMD3(0, 1, 0)
        }
        guard tri.count >= 3 else { continue }

        let laterality = Laterality(rawValue: UInt32(a.laterality)) ?? .unpaired
        let region = BodyRegion(rawValue: UInt32(a.region)) ?? .unknown
        let meshIndex = baseCount + added
        builder.add(MeshPackBuilder.Mesh(
            conceptID: a.conceptID, name: a.nameIT ?? a.nameEN,
            system: .attachment, region: region, laterality: laterality,
            positions: positions, normals: normals, lodIndices: [tri]))

        let hostName = db.structure(conceptID: a.hostCID)?.displayName ?? a.hostCID
        let muscles = a.muscleCIDs.compactMap { db.structure(conceptID: $0)?.displayName }
        var description = a.kind == "origin"
            ? "Area di origine sulla superficie di \(hostName)."
            : "Area di inserzione sulla superficie di \(hostName)."
        if !muscles.isEmpty {
            description += " Appartiene a \(muscles.joined(separator: ", "))."
        }
        rows.append(AnatomyStructure(
            conceptID: a.conceptID, meshIndex: meshIndex,
            nameEN: a.nameEN, nameLA: nil, nameIT: a.nameIT,
            synonyms: [a.sourceName],
            system: .attachment, region: region, laterality: laterality,
            descriptionText: description,
            function: nil, origin: nil, insertion: nil,
            innervation: nil, bloodSupply: nil,
            clinicalNotes: nil,
            contentSource: .dataset, datasetName: "z-anatomy"))
        concepts.append(TaxonomyNode(id: a.conceptID, name: a.nameEN, nameIT: a.nameIT,
                                     hasMesh: true, meshDescendants: 0, system: .attachment))
        meshPairs.append((concept: a.conceptID, meshIndex: meshIndex))
        relations.append(AnatomyRelation(from: a.conceptID, to: a.hostCID,
                                         kind: .attachesTo, source: .dataset))
        for m in a.muscleCIDs {
            relations.append(AnatomyRelation(from: a.conceptID, to: m,
                                             kind: .attachmentOf, source: .dataset))
        }
        worstAdherence = max(worstAdherence, a.adherenceMM)
        added += 1
    }
    print("  geometria pronta: \(added) impronte, aderenza massima \(String(format: "%.1f", worstAdherence)) mm")

    let destination = AppPaths.packURL(dataset: id)
    let staging = destination.deletingLastPathComponent()
        .appendingPathComponent(".geometry.attaching.a3dpack")
    try builder.write(to: staging, datasetName: manifest.displayName,
                      attribution: manifest.attribution)
    let check = try MeshPack(url: staging)
    guard check.structureCount == baseCount + added else {
        try? FileManager.default.removeItem(at: staging)
        throw Fail("Il pack ha \(check.structureCount) strutture invece di \(baseCount + added).")
    }
    _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)

    try db.transaction {
        try db.insert(structures: rows)
        try db.insert(concepts: concepts)
        try db.insertConceptMeshes(meshPairs)
        try db.insert(relations: relations)
    }
    print("✓ \(check.structureCount) strutture (\(baseCount) del dataset + \(added) impronte)")
    print("  triangoli livello 0: \(humanCount(check.triangleCount))")
}

/// Aggiunge strutture intere da una seconda fonte (i polmoni di Z-Anatomy,
/// che BodyParts3D non ha). Come per le impronte, quelle esistenti restano
/// in testa e nello stesso ordine. Ogni struttura può nominare strutture
/// del dataset contro cui misurare l'allineamento: la distanza fra le due
/// superfici si stampa prima di scrivere, e con --dry-run ci si ferma lì.
/// Sostituisce la geometria di strutture già presenti, nello stesso posto
/// del pack: gli indici delle mesh non cambiano, quindi il database resta
/// valido così com'è. Formato come import-structures (bastano conceptID,
/// positions, indices; description facoltativa aggiorna la scheda).
/// `a3dtool replace-geometry`
func runReplaceGeometry() throws {
    guard let input = args.url("input") else { throw Fail("Serve --input <file.json>.") }
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    guard let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        throw Fail("Manifest illeggibile.")
    }
    struct Replacement: Decodable {
        var conceptID: String; var positions: [Float]; var indices: [UInt32]; var description: String?
    }
    let items = try JSONDecoder().decode([Replacement].self, from: Data(contentsOf: input))
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
    var replacement: [Int: (pos: [SIMD3<Float>], idx: [UInt32])] = [:]
    for it in items {
        guard let mi = db.structure(conceptID: it.conceptID)?.meshIndex else { throw Fail("Assente: \(it.conceptID)") }
        var raw = [SIMD3<Float>]()
        for k in stride(from: 0, to: it.positions.count - 2, by: 3) {
            raw.append(SIMD3(it.positions[k], it.positions[k + 1], it.positions[k + 2]))
        }
        let w = MeshGeometry.weld(positions: raw, indices: it.indices, tolerance: 0.01)
        replacement[mi] = (w.positions, w.indices)
        print("  \(it.conceptID): \(w.positions.count) vertici, \(w.indices.count / 3) triangoli")
    }
    let packVertices = pack.vertices, packIndices = pack.indices
    let builder = MeshPackBuilder()
    for i in 0..<pack.structureCount {
        let record = pack.structures[i]
        let concept = pack.conceptID(of: i)
        let st = db.structure(conceptID: concept)
        var positions = [SIMD3<Float>](), normals = [SIMD3<Float>](), levels: [[UInt32]] = []
        if let r = replacement[i] {
            positions = r.pos
            normals = MeshGeometry.computeNormals(positions: r.pos, indices: r.idx)
            let lo = r.pos.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
            let hi = r.pos.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
            levels = MeshGeometry.buildLODs(positions: r.pos, indices: r.idx, diagonal: simd_length(hi - lo))
        } else {
            let vStart = Int(record.vertexStart), vCount = Int(record.vertexCount)
            for v in vStart..<(vStart + vCount) {
                positions.append(packVertices[v].position); normals.append(packVertices[v].normal)
            }
            for level in 0..<max(1, pack.lodCount) where level < 4 {
                let start = Int(record.lodIndexStart(level)), count = Int(record.lodIndexCount(level))
                guard count >= 3 else { continue }
                levels.append((start..<(start + count)).map { packIndices[$0] - UInt32(vStart) })
            }
        }
        builder.add(MeshPackBuilder.Mesh(
            conceptID: concept, name: st?.displayName ?? pack.name(of: i),
            system: st?.system ?? AnatomySystem(rawValue: record.system) ?? .unclassified,
            region: st?.region ?? BodyRegion(rawValue: record.region) ?? .unknown,
            laterality: st?.laterality ?? Laterality(rawValue: record.laterality) ?? .unpaired,
            positions: positions, normals: normals, lodIndices: levels))
    }
    if args.bools.contains("dry-run") { print("(prova: niente scritto)"); return }
    let destination = AppPaths.packURL(dataset: id)
    let staging = destination.deletingLastPathComponent().appendingPathComponent(".geometry.replacing.a3dpack")
    try builder.write(to: staging, datasetName: manifest.displayName, attribution: manifest.attribution)
    let check = try MeshPack(url: staging)
    guard check.structureCount == pack.structureCount,
          (0..<check.structureCount).allSatisfy({ check.conceptID(of: $0) == pack.conceptID(of: $0) }) else {
        try? FileManager.default.removeItem(at: staging)
        throw Fail("L'ordine delle strutture non corrisponde: annullato.")
    }
    _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
    for it in items {
        if let d = it.description, var st = db.structure(conceptID: it.conceptID) {
            st.descriptionText = d
            try db.insert(structures: [st])
        }
    }
    print("✓ geometria sostituita per \(items.count) strutture, indici invariati")
}

/// `a3dtool import-structures`
func runImportStructures() throws {
    guard let input = args.url("input") else { throw Fail("Serve --input <file.json>.") }
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    guard let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        throw Fail("Manifest illeggibile.")
    }
    struct Incoming: Decodable {
        var conceptID: String
        var nameEN: String
        var nameIT: String?
        var nameLA: String?
        var system: Int
        var region: Int
        var laterality: Int
        var description: String?
        var source: String
        var sourceName: String
        var checkAgainst: [String]?
        var contentSource: String?
        var relations: [[String]]?
        var positions: [Float]
        var indices: [UInt32]
    }
    let incoming = try JSONDecoder().decode([Incoming].self, from: Data(contentsOf: input))
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
    let packVertices = pack.vertices
    let packIndices = pack.indices

    // Distanze dai riferimenti: per ogni vertice in arrivo, il vertice più
    // vicino della struttura di riferimento (griglia da 10 mm).
    func referencePoints(_ cid: String) -> [SIMD3<Float>] {
        db.meshIndices(ofConcept: cid).flatMap { mi -> [SIMD3<Float>] in
            let r = pack.structures[mi]
            return (Int(r.vertexStart)..<Int(r.vertexStart + r.vertexCount)).map { packVertices[$0].position }
        }
    }
    func distances(_ pts: [SIMD3<Float>], to ref: [SIMD3<Float>]) -> [Float] {
        let cell: Float = 10
        var grid: [SIMD3<Int32>: [SIMD3<Float>]] = [:]
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> {
            SIMD3(Int32((p.x / cell).rounded(.down)), Int32((p.y / cell).rounded(.down)), Int32((p.z / cell).rounded(.down)))
        }
        for r in ref { grid[key(r), default: []].append(r) }
        return pts.map { p in
            let k = key(p)
            for ring in 0...20 {
                var best = Float.greatestFiniteMagnitude
                for dx in -ring...ring { for dy in -ring...ring { for dz in -ring...ring
                where Swift.max(abs(dx), abs(dy), abs(dz)) == ring {
                    for r in grid[k &+ SIMD3(Int32(dx), Int32(dy), Int32(dz))] ?? [] {
                        best = Swift.min(best, simd_distance(r, p))
                    }
                }}}
                if best < .greatestFiniteMagnitude { return best }
            }
            return .greatestFiniteMagnitude
        }
    }

    struct Prepared { var item: Incoming; var positions: [SIMD3<Float>]; var indices: [UInt32] }
    var prepared: [Prepared] = []
    for a in incoming {
        var raw = [SIMD3<Float>](); raw.reserveCapacity(a.positions.count / 3)
        for k in stride(from: 0, to: a.positions.count - 2, by: 3) {
            raw.append(SIMD3(a.positions[k], a.positions[k + 1], a.positions[k + 2]))
        }
        let welded = MeshGeometry.weld(positions: raw, indices: a.indices, tolerance: 0.01)
        prepared.append(Prepared(item: a, positions: welded.positions, indices: welded.indices))
        var line = "  \(a.sourceName): \(welded.positions.count) vertici, \(welded.indices.count / 3) triangoli"
        for ref in a.checkAgainst ?? [] {
            let pts = referencePoints(ref)
            guard !pts.isEmpty else { line += " · riferimento \(ref) assente"; continue }
            let d = distances(welded.positions, to: pts).sorted()
            let name = db.structure(conceptID: ref)?.nameEN ?? ref
            line += String(format: " · da %@: mediana %.1f mm, 10%% più vicino %.1f mm",
                           name, d[d.count / 2], d[d.count / 10])
        }
        print(line)
    }
    if args.bools.contains("dry-run") { print("(prova: niente scritto)"); return }

    let arriving = Set(incoming.map(\.conceptID))
    var keep: [Int] = []
    for i in 0..<pack.structureCount where !arriving.contains(pack.conceptID(of: i)) { keep.append(i) }
    let order = keep.compactMap { i -> (Int, Int)? in
        guard let m = db.structure(conceptID: pack.conceptID(of: i))?.meshIndex else { return nil }
        return (m, i)
    }.sorted { $0.0 < $1.0 }.map(\.1)
    guard order.count == keep.count else { throw Fail("Strutture senza indice nel database: annullato.") }

    let builder = MeshPackBuilder()
    for i in order {
        let record = pack.structures[i]
        let vStart = Int(record.vertexStart), vCount = Int(record.vertexCount)
        var positions = [SIMD3<Float>](), normals = [SIMD3<Float>]()
        positions.reserveCapacity(vCount); normals.reserveCapacity(vCount)
        for v in vStart..<(vStart + vCount) {
            positions.append(packVertices[v].position); normals.append(packVertices[v].normal)
        }
        var levels: [[UInt32]] = []
        for level in 0..<max(1, pack.lodCount) where level < 4 {
            let start = Int(record.lodIndexStart(level)), count = Int(record.lodIndexCount(level))
            guard count >= 3 else { continue }
            levels.append((start..<(start + count)).map { packIndices[$0] - UInt32(vStart) })
        }
        let concept = pack.conceptID(of: i)
        let st = db.structure(conceptID: concept)
        builder.add(MeshPackBuilder.Mesh(
            conceptID: concept, name: st?.displayName ?? pack.name(of: i),
            system: st?.system ?? AnatomySystem(rawValue: record.system) ?? .unclassified,
            region: st?.region ?? BodyRegion(rawValue: record.region) ?? .unknown,
            laterality: st?.laterality ?? Laterality(rawValue: record.laterality) ?? .unpaired,
            positions: positions, normals: normals, lodIndices: levels))
    }
    let baseCount = builder.structureCount
    guard baseCount == keep.count else { throw Fail("Ricostruzione incompleta.") }

    var rows: [AnatomyStructure] = [], concepts: [TaxonomyNode] = []
    var meshPairs: [(concept: String, meshIndex: Int)] = []
    var newRelations: [AnatomyRelation] = []
    for (n, p) in prepared.enumerated() {
        let a = p.item
        let system = AnatomySystem(rawValue: UInt32(a.system)) ?? .unclassified
        let region = BodyRegion(rawValue: UInt32(a.region)) ?? .unknown
        let laterality = Laterality(rawValue: UInt32(a.laterality)) ?? .unpaired
        let normals = MeshGeometry.computeNormals(positions: p.positions, indices: p.indices)
        let lo = p.positions.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
        let hi = p.positions.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
        let levels = MeshGeometry.buildLODs(positions: p.positions, indices: p.indices,
                                            diagonal: simd_length(hi - lo))
        builder.add(MeshPackBuilder.Mesh(
            conceptID: a.conceptID, name: a.nameIT ?? a.nameEN, system: system, region: region,
            laterality: laterality, positions: p.positions, normals: normals, lodIndices: levels))
        rows.append(AnatomyStructure(
            conceptID: a.conceptID, meshIndex: baseCount + n,
            nameEN: a.nameEN, nameLA: a.nameLA, nameIT: a.nameIT, synonyms: [a.sourceName],
            system: system, region: region, laterality: laterality,
            descriptionText: a.description, function: nil, origin: nil, insertion: nil,
            innervation: nil, bloodSupply: nil, clinicalNotes: nil,
            contentSource: a.contentSource.flatMap { FieldSource(rawValue: $0) } ?? .dataset,
            datasetName: a.source))
        concepts.append(TaxonomyNode(id: a.conceptID, name: a.nameEN, nameIT: a.nameIT,
                                     hasMesh: true, meshDescendants: 0, system: system))
        meshPairs.append((concept: a.conceptID, meshIndex: baseCount + n))
        for r in a.relations ?? [] where r.count == 3 {
            if let kind = AnatomyRelation.Kind(rawValue: r[2]) {
                newRelations.append(AnatomyRelation(from: r[0], to: r[1], kind: kind, source: .dataset))
            }
        }
    }
    let destination = AppPaths.packURL(dataset: id)
    let staging = destination.deletingLastPathComponent().appendingPathComponent(".geometry.importing.a3dpack")
    try builder.write(to: staging, datasetName: manifest.displayName, attribution: manifest.attribution)
    let check = try MeshPack(url: staging)
    guard check.structureCount == baseCount + prepared.count else {
        try? FileManager.default.removeItem(at: staging)
        throw Fail("Il pack ha \(check.structureCount) strutture invece di \(baseCount + prepared.count).")
    }
    _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
    try db.transaction {
        try db.insert(structures: rows)
        try db.insert(concepts: concepts)
        try db.insertConceptMeshes(meshPairs)
        try db.insert(relations: newRelations)
    }
    print("✓ \(check.structureCount) strutture (\(baseCount) esistenti + \(prepared.count) nuove, \(newRelations.count) relazioni)")
}

#endif
