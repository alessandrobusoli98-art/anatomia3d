#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Dati derivati e lavorazione delle mesh: comandi di a3dtool.

/// Ammorbidisce le normali di alcune strutture senza toccare i vertici.
/// BodyParts3D è ricostruito da sezioni: sulle superfici ampie e lisce,
/// come la cute, restano i gradini fra una fetta e l'altra, e la luce li
/// mostra come righe orizzontali. Mediando la normale di ogni vertice con
/// quelle dei vicini i gradini spariscono dall'ombreggiatura, mentre la
/// forma resta esattamente quella del dataset. Si riscrive il pack sul
/// posto: cambiano solo i byte delle normali.
/// `a3dtool smooth-normals`
func runSmoothNormals() throws {
    guard let id = resolveDatasetID(args), let list = args.flags["structures"] else { usage() }
    let iterations = Int(args.flags["iterations"] ?? "4") ?? 4
    let url = AppPaths.packURL(dataset: id)
    let pack = try MeshPack(url: url)
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let handle = try FileHandle(forUpdating: url)
    defer { try? handle.close() }
    let stride = MemoryLayout<PackVertex>.stride
    let normalOffset = MemoryLayout<PackVertex>.offset(of: \PackVertex.nx)!
    for cid in list.components(separatedBy: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
        for mi in db.meshIndices(ofConcept: cid) {
            let rec = pack.structures[mi]
            let vStart = Int(rec.vertexStart), vCount = Int(rec.vertexCount)
            var normals = (vStart..<(vStart + vCount)).map { pack.vertices[$0].normal }
            var neighbours = [[Int32]](repeating: [], count: vCount)
            let start = Int(rec.lodIndexStart(0)), count = Int(rec.lodIndexCount(0))
            for k in Swift.stride(from: start, to: start + count - 2, by: 3) {
                let a = Int(pack.indices[k]) - vStart, b = Int(pack.indices[k + 1]) - vStart
                let c = Int(pack.indices[k + 2]) - vStart
                neighbours[a] += [Int32(b), Int32(c)]
                neighbours[b] += [Int32(a), Int32(c)]
                neighbours[c] += [Int32(a), Int32(b)]
            }
            for _ in 0..<iterations {
                var next = normals
                for v in 0..<vCount {
                    var sum = normals[v] * 2
                    for n in neighbours[v] { sum += normals[Int(n)] }
                    let l = simd_length(sum)
                    if l > 1e-6 { next[v] = sum / l }
                }
                normals = next
            }
            var data = Data(count: vCount * stride)
            // Si riscrive il blocco intero dei vertici della struttura,
            // posizioni comprese ma invariate: una sola scrittura.
            data.withUnsafeMutableBytes { raw in
                for v in 0..<vCount {
                    var pv = pack.vertices[vStart + v]
                    pv.nx = normals[v].x; pv.ny = normals[v].y; pv.nz = normals[v].z
                    raw.storeBytes(of: pv, toByteOffset: v * stride, as: PackVertex.self)
                }
            }
            try handle.seek(toOffset: UInt64(pack.verticesByteOffset + vStart * stride))
            handle.write(data)
            print("  \(pack.name(of: mi)): \(vCount) normali, \(iterations) passaggi")
        }
    }
    _ = normalOffset
    print("✓ normali riscritte in \(url.lastPathComponent)")
}

