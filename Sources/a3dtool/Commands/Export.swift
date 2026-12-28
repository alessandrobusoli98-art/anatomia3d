#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Esportazione per il sito: comandi di a3dtool.

/// `a3dtool export-gltf`
func runExportGltf() throws {
    guard let id = resolveDatasetID(args) else { print("Nessun dataset."); exit(1) }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let out = args.url("out") ?? URL(fileURLWithPath: "anatomia.glb")
    let lod = Int(args.flags["lod"] ?? "1") ?? 1

    var indices: [Int] = []
    var names: [Int: String] = [:]
    if let cid = args.flags["structure"] {
        indices = db.meshIndices(ofConcept: cid)
        if indices.isEmpty, let s = db.structure(conceptID: cid), let mi = s.meshIndex { indices = [mi] }
    } else if let systemName = args.flags["system"] {
        // Più sistemi separati da virgola: «arterie,vene,cuore» esporta
        // l'albero vascolare in un file solo.
        let wanted = systemName.lowercased().components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for system in AnatomySystem.allCases
        where wanted.contains(where: { system.italianName.lowercased().contains($0) }) {
            indices.append(contentsOf: db.structures(system: system).compactMap(\.meshIndex))
        }
    } else {
        indices = Array(0..<pack.structureCount)
    }
    // Con --district si tiene solo ciò che appartiene a un distretto: le
    // tavole del sito, un file per strato e per parte del corpo.
    if let did = args.flags["district"] {
        guard let choice = DistrictChoice.all.first(where: { $0.id == did }),
              let map = DistrictMap.load(dataset: id) else {
            print("Distretto sconosciuto o mappa assente: \(did)"); exit(1)
        }
        indices.removeAll { i in !choice.contains(any: map.places(of: pack.conceptID(of: i))) }
    }
    // Con --exclude si tolgono strutture per identificativo: serve a
    // comporre uno strato di presentazione, per esempio i soli muscoli
    // superficiali, senza toccare il dataset.
    if let list = args.flags["exclude"] {
        let unwanted = Set(list.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        let before = indices.count
        indices.removeAll { unwanted.contains(pack.conceptID(of: $0)) }
        print("Escluse \(before - indices.count) strutture.")
    }
    guard !indices.isEmpty else { print("Nessuna struttura da esportare."); exit(1) }
    for i in indices {
        if let s = db.structure(conceptID: pack.conceptID(of: i)) { names[i] = s.displayName }
    }

    // Con --world il file conserva la posizione reale nel corpo invece di
    // centrarsi su sé stesso: serve a sovrapporre più file nella stessa
    // scena, come fanno gli strati della pagina iniziale.
    let gltfOrigin: SIMD3<Float>? = args.bools.contains("world") ? pack.center : nil

    // Con --triangle-budget ogni struttura scende di dettaglio solo se da
    // sola supera il budget. La semplificazione lacera i muscoli sottili —
    // parete addominale, intercostali — mentre sui ventri grossi non si
    // nota: tenendo al dettaglio pieno le strutture piccole il corpo resta
    // pieno e il file non esplode.
    let gltfBudget = args.flags["triangle-budget"].flatMap(Int.init)
    let gltfFull = args.flags["full-under"].flatMap(Int.init)
    // Con --full-for si nominano le strutture da tenere al dettaglio
    // pieno comunque: i fogli che la riduzione buca ma che si vedono.
    var gltfFullFor: Set<Int> = []
    if let list = args.flags["full-for"] {
        for cid in list.components(separatedBy: ",").map({ $0.trimmingCharacters(in: .whitespaces) })
        where !cid.isEmpty {
            if let mi = db.structure(conceptID: cid)?.meshIndex { gltfFullFor.insert(mi) }
        }
        print("Al dettaglio pieno su richiesta: \(gltfFullFor.count) strutture.")
    }
    var gltfOptions = GLTFExporter.Options(lod: lod, origin: gltfOrigin,
                                           trianglesPerStructure: gltfBudget,
                                           fullDetailUnder: gltfFull,
                                           fullDetailFor: gltfFullFor)
    (gltfOptions.fiberAxes, gltfOptions.junctions) = renderExtras(pack: pack, db: db, dataset: id)
    // Gli stessi colori propri dell'app: organi del digerente, denti, occhi.
    for entry in AnatomyDetails.colors {
        for i in db.meshIndices(nameLike: [entry.pattern]) { gltfOptions.colorOverrides[i] = entry.color }
    }
    let shareAlike = db.shareAlikeConceptIDs()
    let derived = indices.filter { shareAlike.contains(pack.conceptID(of: $0)) }.count
    gltfOptions.copyright = !indices.isEmpty && derived == indices.count ? GeometryLicense.shareAlikeCopyright
        : DatasetManifest.read(from: AppPaths.manifestURL(dataset: id))?.attribution
    guard let result = GLTFExporter.export(pack: pack, structures: indices, names: names,
                                           options: gltfOptions) else {
        print("Esportazione non riuscita."); exit(1)
    }
    try result.data.write(to: out)
    print("glTF scritto: \(out.path)")
    print("  strutture \(humanCount(result.structureCount)) · triangoli \(humanCount(result.triangleCount))"
          + " · vertici \(humanCount(result.vertexCount))")
    print("  dimensione \(humanCount(result.data.count / 1024)) KB (LOD \(lod))")
}

/// `a3dtool export-web`
func runExportWeb() throws {
    guard let id = resolveDatasetID(args) else { print("Nessun dataset."); exit(1) }
    guard let outDir = args.url("out") else { usage() }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id))
    let lod = Int(args.flags["lod"] ?? "1") ?? 1
    // Origine condivisa da ogni file esportato: il centro dell'intero
    // corpo. Così la singola struttura e lo scheletro di contesto stanno
    // nello stesso sistema di riferimento e si sovrappongono correttamente.
    let bodyOrigin = pack.center
    /// Oltre questo numero di triangoli una struttura scende di dettaglio:
    /// ~55.000 triangoli sono circa 1,2 MB, il limite oltre il quale la
    /// pagina smette di aprirsi in fretta su una connessione mobile.
    let webTriangleBudget = Int(args.flags["triangle-budget"] ?? "55000") ?? 55000
    var reducedForBudget = 0
    var keptFull = 0
    let fm = FileManager.default
    let modelsDir = outDir.appendingPathComponent("models")
    let cardsDir = outDir.appendingPathComponent("data/s")
    try fm.createDirectory(at: modelsDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: cardsDir, withIntermediateDirectories: true)

    let all = db.allStructures().filter { $0.meshIndex != nil }
    let limit = Int(args.flags["limit"] ?? "0") ?? 0
    let structures = limit > 0 ? Array(all.prefix(limit)) : all

    let english = CuratedContent.loadEnglish()
    // Colore proprio (organi del digerente, capelli, occhi) e distretto
    // calcolato: la regione del nome sbaglia, il distretto no.
    var detailColors: [Int: SIMD3<Float>] = [:]
    for entry in AnatomyDetails.colors {
        for i in db.meshIndices(nameLike: [entry.pattern]) { detailColors[i] = entry.color }
    }
    let shareAlike = db.shareAlikeConceptIDs()
    let districtMap = DistrictMap.load(dataset: id)
    let webExtras = renderExtras(pack: pack, db: db, dataset: id)
    let fullIDs = FullDetailList.load(dataset: id)
    let webFullDetail = Set(db.allStructures().compactMap { fullIDs.contains($0.conceptID) ? $0.meshIndex : nil })
    var index: [[String: Any]] = []
    var written = 0
    var totalBytes = 0
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]

    for (n, s) in structures.enumerated() {
        guard let meshIndex = s.meshIndex else { continue }
        if n % 100 == 0 {
            FileHandle.standardError.write("\r  \(n)/\(structures.count) strutture…".data(using: .utf8)!)
        }
        // Modello della singola struttura, al dettaglio più fine che
        // rispetta il budget: quasi tutte le strutture stanno sotto i
        // 40 KB a pieno dettaglio, ma la cute da sola ne farebbe 4,7 MB,
        // e nessuno aspetta 4,7 MB su una pagina per guardare un muscolo.
        let record = pack.structures[meshIndex]
        var chosenLOD = lod
        // I fogli che i livelli ridotti bucano (fulldetail.json, la stessa
        // lista delle app) restano pieni anche sulla loro pagina, fino a
        // 250.000 triangoli: oltre, il file non si apre su un telefono.
        let sheetFull = webFullDetail.contains(meshIndex)
            && Int(record.lodIndexCount(record.resolvedLOD(0))) / 3 <= 250_000
        if sheetFull {
            chosenLOD = 0
        } else {
            while chosenLOD < pack.lodCount - 1,
                  Int(record.lodIndexCount(record.resolvedLOD(chosenLOD))) / 3 > webTriangleBudget {
                chosenLOD += 1
            }
        }
        if chosenLOD > lod { reducedForBudget += 1 }
        if sheetFull { keptFull += 1 }
        var webOptions = GLTFExporter.Options(lod: lod, origin: bodyOrigin,
                                              trianglesPerStructure: webTriangleBudget)
        webOptions.fiberAxes = webExtras.axes
        webOptions.junctions = webExtras.junctions
        if sheetFull { webOptions.fullDetailFor = [meshIndex] }
        webOptions.copyright = shareAlike.contains(s.conceptID) ? GeometryLicense.shareAlikeCopyright : manifest?.attribution
        if let result = GLTFExporter.export(pack: pack, structures: [meshIndex],
                                            names: [meshIndex: s.displayName],
                                            options: webOptions) {
            let url = modelsDir.appendingPathComponent("\(s.conceptID).glb")
            try result.data.write(to: url)
            totalBytes += result.data.count
            written += 1
        }
        // Scheda completa in JSON.
        let related = db.related(to: s.conceptID).prefix(14).map { r in
            ["id": r.conceptID, "name": r.name, "kind": r.kind.italianName(incoming: r.incoming)]
        }
        let ancestry = db.ancestry(of: s.conceptID, kind: "partOf").prefix(6).map { a in
            ["id": a.id, "name": a.displayName]
        }
        // Scheda inglese: contenuti redazionali propri, non tradotti a macchina.
        let en = english.entry(conceptID: s.conceptID, nameEN: s.nameEN)
        let englishCard: [String: Any] = [
            "name": s.nameEN,
            "la": s.nameLA as Any,
            "system": s.system.englishName,
            "region": s.region.englishName,
            "side": s.laterality.englishName,
            "description": en?.descriptionText as Any,
            "function": en?.function as Any,
            "origin": en?.origin as Any,
            "insertion": en?.insertion as Any,
            "innervation": en?.innervation as Any,
            "bloodSupply": en?.bloodSupply as Any,
            "clinical": en?.clinical as Any,
            "curated": en != nil,
        ]
        let card: [String: Any] = [
            "en_card": englishCard,
            "fma": s.conceptID,
            "it": s.nameIT as Any,
            "la": s.nameLA as Any,
            "en": s.nameEN,
            "synonyms": s.synonyms,
            "system": s.system.italianName,
            "systemKey": s.system.rawValue,
            "region": districtMap?.entries[s.conceptID]?.district.italianName ?? s.region.italianName,
            "side": s.laterality.italianName,
            "color": detailColors[meshIndex].map { [$0.x, $0.y, $0.z] } as Any,
            "description": s.descriptionText as Any,
            "function": s.function as Any,
            "origin": s.origin as Any,
            "insertion": s.insertion as Any,
            "innervation": s.innervation as Any,
            "bloodSupply": s.bloodSupply as Any,
            "clinical": s.clinicalNotes as Any,
            "curated": s.contentSource == .curated,
            "reconstructed": s.contentSource == .reconstructed,
            // Provenienza di ogni campo presente, come nella scheda dell'app.
            "sources": Dictionary(uniqueKeysWithValues: StructureField.allCases.compactMap { f -> (String, String)? in
                let present: Bool
                switch f {
                case .nameIT: present = s.nameIT != nil
                case .nameLA: present = s.nameLA != nil
                case .nameEN: present = true
                case .synonyms: present = !s.synonyms.isEmpty
                case .description: present = s.descriptionText != nil
                case .function: present = s.function != nil
                case .origin: present = s.origin != nil
                case .insertion: present = s.insertion != nil
                case .innervation: present = s.innervation != nil
                case .bloodSupply: present = s.bloodSupply != nil
                case .clinical: present = s.clinicalNotes != nil
                }
                return present ? (f.rawValue, s.source(of: f, recorded: db.fieldSources(of: s.conceptID)).rawValue) : nil
            }),
            "dataset": s.datasetName,
            // I modelli derivati da Z-Anatomy seguono CC BY-SA 4.0.
            "shareAlike": shareAlike.contains(s.conceptID),
            "triangles": Int(record.lodIndexCount(record.resolvedLOD(chosenLOD))) / 3,
            "sizeMM": [record.boundsMax.x - record.boundsMin.x,
                       record.boundsMax.y - record.boundsMin.y,
                       record.boundsMax.z - record.boundsMin.z],
            "related": Array(related),
            "ancestry": Array(ancestry),
        ]
        let cardData = try JSONSerialization.data(withJSONObject: card, options: [.sortedKeys])
        try cardData.write(to: cardsDir.appendingPathComponent("\(s.conceptID).json"))

        index.append([
            "fma": s.conceptID,
            "it": s.nameIT as Any,
            "en": s.nameEN,
            "la": s.nameLA as Any,
            "sys": s.system.rawValue,
            "reg": s.region.rawValue,
            "c": s.contentSource == .curated ? 1 : 0,
            "ce": en != nil ? 1 : 0,
        ])
    }
    FileHandle.standardError.write("\r".data(using: .utf8)!)

    // Contesti: scheletro e corpo a basso dettaglio, per inquadrare la struttura.
    let contextDir = outDir.appendingPathComponent("models/context")
    try fm.createDirectory(at: contextDir, withIntermediateDirectories: true)
    for (name, system) in [("scheletro", AnatomySystem.skeletal), ("cute", AnatomySystem.integument)] {
        let ids = db.structures(system: system).compactMap(\.meshIndex)
        guard !ids.isEmpty,
              // LOD 1 invece di 2: il contesto resta dietro, sfumato, ma
              // a LOD 2 il bacino si vedeva a poligoni grossi anche al 16%
              // di opacità, e quella sfaccettatura si nota. Le ossa piccole
              // — tutte le lunghe, femore compreso — restano però intere:
              // a LOD 1 la diafisi del femore scende da 3.102 a 839
              // triangoli e si piega in uno spigolo che nella discesa
              // sulla coscia appare come una fessura scura. Costa 1,3 MB.
              case var options = GLTFExporter.Options(lod: 1, origin: bodyOrigin, fullDetailUnder: 4000),
              case () = (options.copyright = manifest?.attribution),
              let r = GLTFExporter.export(pack: pack, structures: ids, options: options) else { continue }
        try r.data.write(to: contextDir.appendingPathComponent("\(name).glb"))
        totalBytes += r.data.count
    }

    let systems = AnatomySystem.allCases.compactMap { system -> [String: Any]? in
        let count = db.counts()[system] ?? 0
        guard count > 0 else { return nil }
        let c = system.baseColor
        return ["key": system.rawValue, "name": system.italianName,
                "nameEN": system.englishName, "count": count,
                "color": [c.0, c.1, c.2]]
    }
    let meta: [String: Any] = [
        "dataset": manifest?.displayName ?? "BodyParts3D 4.0",
        "license": manifest?.license ?? "CC BY 4.0",
        "attribution": manifest?.attribution ?? "",
        "sourceURL": manifest?.sourceURL ?? "",
        "structures": written,
        "lod": lod,
        "generated": ISO8601DateFormatter().string(from: Date()),
    ]
    let dataDir = outDir.appendingPathComponent("data")
    try JSONSerialization.data(withJSONObject: index, options: [])
        .write(to: dataDir.appendingPathComponent("index.json"))
    try JSONSerialization.data(withJSONObject: systems, options: [.prettyPrinted])
        .write(to: dataDir.appendingPathComponent("systems.json"))
    try JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted])
        .write(to: dataDir.appendingPathComponent("meta.json"))

    print("Esportazione web in \(outDir.path)")
    print("  modelli    \(humanCount(written)) file .glb (LOD \(lod)"
          + (reducedForBudget > 0 ? ", \(reducedForBudget) ridotte per il budget" : "")
          + (keptFull > 0 ? ", \(keptFull) fogli al dettaglio pieno" : "") + ")")
    print("  schede     \(humanCount(index.count)) file .json")
    print("  dimensione \(humanCount(totalBytes / 1_048_576)) MB di geometria")
}

