#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Ispezione del dataset installato: comandi di a3dtool.

/// `a3dtool list`
func runList() throws {
    let installed = DatasetManifest.installed()
    if installed.isEmpty {
        print("Nessun dataset installato in \(AppPaths.datasetsDirectory.path)")
    }
    for m in installed {
        print("\(m.id)\t\(m.displayName)\t\(humanCount(m.structureCount)) strutture\t\(m.license)")
    }
}

/// `a3dtool info`
func runInfo() throws {
    guard let id = resolveDatasetID(args), let m = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        print("Nessun dataset installato."); exit(1)
    }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    print("""
    \(m.displayName)  [\(m.id)]
      licenza        \(m.license)
      attribuzione   \(m.attribution)
      origine        \(m.sourceURL)
      importato il   \(m.importedAt.formatted(date: .abbreviated, time: .shortened))
      strutture      \(humanCount(m.structureCount))
      vertici        \(humanCount(pack.vertexCount))
      triangoli LOD0 \(humanCount(pack.indexCountForLOD(0) / 3))
      triangoli LOD1 \(humanCount(pack.indexCountForLOD(1) / 3))
      triangoli LOD2 \(humanCount(pack.indexCountForLOD(2) / 3))
      livelli LOD    \(pack.lodCount)
      pack su disco  \(humanCount(pack.byteCount / 1_048_576)) MB
      bounding box   \(pack.boundsMin) → \(pack.boundsMax) (mm)
      ricerca FTS5   \(db.hasFTS ? "attiva" : "non disponibile (ripiego su LIKE)")
      schede curate  \(humanCount(db.curatedCount()))
      nomi italiani  \(humanCount(db.italianNameCount()))
      unità          \(db.meta("units") ?? "—")
      orientamento   \(db.meta("orientation") ?? "—")
      altezza        \(db.meta("bodyHeightMM") ?? "—") mm
      concetti       \(db.meta("conceptCount") ?? "—")
    """)
    print("  strutture per sistema:")
    let counts = db.counts()
    for s in AnatomySystem.allCases.sorted(by: { (counts[$0] ?? 0) > (counts[$1] ?? 0) }) {
        if let c = counts[s], c > 0 {
            print("    \(s.italianName.padding(toLength: 28, withPad: " ", startingAt: 0)) \(humanCount(c))")
        }
    }
    if !m.missingSystems.isEmpty {
        print("  non presenti nel dataset: \(m.missingSystems.joined(separator: ", "))")
    }
}

/// `a3dtool search`
func runSearch() throws {
    guard let query = args.positional.first, let id = resolveDatasetID(args) else { usage() }
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let limit = Int(args.flags["limit"] ?? "20") ?? 20
    let hits = db.search(query, limit: limit)
    if hits.isEmpty { print("Nessun risultato per \"\(query)\".") }
    for h in hits {
        print("\(h.conceptID)\t\(h.nameIT ?? h.nameEN)\t[\(h.system.italianName)]\tmesh=\(h.meshIndex.map(String.init) ?? "—")")
    }
}

/// `a3dtool structure`
func runStructure() throws {
    guard let cid = args.positional.first, let id = resolveDatasetID(args) else { usage() }
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    guard let s = db.structure(conceptID: cid) else { print("Struttura non trovata: \(cid)"); exit(1) }
    print("""
    \(s.displayName)
      concept      \(s.conceptID)
      inglese      \(s.nameEN)
      latino       \(s.nameLA ?? "—")
      sistema      \(s.system.italianName)
      regione      \(s.region.italianName)
      lato         \(s.laterality.italianName)
      mesh index   \(s.meshIndex.map(String.init) ?? "—")
      contenuto    \(s.contentSource == .curated ? "scheda redazionale" : "solo dati del dataset")
      descrizione  \(s.descriptionText ?? "—")
      funzione     \(s.function ?? "—")
      origine      \(s.origin ?? "—")
      inserzione   \(s.insertion ?? "—")
      innervazione \(s.innervation ?? "—")
      vascolarizz. \(s.bloodSupply ?? "—")
      clinica      \(s.clinicalNotes ?? "—")
    """)
    if let mi = s.meshIndex {
        let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
        let rec = pack.structures[mi]
        print(String(format: "  centro (mm)  X %.1f  Y %.1f  Z %.1f   raggio %.1f",
                     rec.center.x, rec.center.y, rec.center.z, rec.radius))
        print("  triangoli    LOD0 \(rec.lod0Count / 3), LOD1 \(rec.lod1Count / 3), LOD2 \(rec.lod2Count / 3)")
        print("  vertici      \(rec.vertexCount)")
    }
    let rel = db.related(to: cid)
    if !rel.isEmpty {
        print("  relazioni:")
        for r in rel.prefix(12) { print("    \(r.kind.italianName(incoming: r.incoming)): \(r.name) (\(r.conceptID))") }
    }
}