/// `a3dtool split-tendons`
func runSplitTendons() throws {
    // Separa il tendine dal ventre nei muscoli che hanno un'impronta di
    // inserzione importata: la geometria c'è già nel dataset, quello che
    // mancava era il confine. Le strutture del dataset restano in testa e
    // nello stesso ordine, i tendini si aggiungono in coda.
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    guard let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        throw Fail("Manifest illeggibile.")
    }
    let dryRun = args.bools.contains("dry-run")
    let explain = args.bools.contains("explain")
    // Soglie del taglio, per provarle a secco prima di adottarle.
    let minMM = Float(args.flags["min-mm"] ?? "12") ?? 12
    let ratio = Float(args.flags["ratio"] ?? "0.60") ?? 0.60
    // Muscoli da lasciare interi anche se il profilo si stringe: dove il
    // taglio esce da un lato solo, o dove l'origine è carnosa.
    let excluded = Set((args.flags["exclude"] ?? "").components(separatedBy: ",")
        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
    let packVertices = pack.vertices
    let packIndices = pack.indices

    var indexOf: [String: Int] = [:]
    for i in 0..<pack.structureCount { indexOf[pack.conceptID(of: i)] = i }

    func geometry(_ i: Int) -> (TendonSplit.Mesh, [SIMD3<Float>]) {
        let rec = pack.structures[i]
        let vStart = Int(rec.vertexStart), vCount = Int(rec.vertexCount)
        var pos = [SIMD3<Float>](), nor = [SIMD3<Float>]()
        pos.reserveCapacity(vCount); nor.reserveCapacity(vCount)
        for v in vStart..<(vStart + vCount) {
            pos.append(packVertices[v].position); nor.append(packVertices[v].normal)
        }
        let start = Int(rec.lodIndexStart(0)), count = Int(rec.lodIndexCount(0))
        var idx = [UInt32](); idx.reserveCapacity(count)
        for k in start..<(start + count) { idx.append(packIndices[k] - UInt32(vStart)) }
        return (TendonSplit.Mesh(positions: pos, indices: idx), nor)
    }

    // Muscoli con almeno un'impronta collegata.
    var feetOf: [String: [String]] = [:]
    for s in db.allStructures() where s.system == .attachment {
        for r in db.related(to: s.conceptID) where r.kind == .attachmentOf && !r.incoming {
            feetOf[r.conceptID, default: []].append(s.conceptID)
        }
    }
    print("Muscoli con impronte collegate: \(feetOf.count)")

    struct Tendon {
        var conceptID: String, nameEN: String, nameIT: String?
        var muscle: String, label: String
        var mesh: TendonSplit.Mesh
        var region: BodyRegion, laterality: Laterality
        var fraction: Float, waist: Float, belly: Float
    }
    var tendons: [Tendon] = []
    var bellies: [String: TendonSplit.Mesh] = [:]

    for (muscleID, footIDs) in feetOf.sorted(by: { $0.key < $1.key }) {
        guard let mi = indexOf[muscleID], let muscle = db.structure(conceptID: muscleID),
              muscle.system == .muscular, !excluded.contains(muscleID) else { continue }
        var (mesh, _) = geometry(mi)
        guard mesh.positions.count > 32 else { continue }
        let (_, axis) = TendonSplit.principalAxis(mesh.positions)
        var ranges: [(Float, Float)] = []
        for f in footIDs {
            guard let fi = indexOf[f] else { continue }
            let rec = pack.structures[fi]
            let vStart = Int(rec.vertexStart), vCount = Int(rec.vertexCount)
            guard vCount > 0 else { continue }
            var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
            for v in vStart..<(vStart + vCount) {
                let t = simd_dot(packVertices[v].position, axis)
                lo = min(lo, t); hi = max(hi, t)
            }
            ranges.append((lo, hi))
        }
        // Le estremità già separate in una passata precedente restano
        // com'erano: il ventre accorciato avrebbe un profilo nuovo e un
        // secondo taglio nello stesso punto.
        var done: Set<String> = []
        for label in ["prossimale", "distale"]
        where indexOf["TD" + shortHash(muscleID + "|" + label)] != nil { done.insert(label) }
        var reasons: [String] = []
        let cuts = TendonSplit.cuts(positions: mesh.positions, footprints: ranges, ratio: ratio,
                                    minMM: minMM, skip: done, trace: { reasons.append($0) })
        if explain, cuts.isEmpty, done.count < 2 {
            print("  ✗ \(muscle.nameEN)")
            for r in reasons { print("      \(r)") }
        }
        guard !cuts.isEmpty else { continue }
        for cut in cuts {
            let (negative, positive) = TendonSplit.split(mesh, axis: cut.axis, offset: cut.offset)
            let tendon = cut.positiveSide ? positive : negative
            let belly = cut.positiveSide ? negative : positive
            guard tendon.triangleCount >= 24, belly.triangleCount >= 64 else { continue }
            mesh = belly
            let suffix = cut.label == "distale" ? "distal" : "proximal"
            tendons.append(Tendon(
                conceptID: "TD" + shortHash(muscleID + "|" + cut.label),
                nameEN: "\(suffix) tendon of \(muscle.nameEN)",
                nameIT: muscle.nameIT.map { "tendine \(cut.label) di \($0)" },
                muscle: muscleID, label: cut.label, mesh: tendon,
                region: muscle.region, laterality: muscle.laterality,
                fraction: cut.fraction, waist: cut.waistRadius, belly: cut.bellyRadius))
        }
        bellies[muscleID] = mesh
    }
    print("  tendini individuati: \(tendons.count) su \(bellies.count) muscoli")
    if dryRun {
        for t in tendons.sorted(by: { $0.fraction > $1.fraction }).prefix(explain ? 500 : 20) {
            let label = (t.nameIT ?? t.nameEN).padding(toLength: 46, withPad: " ", startingAt: 0)
            print("   \(label) \(t.label.padding(toLength: 11, withPad: " ", startingAt: 0))"
                  + String(format: "%3.0f%%  raggio %.1f/%.1f", t.fraction * 100, t.waist, t.belly))
        }
        return
    }

    let arriving = Set(tendons.map(\.conceptID))
    var keep: [Int] = []
    for i in 0..<pack.structureCount where !arriving.contains(pack.conceptID(of: i)) { keep.append(i) }
    let expected = keep.compactMap { i -> (Int, Int)? in
        guard let m = db.structure(conceptID: pack.conceptID(of: i))?.meshIndex else { return nil }
        return (m, i)
    }
    guard expected.count == keep.count else {
        throw Fail("\(keep.count - expected.count) strutture senza indice nel database: operazione annullata.")
    }
    let order = expected.sorted { $0.0 < $1.0 }.map(\.1)

    let builder = MeshPackBuilder()
    for i in order {
        let concept = pack.conceptID(of: i)
        let structure = db.structure(conceptID: concept)
        let system = structure?.system ?? AnatomySystem(rawValue: pack.structures[i].system) ?? .unclassified
        let region = structure?.region ?? BodyRegion(rawValue: pack.structures[i].region) ?? .unknown
        let laterality = structure?.laterality ?? Laterality(rawValue: pack.structures[i].laterality) ?? .unpaired
        let name = structure?.displayName ?? pack.name(of: i)
        if let belly = bellies[concept] {
            let diagonal = simd_length(pack.structures[i].boundsMax - pack.structures[i].boundsMin)
            let levels = MeshGeometry.buildLODs(positions: belly.positions,
                                                indices: belly.indices, diagonal: diagonal)
            builder.add(MeshPackBuilder.Mesh(
                conceptID: concept, name: name, system: system, region: region,
                laterality: laterality, positions: belly.positions,
                normals: TendonSplit.normals(belly), lodIndices: levels))
        } else {
            let (mesh, nor) = geometry(i)
            var levels: [[UInt32]] = []
            for level in 0..<max(1, pack.lodCount) where level < 4 {
                let rec = pack.structures[i]
                let start = Int(rec.lodIndexStart(level)), count = Int(rec.lodIndexCount(level))
                guard count >= 3 else { continue }
                var idx = [UInt32](); idx.reserveCapacity(count)
                for k in start..<(start + count) { idx.append(packIndices[k] - UInt32(rec.vertexStart)) }
                levels.append(idx)
            }
            guard !levels.isEmpty else { continue }
            builder.add(MeshPackBuilder.Mesh(
                conceptID: concept, name: name, system: system, region: region,
                laterality: laterality, positions: mesh.positions,
                normals: nor, lodIndices: levels))
        }
    }
    let baseCount = builder.structureCount

    var rows: [AnatomyStructure] = []
    var concepts: [TaxonomyNode] = []
    var relations: [AnatomyRelation] = []
    var meshPairs: [(concept: String, meshIndex: Int)] = []
    for (n, t) in tendons.enumerated() {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for p in t.mesh.positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let levels = MeshGeometry.buildLODs(positions: t.mesh.positions,
                                            indices: t.mesh.indices,
                                            diagonal: simd_length(hi - lo))
        builder.add(MeshPackBuilder.Mesh(
            conceptID: t.conceptID, name: t.nameIT ?? t.nameEN, system: .tendon,
            region: t.region, laterality: t.laterality,
            positions: t.mesh.positions, normals: TendonSplit.normals(t.mesh),
            lodIndices: levels))
        let muscleName = db.structure(conceptID: t.muscle)?.displayName ?? t.muscle
        rows.append(AnatomyStructure(
            conceptID: t.conceptID, meshIndex: baseCount + n,
            nameEN: t.nameEN, nameLA: nil, nameIT: t.nameIT, synonyms: [],
            system: .tendon, region: t.region, laterality: t.laterality,
            descriptionText: "Porzione tendinea \(t.label) di \(muscleName): "
                + "la parte della mesh del dataset che oltrepassa l'impronta di inserzione. "
                + "Il confine con il ventre segue la strozzatura della sezione "
                + String(format: "(%.0f mm di raggio contro %.0f del ventre).", t.waist, t.belly),
            contentSource: .dataset, datasetName: "bodyparts3d-4.0"))
        concepts.append(TaxonomyNode(id: t.conceptID, name: t.nameEN, nameIT: t.nameIT,
                                     hasMesh: true, meshDescendants: 0, system: .tendon))
        meshPairs.append((concept: t.conceptID, meshIndex: baseCount + n))
        relations.append(AnatomyRelation(from: t.conceptID, to: t.muscle,
                                         kind: .partOf, source: .dataset))
    }

    let destination = AppPaths.packURL(dataset: id)
    let staging = destination.deletingLastPathComponent()
        .appendingPathComponent(".geometry.splitting.a3dpack")
    try builder.write(to: staging, datasetName: manifest.displayName,
                      attribution: manifest.attribution)
    let check = try MeshPack(url: staging)
    guard check.structureCount == baseCount + tendons.count else {
        try? FileManager.default.removeItem(at: staging)
        throw Fail("Il pack ha \(check.structureCount) strutture invece di \(baseCount + tendons.count).")
    }
    _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
    try db.transaction {
        try db.insert(structures: rows)
        try db.insert(concepts: concepts)
        try db.insertConceptMeshes(meshPairs)
        try db.insert(relations: relations)
    }
    print("✓ \(check.structureCount) strutture (\(baseCount) + \(tendons.count) tendini)")
    print("  triangoli livello 0: \(humanCount(check.triangleCount))")
}