/// Il pacchetto dei modelli derivati da Z-Anatomy, da offrire in download
/// libero sotto CC BY-SA 4.0: un glTF per struttura al dettaglio pieno, tutti
/// nello stesso sistema di riferimento, più l'elenco con autori e modifiche.
/// `a3dtool export-open-models`
func runExportOpenModels() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    guard let outDir = args.url("out") else { usage() }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let ids = db.shareAlikeConceptIDs()
    let structures = db.allStructures().filter { ids.contains($0.conceptID) }.sorted { $0.conceptID < $1.conceptID }
    let models = outDir.appendingPathComponent("models", isDirectory: true)
    try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
    let extras = renderExtras(pack: pack, db: db, dataset: id)

    /// Che cosa è stato fatto alla geometria di partenza: BY-SA chiede di dirlo.
    func change(_ s: AnatomyStructure) -> (it: String, en: String) {
        if s.conceptID.hasPrefix("TD") {
            return ("tendine separato dal muscolo di BodyParts3D lungo l'impronta di Z-Anatomy",
                    "tendon split from the BodyParts3D muscle along the Z-Anatomy attachment area")
        }
        if s.conceptID.hasPrefix("TB") {
            return ("raccordo ricostruito fino al contorno dell'impronta di Z-Anatomy",
                    "reconstructed tendon ending on the outline of the Z-Anatomy attachment area")
        }
        if s.datasetName == "z-anatomy", s.contentSource == .dataset, s.system == .attachment {
            return ("impronta riportata sulla superficie delle ossa dell'atlante",
                    "attachment area projected onto the bone surfaces of this atlas")
        }
        if s.datasetName == "z-anatomy" {
            return ("riposizionata, deformata o semplificata per lo scheletro dell'atlante; lato sinistro talvolta speculare al destro",
                    "repositioned, warped or simplified to fit this atlas; the left side is sometimes mirrored from the right")
        }
        return ("ricostruzione che usa forme o impronte di Z-Anatomy come guida",
                "reconstruction guided by Z-Anatomy shapes or attachment areas")
    }

    var rows: [[String: Any]] = []
    var bytes = 0
    for s in structures {
        guard let mesh = s.meshIndex else { continue }
        var options = GLTFExporter.Options(lod: 0, origin: pack.center)
        options.fiberAxes = extras.axes
        options.junctions = extras.junctions
        options.copyright = GeometryLicense.shareAlikeCopyright
        guard let r = GLTFExporter.export(pack: pack, structures: [mesh], names: [mesh: s.nameEN], options: options) else {
            throw Fail("\(s.conceptID): esportazione non riuscita.")
        }
        try r.data.write(to: models.appendingPathComponent("\(s.conceptID).glb"))
        bytes += r.data.count
        let c = change(s)
        rows.append(["id": s.conceptID, "en": s.nameEN, "it": s.nameIT ?? "", "la": s.nameLA ?? "",
                     "system": s.system.englishName, "side": s.laterality.englishName,
                     "triangles": r.triangleCount, "file": "models/\(s.conceptID).glb",
                     "changes_en": c.en, "changes_it": c.it])
    }
    guard rows.count == ids.count else { throw Fail("Esportate \(rows.count) strutture su \(ids.count).") }
    let center = pack.center
    let index: [String: Any] = [
        "license": GeometryLicense.shareAlikeName, "licenseURL": GeometryLicense.shareAlikeURL.absoluteString,
        "attribution": GeometryLicense.shareAlikeCopyright, "count": rows.count,
        "units": "metres, Y up, +X subject's left, +Z anterior",
        "originMM": [center.x, center.y, center.z], "structures": rows,
    ]
    try JSONSerialization.data(withJSONObject: index, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        .write(to: outDir.appendingPathComponent("index.json"))
    print("✓ \(humanCount(rows.count)) modelli sotto \(GeometryLicense.shareAlikeName), \(humanCount(bytes / 1_048_576)) MB in \(outDir.path)")
}

#endif