/// `a3dtool verify`
func runVerify() throws {
    guard let id = resolveDatasetID(args) else { print("Nessun dataset."); exit(1) }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    var problems: [String] = []
    if pack.structureCount == 0 { problems.append("pack senza strutture") }
    // Ogni indice deve puntare dentro il range di vertici della sua struttura.
    let structures = pack.structures
    let indices = pack.indices
    for i in 0..<pack.structureCount {
        let s = structures[i]
        for level in 0..<PackFormat.maxLODs {
            let start = Int(s.lodIndexStart(level)), count = Int(s.lodIndexCount(level))
            guard count > 0 else { continue }
            if count % 3 != 0 { problems.append("struttura \(i) LOD\(level): indici non multipli di 3") }
            if start + count > pack.indexCount { problems.append("struttura \(i) LOD\(level): range oltre il buffer"); continue }
            var bad = 0
            for k in start..<(start + count) {
                let v = Int(indices[k])
                if v < Int(s.vertexStart) || v >= Int(s.vertexStart) + Int(s.vertexCount) { bad += 1 }
            }
            if bad > 0 { problems.append("struttura \(i) LOD\(level): \(bad) indici fuori range") }
        }
        // L'indice che il database conserva deve riportare alla stessa
        // struttura: se i due si disallineano ogni scheda mostra la
        // geometria di un'altra, e nessun altro controllo se ne accorge.
        let concept = pack.conceptID(of: i)
        if let record = db.structure(conceptID: concept), record.meshIndex != i {
            problems.append("\(concept): il database punta alla mesh \(record.meshIndex.map(String.init) ?? "nessuna") invece di \(i)")
        }
        if db.structure(conceptID: concept) == nil {
            problems.append("struttura \(i) (\(concept)) assente dal database")
        }
    }
    let dbCount = db.allStructures().filter { $0.meshIndex != nil }.count
    if dbCount != pack.structureCount {
        problems.append("il database dichiara \(dbCount) strutture con geometria, il pack ne contiene \(pack.structureCount)")
    }
    if problems.isEmpty {
        print("Verifica superata: \(humanCount(pack.structureCount)) strutture, \(humanCount(pack.triangleCount)) triangoli, indici e database coerenti.")
    } else {
        print("Problemi rilevati (\(problems.count)):")
        for p in problems.prefix(40) { print("  - \(p)") }
        exit(1)
    }
}