/// Distretto e lato di ogni struttura, calcolati dalla geometria: le ossa
/// fanno da riferimento con il loro nome, tutto il resto prende il
/// distretto delle ossa più vicine. Il risultato va in districts.json,
/// che le app e il sito leggono per isolare testa, collo, tronco e arti.
/// `a3dtool districts`
func runDistricts() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let all = db.allStructures().filter { $0.meshIndex != nil }
    let verts = pack.vertices
    func points(_ mi: Int, max limit: Int) -> [SIMD3<Float>] {
        let r = pack.structures[mi]
        let start = Int(r.vertexStart), count = Int(r.vertexCount)
        guard count > 0 else { return [] }
        let stride = Swift.max(1, count / limit)
        return Swift.stride(from: start, to: start + count, by: stride).map { verts[$0].position }
    }
    func side(of l: Laterality) -> BodySide { l == .left ? .left : (l == .right ? .right : .both) }

    // Ossa di riferimento in una griglia di celle da 20 mm.
    struct Anchor { var p: SIMD3<Float>; var d: BodyDistrict; var s: BodySide; var girdle: Bool }
    var grid: [SIMD3<Int32>: [Anchor]] = [:]
    let cell: Float = 20
    func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3(Int32((p.x / cell).rounded(.down)),
                                                       Int32((p.y / cell).rounded(.down)),
                                                       Int32((p.z / cell).rounded(.down))) }
    var result: [String: DistrictMap.Entry] = [:]
    var anchors = 0
    var shoulderX: Float = 0, jugularNotch = Float.infinity
    // Anche dischi intervertebrali e cartilagini costali vanno per nome:
    // per vicinanza i dischi toracici finivano nell'addome, perché lungo
    // la colonna il diaframma (i pilastri) sale più in alto di loro.
    for s in all where s.system == .cartilage || s.system == .joint {
        guard let d = BodyDistrict.bone(named: s.nameEN), s.meshIndex != nil else { continue }
        result[s.conceptID] = .init(district: d, side: d.isLimb ? side(of: s.laterality) : .both)
    }
    for s in all where s.system == .skeletal {
        guard let d = BodyDistrict.bone(named: s.nameEN), let mi = s.meshIndex else { continue }
        result[s.conceptID] = .init(district: d, side: d.isLimb ? side(of: s.laterality) : .both)
        let girdle = s.nameEN.hasSuffix("clavicle") || s.nameEN.hasSuffix("scapula")
        if s.nameEN.hasSuffix("clavicle") {
            let r = pack.structures[mi]
            shoulderX = Swift.max(shoulderX, abs(r.boundsMin.x), abs(r.boundsMax.x))
        }
        if s.nameEN == "manubrium" { jugularNotch = pack.structures[mi].boundsMax.y }
        for p in points(mi, max: 4000) {
            grid[key(p), default: []].append(Anchor(p: p, d: d, s: side(of: s.laterality), girdle: girdle))
            anchors += 1
        }
    }
    func nearest(_ p: SIMD3<Float>) -> Anchor? {
        let k = key(p)
        for ring in 0...8 {
            var best: Anchor?, bestD = Float.greatestFiniteMagnitude
            for dx in -ring...ring { for dy in -ring...ring { for dz in -ring...ring {
                guard Swift.max(abs(dx), abs(dy), abs(dz)) == ring else { continue }
                for a in grid[k &+ SIMD3(Int32(dx), Int32(dy), Int32(dz))] ?? [] {
                    let dd = simd_distance_squared(a.p, p)
                    if dd < bestD { bestD = dd; best = a }
                }
            }}}
            // Un punto trovato all'anello n può avere un vicino più
            // stretto all'anello n+1 solo oltre n celle: basta fermarsi qui.
            if best != nil { return best }
        }
        return nil
    }
    // Il tronco non si divide per vicinanza: le coste coprono fegato,
    // milza e metà della parete addominale. Si divide come nelle tavole,
    // con il diaframma fra torace e addome e il promontorio del sacro fra
    // addome e pelvi.
    var dome: [SIMD2<Int32>: Float] = [:]
    func column(_ p: SIMD3<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / cell).rounded(.down)),
                                                          Int32((p.z / cell).rounded(.down))) }
    if let d = all.first(where: { $0.nameEN == "diaphragm" })?.meshIndex {
        for p in points(d, max: 20000) { dome[column(p)] = Swift.max(dome[column(p)] ?? -.infinity, p.y) }
    }
    let promontory = all.first(where: { $0.nameEN == "sacrum" })?.meshIndex
        .map { pack.structures[$0].boundsMax.y }
    func trunk(_ p: SIMD3<Float>) -> BodyDistrict {
        if let y = promontory, p.y < y { return .pelvis }
        let c = column(p)
        for ring in Int32(0)...6 {
            var h: Float?
            for dx in -ring...ring { for dz in -ring...ring where Swift.max(abs(dx), abs(dz)) == ring {
                if let v = dome[c &+ SIMD2(dx, dz)] { h = Swift.max(h ?? -.infinity, v) }
            }}
            // Pochi millimetri di tolleranza: il diaframma stesso, che del
            // torace è il pavimento, resta nel torace.
            if let h { return p.y > h - 8 ? .thorax : .abdomen }
        }
        return .thorax
    }
    // Quota di ogni distretto nei punti di una mesh, con il lato prevalente:
    // serve ai distretti secondari dei muscoli che ne attraversano più d'uno.
    var shares: [Int: [BodyDistrict: (share: Float, side: BodySide)]] = [:]
    func vote(_ mi: Int) -> DistrictMap.Entry? {
        var counts: [BodyDistrict: Int] = [:], sides: [BodyDistrict: [BodySide: Int]] = [:]
        var total = 0
        for p in points(mi, max: 300) {
            guard let a = nearest(p) else { continue }
            // Sopra l'incisura giugulare, nella metà interna delle spalle,
            // comincia il collo: carotide, giugulare e platisma sono vicini
            // alla clavicola ma non sono del braccio.
            let d = a.girdle && p.y > jugularNotch && abs(p.x) < shoulderX * 0.55 ? .neck
                : (BodyDistrict.trunk.contains(a.d) ? trunk(p) : a.d)
            counts[d, default: 0] += 1
            sides[d, default: [:]][a.s, default: 0] += 1
            total += 1
        }
        guard var d = counts.max(by: { $0.value < $1.value })?.key else { return nil }
        func sideOf(_ district: BodyDistrict) -> BodySide {
            guard district.isLimb, let bySide = sides[district],
                  let top = bySide.max(by: { $0.value < $1.value }) else { return .both }
            // Una sola mesh per le due mani (le reti digitali del dataset)
            // non appartiene a un braccio solo: isolandone uno comparirebbe
            // un frammento dell'altra mano.
            let minority = bySide.filter { $0.key != top.key }.map(\.value).reduce(0, +)
            return Float(minority) > Float(top.value + minority) * 0.15 ? .both : top.key
        }
        var mine: [BodyDistrict: (share: Float, side: BodySide)] = [:]
        for (k, n) in counts { mine[k] = (Float(n) / Float(Swift.max(total, 1)), sideOf(k)) }
        shares[mi] = mine
        // Ciò che dalla testa scende nel collo (sternocleidomastoideo,
        // splenio, lunghi del capo) tocca il cranio solo con un capo:
        // è del collo se la testa non ne raccoglie una netta maggioranza.
        if d == .head, Float(counts[.head] ?? 0) < Float(total) * 0.6 { d = .neck }
        return .init(district: d, side: sideOf(d))
    }

    // 1. Tutto per vicinanza, tranne la cute: è un'unica superficie per
    //    l'intero corpo e non appartiene a nessun distretto.
    let viscera: Set<AnatomySystem> = [.cardiac, .respiratory, .digestive, .urogenital,
                                       .endocrine, .lymphatic, .sense, .nervous]
    let regionDistrict: [BodyRegion: BodyDistrict] = [.head: .head, .neck: .neck, .thorax: .thorax,
                                                      .abdomen: .abdomen, .pelvis: .pelvis]
    for s in all where result[s.conceptID] == nil && s.system != .integument {
        guard let mi = s.meshIndex else { continue }
        // I visceri tengono la regione del nome quando è una cavità: per
        // vicinanza fegato e milza cadrebbero sotto le coste, nel torace.
        if s.nameEN == "diaphragm" {
            // Separa torace e addome e fa da pavimento al primo: nelle
            // tavole si guarda con il torace.
            result[s.conceptID] = .init(district: .thorax, side: .both)
        } else if viscera.contains(s.system), let d = regionDistrict[s.region] {
            result[s.conceptID] = .init(district: d, side: .both)
        } else if let e = vote(mi) {
            result[s.conceptID] = e
        }
    }

    // 2. I muscoli che si inseriscono su un arto appartengono all'arto,
    //    come in Gray's: gran pettorale e dorsale all'arto superiore, gluteo
    //    grande all'inferiore. L'inserzione si legge dalle impronte.
    var byInsertion = 0
    for s in all where s.system == .muscular {
        var counts: [DistrictMap.Entry: Int] = [:]
        for r in db.related(to: s.conceptID) where r.kind == .attachmentOf && r.incoming {
            let label = r.name.lowercased()
            guard label.contains("insertion") || label.contains("ending") || label.contains("inserzione"),
                  let e = result[r.conceptID], e.district.isLimb else { continue }
            counts[e, default: 0] += 1
        }
        if let best = counts.max(by: { $0.value < $1.value })?.key, result[s.conceptID] != best {
            result[s.conceptID] = best
            byInsertion += 1
        }
    }
    // 3. Distretti secondari dei muscoli: ogni distretto che ne raccoglie
    //    almeno un quarto. Il gran pettorale sta nell'arto superiore per
    //    l'inserzione e anche nel torace, dove ne sta il ventre; gli
    //    erettori della colonna in torace e addome; il trapezio in collo,
    //    torace e arto superiore. Così nessuna tavola mostra un muscolo
    //    tagliato o un tendine senza il suo ventre.
    var extra: [String: [DistrictMap.Entry]] = [:]
    for s in all where s.system == .muscular {
        guard let mi = s.meshIndex, let main = result[s.conceptID], let mine = shares[mi] else { continue }
        let more = mine.filter { $0.value.share >= 0.25 && $0.key != main.district }
            .sorted { $0.value.share > $1.value.share }
            .map { DistrictMap.Entry(district: $0.key, side: $0.value.side) }
        if !more.isEmpty { extra[s.conceptID] = more }
    }
    // Simmetria: un muscolo pari compare negli stessi distretti del suo
    // omologo. Le due metà del dataset non sono speculari al millimetro e
    // i voti per vicinanza cadono a volte ai due lati della soglia: il
    // medio gluteo destro finiva anche nell'arto, il sinistro no.
    let byName = Dictionary(all.filter { $0.system == .muscular }.map { ($0.nameEN, $0.conceptID) },
                            uniquingKeysWith: { a, _ in a })
    func mirrored(_ e: DistrictMap.Entry) -> DistrictMap.Entry {
        DistrictMap.Entry(district: e.district, side: e.side == .left ? .right : (e.side == .right ? .left : .both))
    }
    var mirrorAdds: [String: [DistrictMap.Entry]] = [:]
    for s in all where s.system == .muscular {
        let n = s.nameEN
        let other: String
        if n.contains("right ") { other = n.replacingOccurrences(of: "right ", with: "left ") }
        else if n.contains("left ") { other = n.replacingOccurrences(of: "left ", with: "right ") }
        else { continue }
        guard let oc = byName[other], let mine = result[s.conceptID] else { continue }
        let have = Set([mine] + (extra[s.conceptID] ?? []))
        let theirs = ([result[oc]].compactMap { $0 } + (extra[oc] ?? [])).map(mirrored)
        let add = theirs.filter { t in !have.contains { $0.district == t.district } }
        if !add.isEmpty { mirrorAdds[s.conceptID] = add }
    }
    for (c, add) in mirrorAdds { extra[c, default: []].append(contentsOf: add) }
    print("  aggiunti per simmetria: \(mirrorAdds.count) muscoli")

    // 4. Le porzioni tendinee seguono il loro muscolo, in tutti i suoi
    //    distretti.
    for s in all where s.system == .tendon {
        if let m = db.related(to: s.conceptID).first(where: { $0.kind == .partOf && !$0.incoming }),
           let e = result[m.conceptID] {
            result[s.conceptID] = e
            extra[s.conceptID] = extra[m.conceptID]
        }
    }

    let map = DistrictMap(dataset: id, entries: result, extra: extra)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(map)
    let out = args.url("out") ?? URL(fileURLWithPath: "Sources/AnatomyCore/Resources/\(DistrictMap.fileName)")
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: out, options: .atomic)
    try writeBesideAtlas(data, named: DistrictMap.fileName, dataset: id, unless: args.url("out") != nil)
    print("Distretti: \(result.count) strutture su \(all.count) (\(anchors) punti d'osso di riferimento)")
    print("  per inserzione su un arto: \(byInsertion) muscoli")
    print("  in più di un distretto: \(extra.count) strutture")
    for d in BodyDistrict.allCases {
        let n = result.values.filter { $0.district == d }
        let l = n.filter { $0.side == .left }.count, r = n.filter { $0.side == .right }.count
        print("  \(d.italianName.padding(toLength: 16, withPad: " ", startingAt: 0)) \(n.count)"
              + (d.isLimb ? "  (sx \(l), dx \(r))" : ""))
    }
    print("✓ \(out.path)")
}

/// Strutture che i livelli ridotti bucano: fogli muscolari, aponeurosi,
/// cute. Si riconoscono dal rapporto fra la cella del primo livello ridotto
/// e lo spessore equivalente 2V/A (vedi MeshGeometry.buildLODs): da 1,8 in
/// su la superficie si lacera. Le app le tengono sempre al dettaglio pieno.
/// I vasi restano fuori: sono tubi sottili ma i loro buchi non si vedono,
/// e tenerli pieni toglierebbe gran parte della riduzione.
/// `a3dtool full-detail`
func runFullDetail() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let ratio = Float(args.flags["ratio"] ?? "1.8") ?? 1.8
    let tubes: Set<AnatomySystem> = [.arterial, .venous, .nervous]
    var ids: [String] = []
    var extra = 0, total = 0
    let verts = pack.vertices, idxs = pack.indices
    for s in db.allStructures() {
        guard let mi = s.meshIndex, !tubes.contains(s.system) else { continue }
        let rec = pack.structures[mi]
        guard rec.lodIndexCount(1) < rec.lodIndexCount(0) else { continue }
        let vStart = Int(rec.vertexStart), vCount = Int(rec.vertexCount)
        var positions = [SIMD3<Float>](); positions.reserveCapacity(vCount)
        for v in vStart..<(vStart + vCount) { positions.append(verts[v].position) }
        let start = Int(rec.lodIndexStart(0)), count = Int(rec.lodIndexCount(0))
        var lod0 = [UInt32](); lod0.reserveCapacity(count)
        for k in start..<(start + count) { lod0.append(idxs[k] - UInt32(vStart)) }
        let thickness = MeshGeometry.equivalentThickness(positions: positions, indices: lod0)
        let cell = simd_length(rec.boundsMax - rec.boundsMin) / 42
        total += Int(rec.lodIndexCount(1)) / 3
        guard thickness > 0, cell / thickness >= ratio else { continue }
        ids.append(s.conceptID)
        extra += Int(rec.lodIndexCount(0) - rec.lodIndexCount(1)) / 3
    }
    ids.sort()
    let fdOut = args.url("out") ?? URL(fileURLWithPath: "Sources/AnatomyCore/Resources/fulldetail.json")
    let payload: [String: Any] = ["dataset": id, "ratio": ratio, "ids": ids]
    let fdData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    try fdData.write(to: fdOut, options: .atomic)
    try writeBesideAtlas(fdData, named: "fulldetail.json", dataset: id, unless: args.url("out") != nil)
    print("Al dettaglio pieno: \(ids.count) strutture, +\(humanCount(extra)) triangoli rispetto al livello 1 (\(humanCount(total)) in tutto)")
    print("✓ \(fdOut.path)")
}

/// Piano di ogni giunzione muscolo-tendinea, ricavato dai vertici che il
/// tendine e il suo ventre hanno in comune: il taglio li ha messi esattamente
/// sul piano, da entrambi i lati. Serve allo shader per sfumare il confine,
/// che in natura è una zona di qualche millimetro e non una linea.
/// `a3dtool junctions`
func runJunctions() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let verts = pack.vertices, idxs = pack.indices
    func mesh(_ cid: String) -> TendonBridge.Mesh? {
        guard let mi = db.structure(conceptID: cid)?.meshIndex else { return nil }
        let r = pack.structures[mi]
        let vStart = Int(r.vertexStart), vCount = Int(r.vertexCount)
        let start = Int(r.lodIndexStart(0)), count = Int(r.lodIndexCount(0))
        return TendonBridge.Mesh(positions: (vStart..<(vStart + vCount)).map { verts[$0].position },
                                 indices: (start..<(start + count)).map { idxs[$0] - UInt32(vStart) })
    }
    var entries: [String: [[Float]]] = [:]
    var done = 0, failed: [String] = []
    // Contatto = vertici del tendine a meno di 1,5 mm dalla superficie del
    // ventre: vale per le porzioni tagliate (distanza zero), per i raccordi
    // ricostruiti (la prima corona sta sul contorno del ventre) e per il
    // tendine calcaneale, che il dataset ha come struttura a sé.
    for t in db.allStructures() where t.system == .tendon && t.meshIndex != nil {
        let muscles = db.related(to: t.conceptID).filter { $0.kind == .partOf && !$0.incoming }.map(\.conceptID)
        guard !muscles.isEmpty, let tm = mesh(t.conceptID) else { continue }
        let tc = tm.positions.reduce(SIMD3<Float>.zero, +) / Float(max(tm.positions.count, 1))
        for muscle in muscles {
            guard let mm = mesh(muscle) else { continue }
            let grid = TendonBridge.TriangleGrid(mm)
            let shared = tm.positions.filter { grid.distance($0, limit: 1.5) != nil }
            guard shared.count >= 3 else { failed.append("\(t.nameEN) ↔ \(muscle)"); continue }
            let c = shared.reduce(SIMD3<Float>.zero, +) / Float(shared.count)
            let (_, _, e3) = TendonBridge.eigenvectors(TendonBridge.covariance(shared, center: c))
            var n = e3
            if simd_dot(tc - c, n) < 0 { n = -n }
            let plane: [Float] = [n.x, n.y, n.z, simd_dot(n, c)]
            entries[t.conceptID, default: []].append(plane)
            entries[muscle, default: []].append(plane)
            done += 1
        }
    }
    let jOut = args.url("out") ?? URL(fileURLWithPath: "Sources/AnatomyCore/Resources/junctions.json")
    let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
    let jData = try enc.encode(JunctionMap(dataset: id, entries: entries))
    try jData.write(to: jOut, options: .atomic)
    try writeBesideAtlas(jData, named: "junctions.json", dataset: id, unless: args.url("out") != nil)
    print("Giunzioni: \(done) piani su \(entries.count) strutture" + (failed.isEmpty ? "" : "; senza contatto: \(failed.joined(separator: ", "))"))
    print("✓ \(jOut.path)")
}