/// `a3dtool audit`
func runAudit() throws {
    guard let id = resolveDatasetID(args) else { print("Nessun dataset."); exit(1) }
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let all = db.allStructures()

    // Verifica incrociata: il termine anatomico contenuto nel nome deve
    // corrispondere al sistema assegnato. Ogni discordanza viene elencata.
    // Regole indipendenti dal classificatore, applicate in ordine di
    // specificità: la prima che corrisponde definisce il sistema atteso.
    // Confrontandole con quanto assegnato emergono gli errori reali.
    let expectations: [(name: String, pattern: String, systems: Set<AnatomySystem>)] = [
        ("muscolo papillare", #"papillary muscle"#, [.cardiac]),
        ("valvola cardiaca", #"\bvalve\b|\bcusp\b|\bleaflet\b"#, [.cardiac]),
        ("disco intervertebrale", #"intervertebral (disk|disc)"#, [.cartilage]),
        ("cartilagine", #"\bcartilage\b|meniscus|\blabrum\b"#, [.cartilage]),
        ("legamento", #"\bligament\b|retinaculum|aponeurosis|interosseous membrane"#, [.ligament]),
        ("tendine", #"\btendon\b|tendinous ring"#, [.tendon]),
        ("arteria", #"\bartery\b|\barteries\b|\barteriole\b|\baorta\b"#, [.arterial]),
        ("vena", #"\bvein\b|\bveins\b|\bvenule\b|vena cava"#, [.venous]),
        ("nervo", #"\bnerve\b|\bganglion\b"#, [.nervous]),
        ("muscolo", #"\bmuscle\b"#, [.muscular]),
        ("bronco", #"bronch"#, [.respiratory]),
        ("osso", #"\bbone\b|\bvertebra\b|\brib\b|\bskull\b|\bmandible\b|\bsternum\b|\bfemur\b|\btibia\b|\bfibula\b|\bhumerus\b|\bulna\b|\bscapula\b|\bclavicle\b|\bpatella\b|\bsacrum\b|\bcalcaneus\b|\btalus\b|\bphalanx\b"#, [.skeletal]),
    ]
    let compiled = try expectations.map {
        (name: $0.name, rx: try NSRegularExpression(pattern: $0.pattern, options: [.caseInsensitive]), systems: $0.systems)
    }
    var problems = 0
    var checked = 0
    var mismatchesByRule: [String: [AnatomyStructure]] = [:]
    for s in all where s.meshIndex != nil {
        let n = s.nameEN
        let range = NSRange(n.startIndex..., in: n)
        guard let rule = compiled.first(where: { $0.rx.firstMatch(in: n, options: [], range: range) != nil })
        else { continue }
        checked += 1
        if !rule.systems.contains(s.system) {
            mismatchesByRule[rule.name, default: []].append(s)
            problems += 1
        }
    }
    for rule in compiled {
        if let m = mismatchesByRule[rule.name] {
            print("  ✗ \(rule.name): \(m.count) discordanze")
            for x in m.prefix(args.bools.contains("full") ? 200 : 6) {
                print("      \(x.nameEN)  →  \(x.system.italianName)")
            }
        } else {
            print("  ✓ \(rule.name): nessuna discordanza")
        }
    }
    let unclassified = all.filter { $0.system == .unclassified && $0.meshIndex != nil }
    print("\n  strutture verificate per nome: \(checked)")
    print("  discordanze totali: \(problems)")
    print("  strutture senza sistema: \(unclassified.count)")
    for u in unclassified.prefix(args.bools.contains("full") ? 100 : 10) {
        print("      \(u.nameEN)")
    }
    // Lateralità: ogni struttura pari deve esistere in entrambi i lati.
    var byBase: [String: Set<Laterality>] = [:]
    for s in all where s.meshIndex != nil {
        let base = s.nameEN.replacingOccurrences(of: "right ", with: "")
            .replacingOccurrences(of: "left ", with: "")
        byBase[base, default: []].insert(s.laterality)
    }
    let unpaired = byBase.filter { $0.value.count == 1 && !$0.value.contains(.unpaired) }
    // Informativo: molte asimmetrie sono reali (polmoni, fegato, coronarie).
    print("  strutture con un solo lato presente (asimmetrie da verificare): \(unpaired.count)")
    for u in unpaired.keys.sorted().prefix(args.bools.contains("full") ? 100 : 8) { print("      \(u)") }
    if problems > 0 { exit(1) }
}

/// Vertici di una struttura nelle coordinate del pack, in JSON: servono
/// alle verifiche geometriche fatte fuori dal programma.
/// Geometria completa al dettaglio pieno: vertici, normali, triangoli.
/// Serve alle ricostruzioni che si appoggiano alle superfici dell'atlante.
/// `a3dtool dump-mesh`
func runDumpMesh() throws {
    guard let cid = args.positional.first, let id = resolveDatasetID(args) else { usage() }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    var pos: [Float] = [], nor: [Float] = [], idx: [UInt32] = []
    for mi in db.meshIndices(ofConcept: cid) {
        let r = pack.structures[mi]
        let base = UInt32(pos.count / 3)
        for v in Int(r.vertexStart)..<Int(r.vertexStart + r.vertexCount) {
            let p = pack.vertices[v].position, n = pack.vertices[v].normal
            pos += [p.x, p.y, p.z]; nor += [n.x, n.y, n.z]
        }
        let start = Int(r.lodIndexStart(0)), count = Int(r.lodIndexCount(0))
        for k in start..<(start + count) { idx.append(pack.indices[k] - r.vertexStart + base) }
    }
    let out: [String: Any] = ["positions": pos, "normals": nor, "indices": idx]
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: out))
}

/// `a3dtool dump-points`
func runDumpPoints() throws {
    guard let cid = args.positional.first, let id = resolveDatasetID(args) else { usage() }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    // Con --normals ogni punto porta anche la sua normale (sei numeri):
    // serve a sapere da che parte di una superficie sta un punto.
    let withNormals = args.bools.contains("normals")
    var pts: [[Float]] = []
    for mi in db.meshIndices(ofConcept: cid) {
        let r = pack.structures[mi]
        for v in Int(r.vertexStart)..<Int(r.vertexStart + r.vertexCount) {
            let p = pack.vertices[v].position
            if withNormals {
                let n = pack.vertices[v].normal
                pts.append([p.x, p.y, p.z, n.x, n.y, n.z])
            } else {
                pts.append([p.x, p.y, p.z])
            }
        }
    }
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: pts))
}

#endif