/// Raccordi tendinei dove la mesh del muscolo si ferma prima dell'impronta.
/// Scrive un file per import-structures: la geometria è dichiarata come
/// ricostruzione, e il comando dice per ogni coppia che cosa ha fatto.
/// `a3dtool bridge-tendons`
func runBridgeTendons() throws {
    guard let input = args.url("input"), let outURL = args.url("out"),
          let id = resolveDatasetID(args) else { usage() }
    struct Spec: Decodable { var muscle: String; var footprint: String }
    let specs = try JSONDecoder().decode([Spec].self, from: Data(contentsOf: input))
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let verts = pack.vertices, idxs = pack.indices
    func geometry(_ mi: Int) -> TendonBridge.Mesh {
        let r = pack.structures[mi]
        let vStart = Int(r.vertexStart), vCount = Int(r.vertexCount)
        let start = Int(r.lodIndexStart(0)), count = Int(r.lodIndexCount(0))
        return TendonBridge.Mesh(positions: (vStart..<(vStart + vCount)).map { verts[$0].position },
                                 indices: (start..<(start + count)).map { idxs[$0] - UInt32(vStart) })
    }
    let bones = db.allStructures().filter { ($0.system == .skeletal || $0.system == .cartilage) && $0.meshIndex != nil }
    var generated: [[String: Any]] = []
    // Il raccordo parte dalla fine della catena muscolo + porzioni tendinee
    // già separate: dalla struttura più vicina all'impronta.
    struct Start { var structure: AnatomyStructure; var gap: Float }
    func start(for spec: Spec, footprint fp: [SIMD3<Float>]) -> Start? {
        guard let muscle = db.structure(conceptID: spec.muscle), let mi = muscle.meshIndex else { return nil }
        var chain = [muscle]
        for r in db.related(to: spec.muscle) where r.kind == .partOf && r.incoming {
            if let t = db.structure(conceptID: r.conceptID), t.system == .tendon, t.meshIndex != nil { chain.append(t) }
        }
        _ = mi
        return chain.compactMap { s -> Start? in
            guard let i = s.meshIndex else { return nil }
            return Start(structure: s, gap: TendonBridge.minDistance(fp, geometry(i).positions))
        }.min { $0.gap < $1.gap }
    }
    var starts: [String: Start] = [:]
    var perStart: [String: Int] = [:]
    for spec in specs {
        guard let fi = db.structure(conceptID: spec.footprint)?.meshIndex,
              let st = start(for: spec, footprint: geometry(fi).positions) else { continue }
        starts[spec.muscle + "|" + spec.footprint] = st
        if st.gap >= 8 { perStart[st.structure.conceptID, default: 0] += 1 }
    }
    for spec in specs {
        guard let muscle = db.structure(conceptID: spec.muscle),
              let foot = db.structure(conceptID: spec.footprint), let fi = foot.meshIndex,
              let st = starts[spec.muscle + "|" + spec.footprint], let mi = st.structure.meshIndex else {
            print("  ? \(spec.muscle) / \(spec.footprint): struttura assente"); continue
        }
        let origin = st.structure
        let mg = geometry(mi), fp = geometry(fi).positions
        let gap = st.gap
        guard gap >= 8 else {
            print(String(format: "  = %@: a %.1f mm dall'impronta, niente da aggiungere", origin.nameEN, gap)); continue
        }
        guard let axis = pack.principalAxis(ofStructure: mi) else { continue }
        let fc = fp.reduce(SIMD3<Float>.zero, +) / Float(fp.count)
        let mc = mg.positions.reduce(SIMD3<Float>.zero, +) / Float(mg.positions.count)
        let axisOut = simd_dot(fc - mc, axis) >= 0 ? axis : -axis
        let tip = mg.positions.max(by: { simd_dot($0, axisOut) < simd_dot($1, axisOut) }) ?? mc
        let lo = simd_min(fc, tip) - SIMD3(repeating: 40), hi = simd_max(fc, tip) + SIMD3(repeating: 40)
        let nearBones: [TendonBridge.TriangleGrid] = bones.compactMap { b in
            guard let bi = b.meshIndex else { return nil }
            let r = pack.structures[bi]
            guard r.boundsMax.x >= lo.x, r.boundsMin.x <= hi.x, r.boundsMax.y >= lo.y, r.boundsMin.y <= hi.y,
                  r.boundsMax.z >= lo.z, r.boundsMin.z <= hi.z else { return nil }
            return TendonBridge.TriangleGrid(geometry(bi))
        }
        guard let result = TendonBridge.build(muscle: mg, axisOut: axisOut, footprint: fp,
                                              share: perStart[origin.conceptID] ?? 1, bones: nearBones) else {
            print("  ✗ \(origin.nameEN): sezione terminale non trovata"); continue
        }
        // Origine o inserzione lo dice il materiale di Z-Anatomy, riportato
        // nella descrizione dell'impronta: i nomi «X on Y» non bastano.
        let proximal = (foot.descriptionText ?? "").hasPrefix("Area di origine")
        let tendonID = "TB" + shortHash(spec.muscle + "|" + spec.footprint)
        let side = proximal ? "proximal" : "distal", sideIT = proximal ? "prossimale" : "distale"
        var nameEN = "\(side) tendon of \(muscle.nameEN) (reconstructed)"
        var nameIT = muscle.nameIT.map { "tendine \(sideIT) di \($0) (ricostruito)" }
        let shared = (perStart[origin.conceptID] ?? 1) > 1
        if origin.system == .tendon {
            if shared {
                // Linguetta verso un dito, dal tendine già presente.
                let target = foot.nameEN.range(of: " on ").map { String(foot.nameEN[$0.upperBound...]) } ?? foot.nameEN
                nameEN = "slip of \(origin.nameEN) to \(target) (reconstructed)"
                nameIT = origin.nameIT.map { "linguetta di \($0) verso \(italianPhalanx(target)) (ricostruita)" }
            } else {
                nameEN = "\(origin.nameEN), reconstructed end"
                nameIT = origin.nameIT.map { "\($0), tratto ricostruito" }
            }
        }
        let host = db.related(to: spec.footprint).first { $0.kind == .attachesTo && !$0.incoming }?.conceptID
        let hostName = host.flatMap { db.structure(conceptID: $0)?.displayName } ?? "osso"
        let description = String(format: "Ricostruzione, non dato del dataset: la mesh del muscolo si ferma a %.0f mm dall'impronta su %@. Questo raccordo di %.0f mm unisce la sezione terminale del ventre al contorno dell'impronta con una forma interpolata; sezione e impronta sono dati veri, il percorso fra le due no.", gap, hostName, result.lengthMM)
        var rels: [[String]] = [[tendonID, spec.muscle, "partOf"]]
        if let host { rels.append([tendonID, host, "attachesTo"]) }
        generated.append([
            "conceptID": tendonID, "nameEN": nameEN, "nameIT": nameIT as Any,
            "system": Int(AnatomySystem.tendon.rawValue), "region": Int(muscle.region.rawValue),
            "laterality": Int(muscle.laterality.rawValue),
            "description": description, "source": "ricostruzione",
            "sourceName": "\(muscle.nameEN) → \(foot.nameEN)", "contentSource": "reconstructed",
            "relations": rels,
            "positions": result.mesh.positions.flatMap { [$0.x, $0.y, $0.z] },
            "indices": result.mesh.indices.map { Int($0) },
        ])
        print(String(format: "  + %@ ← %@: vuoto %.0f mm, raccordo %.0f mm, dentro l'osso %.1f%%, scostato fino a %.0f mm",
                     nameEN, foot.nameEN, gap, result.lengthMM, result.insideBone * 100, result.lift))
    }
    try JSONSerialization.data(withJSONObject: generated).write(to: outURL, options: .atomic)
    print("✓ \(generated.count) raccordi in \(outURL.path)")
}

/// Toglie da una mesh composita le componenti connesse che il dataset ha
/// già come strutture proprie («articular disk of symphysis» contiene
/// tutti i dischi intervertebrali, che esistono anche uno per uno). La
/// geometria si sostituisce sul posto: stesso indice, database intatto.
/// `a3dtool prune-duplicates`
func runPruneDuplicates() throws {
    guard let target = args.flags["structure"], let memberList = args.flags["members"],
          let id = resolveDatasetID(args) else { usage() }
    let dryRun = args.bools.contains("dry-run")
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    guard let ts = db.structure(conceptID: target), let ti = ts.meshIndex else { throw Fail("Struttura assente: \(target)") }
    let verts = pack.vertices, idxs = pack.indices
    func geometry(_ mi: Int) -> (pos: [SIMD3<Float>], nor: [SIMD3<Float>], levels: [[UInt32]]) {
        let r = pack.structures[mi]
        let vStart = Int(r.vertexStart), vCount = Int(r.vertexCount)
        var levels: [[UInt32]] = []
        for level in 0..<max(1, pack.lodCount) where level < 4 {
            let start = Int(r.lodIndexStart(level)), count = Int(r.lodIndexCount(level))
            guard count >= 3 else { continue }
            levels.append((start..<(start + count)).map { idxs[$0] - UInt32(vStart) })
        }
        return ((vStart..<(vStart + vCount)).map { verts[$0].position },
                (vStart..<(vStart + vCount)).map { verts[$0].normal }, levels)
    }
    let g = geometry(ti)
    // Componenti connesse per vertici condivisi (dopo saldatura a 0,01 mm).
    let welded = MeshGeometry.weld(positions: g.pos, indices: g.levels[0], tolerance: 0.01)
    var parent = Array(0..<welded.positions.count)
    func find(_ x: Int) -> Int { var x = x; while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }; return x }
    func union(_ a: Int, _ b: Int) { let ra = find(a), rb = find(b); if ra != rb { parent[ra] = rb } }
    var k = 0
    while k + 2 < welded.indices.count {
        union(Int(welded.indices[k]), Int(welded.indices[k + 1])); union(Int(welded.indices[k]), Int(welded.indices[k + 2])); k += 3
    }
    var compOfVertex = [Int](repeating: 0, count: welded.positions.count)
    var compIDs: [Int: Int] = [:]
    for v in 0..<welded.positions.count {
        let r = find(v)
        if compIDs[r] == nil { compIDs[r] = compIDs.count }
        compOfVertex[v] = compIDs[r]!
    }
    let nComp = compIDs.count
    var sums = [SIMD3<Float>](repeating: .zero, count: nComp), counts = [Int](repeating: 0, count: nComp)
    for v in 0..<welded.positions.count { sums[compOfVertex[v]] += welded.positions[v]; counts[compOfVertex[v]] += 1 }
    let centroids = (0..<nComp).map { sums[$0] / Float(max(counts[$0], 1)) }
    // Baricentri delle strutture membro.
    var memberCentroids: [(String, SIMD3<Float>)] = []
    for m in memberList.components(separatedBy: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !m.isEmpty {
        guard let mi = db.structure(conceptID: m)?.meshIndex else { continue }
        let mg = geometry(mi)
        memberCentroids.append((m, mg.pos.reduce(.zero, +) / Float(max(mg.pos.count, 1))))
    }
    // Le componenti da pochissimi vertici sono schegge isolate del
    // dataset: non rappresentano niente e allargano il riquadro.
    let minVertices = Int(args.flags["min-vertices"] ?? "0") ?? 0
    var drop = [Bool](repeating: false, count: nComp)
    var dropped: [(Int, String, Float)] = []
    for c in 0..<nComp {
        if counts[c] < minVertices { drop[c] = true; dropped.append((c, "scheggia", 0)); continue }
        if let (m, d) = memberCentroids.map({ ($0.0, simd_distance($0.1, centroids[c])) }).min(by: { $0.1 < $1.1 }), d < 6 {
            drop[c] = true; dropped.append((c, m, d))
        }
    }
    print("\(ts.nameEN): \(nComp) componenti, \(dropped.count) coincidono con strutture proprie (entro 6 mm), \(nComp - dropped.count) restano")
    for (c, m, d) in dropped.prefix(30) {
        print(String(format: "  − componente %d (%d vertici) = %@ a %.1f mm", c, counts[c], db.structure(conceptID: m)?.nameEN ?? m, d))
    }
    for c in 0..<nComp where !drop[c] {
        print(String(format: "  + componente %d (%d vertici) resta, baricentro y=%.0f", c, counts[c], centroids[c].y))
    }
    if dryRun || dropped.isEmpty || dropped.count == nComp { print(dryRun ? "(prova)" : "Niente da fare."); return }

    // Geometria ridotta: triangoli delle componenti rimaste, vertici compattati.
    var keepMap = [Int](repeating: -1, count: welded.positions.count)
    var newPos: [SIMD3<Float>] = []
    for v in 0..<welded.positions.count where !drop[compOfVertex[v]] { keepMap[v] = newPos.count; newPos.append(welded.positions[v]) }
    var newIdx: [UInt32] = []
    k = 0
    while k + 2 < welded.indices.count {
        let a = Int(welded.indices[k]), b = Int(welded.indices[k + 1]), c = Int(welded.indices[k + 2])
        if keepMap[a] >= 0 && keepMap[b] >= 0 && keepMap[c] >= 0 {
            newIdx.append(contentsOf: [UInt32(keepMap[a]), UInt32(keepMap[b]), UInt32(keepMap[c])])
        }
        k += 3
    }
    let lo = newPos.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
    let hi = newPos.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
    let newLevels = MeshGeometry.buildLODs(positions: newPos, indices: newIdx, diagonal: simd_length(hi - lo))
    let newNor = MeshGeometry.computeNormals(positions: newPos, indices: newIdx)

    guard let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else { throw Fail("Manifest illeggibile.") }
    let builder = MeshPackBuilder()
    for i in 0..<pack.structureCount {
        let concept = pack.conceptID(of: i)
        let st = db.structure(conceptID: concept)
        let rec = pack.structures[i]
        let system = st?.system ?? AnatomySystem(rawValue: rec.system) ?? .unclassified
        let region = st?.region ?? BodyRegion(rawValue: rec.region) ?? .unknown
        let laterality = st?.laterality ?? Laterality(rawValue: rec.laterality) ?? .unpaired
        let name = st?.displayName ?? pack.name(of: i)
        if i == ti {
            builder.add(MeshPackBuilder.Mesh(conceptID: concept, name: name, system: system, region: region,
                                             laterality: laterality, positions: newPos, normals: newNor, lodIndices: newLevels))
        } else {
            let og = geometry(i)
            builder.add(MeshPackBuilder.Mesh(conceptID: concept, name: name, system: system, region: region,
                                             laterality: laterality, positions: og.pos, normals: og.nor, lodIndices: og.levels))
        }
    }
    let destination = AppPaths.packURL(dataset: id)
    let staging = destination.deletingLastPathComponent().appendingPathComponent(".geometry.pruning.a3dpack")
    try builder.write(to: staging, datasetName: manifest.displayName, attribution: manifest.attribution)
    let check = try MeshPack(url: staging)
    guard check.structureCount == pack.structureCount else {
        try? FileManager.default.removeItem(at: staging); throw Fail("Il pack ha cambiato numero di strutture.")
    }
    _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)
    print("✓ geometria sostituita sul posto: \(newPos.count) vertici, \(newIdx.count / 3) triangoli")
}

/// Lamine aponeurotiche adagiate sui muscoli, dai reperi: scrive un file
/// per import-structures. Il formato dei reperi sta in SheetWrap e nello
/// script che genera le specifiche.
/// `a3dtool sheet-wrap`
func runSheetWrap() throws {
    guard let input = args.url("input"), let outURL = args.url("out"), let id = resolveDatasetID(args) else { usage() }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let verts = pack.vertices, idxs = pack.indices
    func points(_ cid: String) -> [SIMD3<Float>] {
        db.meshIndices(ofConcept: cid).flatMap { mi -> [SIMD3<Float>] in
            let r = pack.structures[mi]
            return (Int(r.vertexStart)..<Int(r.vertexStart + r.vertexCount)).map { verts[$0].position }
        }
    }
    func mesh(_ cid: String) -> TendonBridge.Mesh? {
        guard let mi = db.structure(conceptID: cid)?.meshIndex else { return nil }
        let r = pack.structures[mi]
        let vStart = Int(r.vertexStart), vCount = Int(r.vertexCount)
        let start = Int(r.lodIndexStart(0)), count = Int(r.lodIndexCount(0))
        return TendonBridge.Mesh(positions: (vStart..<(vStart + vCount)).map { verts[$0].position },
                                 indices: (start..<(start + count)).map { idxs[$0] - UInt32(vStart) })
    }
    guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: input)) as? [String: Any],
          let sheets = root["sheets"] as? [[String: Any]] else { throw Fail("Specifica illeggibile.") }
    var generated: [[String: Any]] = []
    for sheet in sheets {
        let name = sheet["nameEN"] as? String ?? "?"
        var axes: [String: SIMD3<Float>] = ["x": SIMD3(1, 0, 0), "y": SIMD3(0, 1, 0), "z": SIMD3(0, 0, 1)]
        func centroid(_ cid: String) -> SIMD3<Float> {
            let p = points(cid); return p.isEmpty ? .zero : p.reduce(.zero, +) / Float(p.count)
        }
        func axis(_ any: Any?) -> SIMD3<Float> {
            if let a = any as? [NSNumber], a.count == 3 { return simd_normalize(SIMD3(a[0].floatValue, a[1].floatValue, a[2].floatValue)) }
            if let s = any as? String {
                let neg = s.hasPrefix("-"), key = neg ? String(s.dropFirst()) : s
                if let v = axes[key] { return neg ? -v : v }
            }
            return SIMD3(0, 1, 0)
        }
        func resolve(_ any: Any?) -> SIMD3<Float>? {
            guard let r = any as? [String: Any] else { return nil }
            if let p = r["point"] as? [NSNumber], p.count == 3 { return SIMD3(p[0].floatValue, p[1].floatValue, p[2].floatValue) }
            if let l = r["lerp"] as? [Any], l.count == 3, let a = resolve(l[0]), let b = resolve(l[1]), let t = l[2] as? NSNumber {
                return a + (b - a) * t.floatValue
            }
            if let o = r["offset"] as? [Any], o.count == 2, let a = resolve(o[0]), let v = o[1] as? [NSNumber], v.count == 3 {
                return a + SIMD3(v[0].floatValue, v[1].floatValue, v[2].floatValue)
            }
            guard let cid = r["id"] as? String else { return nil }
            let pick = r["pick"] as? String ?? "centroid"
            var pts = points(cid)
            guard !pts.isEmpty else { print("  ? repere assente: \(cid)"); return nil }
            if let slab = r["slab"] as? [String: Any], let at = resolve(slab["at"]) {
                let sa = axis(slab["axis"]), half = (slab["half"] as? NSNumber)?.floatValue ?? 10
                let c = simd_dot(at, sa)
                let inSlab = pts.filter { abs(simd_dot($0, sa) - c) <= half }
                if !inSlab.isEmpty { pts = inSlab }
            }
            switch pick {
            case "extreme":
                let a = axis(r["axis"])
                // Media dei punti nell'ultimo 8% dell'estensione lungo l'asse:
                // un punto solo sarebbe una scheggia.
                let ts = pts.map { simd_dot($0, a) }
                let hi = ts.max()!, lo = ts.min()!
                let cut = hi - (hi - lo) * 0.08
                let top = zip(pts, ts).filter { $0.1 >= cut }.map(\.0)
                return top.reduce(.zero, +) / Float(top.count)
            default:
                return pts.reduce(.zero, +) / Float(pts.count)
            }
        }
        // Assi derivati dai dati (es. «distal» della mano).
        if let defs = sheet["axes"] as? [String: [String: Any]] {
            for (k, d) in defs {
                if let a = resolve(d["from"]), let b = resolve(d["to"]) { axes[k] = simd_normalize(b - a) }
            }
        }
        // Direzione verso l'esterno: dai supporti ossei verso i tessuti rivestiti.
        let fromIDs = sheet["outwardFrom"] as? [String] ?? [], toIDs = sheet["outwardTo"] as? [String] ?? []
        let fromC = fromIDs.map(centroid).reduce(.zero, +) / Float(max(fromIDs.count, 1))
        let toC = toIDs.map(centroid).reduce(.zero, +) / Float(max(toIDs.count, 1))
        var d = toC - fromC
        if let fixed = sheet["direction"] { d = axis(fixed) }
        guard simd_length(d) > 1e-3 else { print("  ✗ \(name): direzione indeterminata"); continue }
        d = simd_normalize(d)
        axes["out"] = d
        let supportIDs = sheet["supports"] as? [String] ?? []
        let supports = supportIDs.compactMap(mesh)
        let field = SheetWrap.RayField(direction: d, meshes: supports)
        let depth = (supports.flatMap(\.positions).map { simd_dot($0, d) }.max() ?? 0) + 40
        let offset = (sheet["offset"] as? NSNumber)?.floatValue ?? 1.5
        var strips: [SheetWrap.Strip] = []
        for item in sheet["strips"] as? [[String: Any]] ?? [] {
            if let fan = item["fan"] as? [String: Any], let apex = resolve(fan["apex"]) {
                let base = (fan["base"] as? [Any] ?? []).compactMap(resolve)
                guard base.count >= 2 else { continue }
                for k in 0..<(base.count - 1) {
                    let l0 = apex + (base[k] - apex) * 0.03, r0 = apex + (base[k + 1] - apex) * 0.03
                    strips.append(.init(left: [l0, base[k]], right: [r0, base[k + 1]]))
                }
            } else if let band = item["band"] as? [String: Any], let a = resolve(band["from"]), let b = resolve(band["to"]) {
                let w = (band["halfWidth"] as? NSNumber)?.floatValue ?? 4
                let side = simd_normalize(simd_cross(d, b - a))
                strips.append(.init(left: [a - side * w, b - side * w], right: [a + side * w, b + side * w]))
            } else if let l = (item["left"] as? [Any])?.compactMap(resolve), let r = (item["right"] as? [Any])?.compactMap(resolve),
                      l.count >= 2, r.count >= 2 {
                strips.append(.init(left: l, right: r))
            }
        }
        guard !strips.isEmpty else { print("  ✗ \(name): nessuna striscia risolta"); continue }
        let m = SheetWrap.build(strips: strips, field: field, offset: offset,
                                stepMM: (sheet["step"] as? NSNumber)?.floatValue ?? 2.5, depth: depth)
        var entry: [String: Any] = [:]
        for key in ["conceptID", "nameEN", "nameIT", "nameLA", "system", "region", "laterality", "description", "source", "sourceName", "relations"] {
            if let v = sheet[key] { entry[key] = v }
        }
        entry["contentSource"] = "reconstructed"
        entry["positions"] = m.positions.flatMap { [$0.x, $0.y, $0.z] }
        entry["indices"] = m.indices.map { Int($0) }
        generated.append(entry)
        print(String(format: "  + %@: %d strisce, %d vertici, %d triangoli, direzione (%.2f %.2f %.2f)",
                     name, strips.count, m.positions.count, m.indices.count / 3, d.x, d.y, d.z))
    }
    try JSONSerialization.data(withJSONObject: generated).write(to: outURL, options: .atomic)
    print("✓ \(generated.count) lamine in \(outURL.path)")
}

/// Ricostruisce l'indice di ricerca: dopo rinomine fatte con SQL diretto
/// la ricerca trovava ancora i nomi vecchi.
/// `a3dtool reindex-search`
func runReindexSearch() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
    try db.rebuildSearchIndex()
    print("✓ indice di ricerca ricostruito per \(db.allStructures().count) strutture")
}

/// Triangoli per livello di dettaglio di ogni struttura, in TSV, dalla
/// più pesante: serve a capire dove va il tempo di una scena.
/// `a3dtool lod-table`
func runLodTable() throws {
    guard let id = resolveDatasetID(args) else { usage() }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    var rows: [(String, String, Int, [Int])] = []
    for s in db.allStructures() {
        guard let mi = s.meshIndex else { continue }
        let r = pack.structures[mi]
        let counts = (0..<max(1, pack.lodCount)).map { Int(r.lodIndexCount($0)) / 3 }
        rows.append((s.conceptID, s.nameEN, Int(s.system.rawValue), counts))
    }
    for (c, n, sys, counts) in rows.sorted(by: { $0.3[0] > $1.3[0] }) {
        print("\(c)\t\(sys)\t\(counts.map(String.init).joined(separator: "\t"))\t\(n)")
    }
}

/// `a3dtool lod-explain`
func runLodExplain() throws {
    // Perché una struttura si riduce così e non altrimenti: diagonale,
    // spessore equivalente, cella usata e conteggi livello per livello.
    guard let cid = args.positional.first, let id = resolveDatasetID(args) else { usage() }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    guard let s = db.structure(conceptID: cid), let mi = s.meshIndex else {
        throw Fail("Struttura non trovata: \(cid)")
    }
    let rec = pack.structures[mi]
    let vStart = Int(rec.vertexStart), vCount = Int(rec.vertexCount)
    let verts = pack.vertices, idxs = pack.indices
    var positions = [SIMD3<Float>](); positions.reserveCapacity(vCount)
    for v in vStart..<(vStart + vCount) { positions.append(verts[v].position) }
    let start = Int(rec.lodIndexStart(0)), count = Int(rec.lodIndexCount(0))
    var lod0 = [UInt32](); lod0.reserveCapacity(count)
    for k in start..<(start + count) { lod0.append(idxs[k] - UInt32(vStart)) }
    let diagonal = simd_length(rec.boundsMax - rec.boundsMin)
    let border = MeshGeometry.borderEdgeRatio(positions: positions, indices: lod0)
    let thickness = MeshGeometry.equivalentThickness(positions: positions, indices: lod0)
    print(s.displayName)
    print(String(format: "  diagonale      %.1f mm   cella di partenza %.2f mm", diagonal, diagonal / 42))
    print(String(format: "  spigoli bordo  %.4f  (chiusa sotto 0,02)", border))
    print(String(format: "  spessore 2V/A  %.2f mm", thickness))
    print(String(format: "  cella adottata %.2f mm", border < 0.02 && thickness > 0
                 ? min(diagonal / 42, thickness) : diagonal / 42))
    let levels = MeshGeometry.buildLODs(positions: positions, indices: lod0, diagonal: diagonal)
    for (n, l) in levels.enumerated() {
        print("  livello \(n)      \(humanCount(l.count / 3)) triangoli")
    }
}

/// `a3dtool relod`
func runRelod() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    guard let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        throw Fail("Manifest illeggibile.")
    }
    print("Rigenerazione dei livelli di dettaglio di \(id)…")

    let builder = MeshPackBuilder()
    var beforeTriangles = 0, afterTriangles = 0
    let packVertices = pack.vertices
    let packIndices = pack.indices

    // Si scrive nell'ordine che il database si aspetta, non in quello in
    // cui il pack si trova: la tabella delle strutture conserva l'indice
    // della mesh, e un ordine diverso farebbe puntare ogni scheda alla
    // geometria di un'altra struttura.
    var order = Array(0..<pack.structureCount)
    let expected = (0..<pack.structureCount).compactMap { i -> (Int, Int)? in
        guard let m = db.structure(conceptID: pack.conceptID(of: i))?.meshIndex else { return nil }
        return (m, i)
    }
    if expected.count == pack.structureCount {
        order = expected.sorted { $0.0 < $1.0 }.map(\.1)
        if order != Array(0..<pack.structureCount) {
            print("  riordino secondo il database: \(order.enumerated().filter { $0.offset != $0.element }.count) strutture spostate")
        }
    } else {
        print("  attenzione: \(pack.structureCount - expected.count) strutture senza indice nel database, ordine conservato")
    }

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
        // Gli indici del pack puntano all'array condiviso: qui tornano
        // locali alla struttura.
        let start = Int(record.lodIndexStart(0)), count = Int(record.lodIndexCount(0))
        guard count >= 3 else { continue }
        var lod0 = [UInt32](); lod0.reserveCapacity(count)
        for k in start..<(start + count) { lod0.append(packIndices[k] - UInt32(vStart)) }

        let diagonal = simd_length(record.boundsMax - record.boundsMin)
        let levels = MeshGeometry.buildLODs(positions: positions, indices: lod0, diagonal: diagonal)
        for (n, level) in levels.enumerated() where n > 0 { afterTriangles += level.count / 3 }
        for n in 1..<max(1, pack.lodCount) where n < 4 {
            beforeTriangles += Int(record.lodIndexCount(n)) / 3
        }

        let concept = pack.conceptID(of: i)
        let structure = db.structure(conceptID: concept)
        builder.add(MeshPackBuilder.Mesh(
            conceptID: concept,
            name: structure?.displayName ?? pack.name(of: i),
            system: structure?.system ?? AnatomySystem(rawValue: record.system) ?? .unclassified,
            region: structure?.region ?? BodyRegion(rawValue: record.region) ?? .unknown,
            laterality: structure?.laterality ?? Laterality(rawValue: record.laterality) ?? .unpaired,
            positions: positions, normals: normals, lodIndices: levels))
        if i % 200 == 0 {
            FileHandle.standardError.write("\r  \(i)/\(pack.structureCount)…".data(using: .utf8)!)
        }
    }
    FileHandle.standardError.write("\r".data(using: .utf8)!)

    // Niente riordino: il database conserva per ogni struttura l'indice
    // della sua mesh, e riordinare qui lo farebbe puntare alla geometria
    // di un'altra. L'ordine utile per il renderer gliel'ha già dato
    // l'importazione.
    let destination = args.url("out") ?? AppPaths.packURL(dataset: id)
    // Si scrive accanto e si sostituisce solo a scrittura riuscita: un
    // pack a metà renderebbe il dataset inutilizzabile.
    let staging = destination.deletingLastPathComponent()
        .appendingPathComponent(".geometry.rebuilding.a3dpack")
    try builder.write(to: staging, datasetName: manifest.displayName, attribution: manifest.attribution)
    let check = try MeshPack(url: staging)
    guard check.structureCount == pack.structureCount else {
        try? FileManager.default.removeItem(at: staging)
        throw Fail("Il pack rigenerato ha \(check.structureCount) strutture invece di \(pack.structureCount).")
    }
    guard check.triangleCount == pack.triangleCount else {
        try? FileManager.default.removeItem(at: staging)
        throw Fail("Il livello 0 è cambiato: \(check.triangleCount) triangoli invece di \(pack.triangleCount).")
    }
    _ = try FileManager.default.replaceItemAt(destination, withItemAt: staging)

    print("✓ \(destination.lastPathComponent)")
    print("  strutture  \(humanCount(check.structureCount)) · livello 0 \(humanCount(check.triangleCount)) triangoli (invariato)")
    print("  livelli ridotti: \(humanCount(beforeTriangles)) → \(humanCount(afterTriangles)) triangoli")
}

#endif
