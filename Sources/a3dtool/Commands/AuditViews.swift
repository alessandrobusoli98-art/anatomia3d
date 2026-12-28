#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Inventario delle viste isolate: geometria di ogni struttura dell'atlante.

/// `a3dtool audit-views [--out <file.csv>]`
///
/// Esamina ogni struttura come la si vede isolata e ne scrive una riga:
/// superficie chiusa o aperta, frammenti staccati, facce piane di taglio,
/// ingombro registrato rispetto a quello reale (da lì dipende l'inquadratura),
/// tenuta dei livelli di dettaglio ridotti, riferimenti di contesto trovati
/// e, per i muscoli, tendini e impronte di origine e inserzione.
func runAuditViews() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
    let out = args.url("out") ?? URL(fileURLWithPath: "Docs/inventario/viste-isolate.csv")
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    let scene = AnatomyScene(pack: pack, visibleSystems: AnatomySystem.defaultVisible)
    let byMesh = Dictionary(db.allStructures().compactMap { s in s.meshIndex.map { ($0, s) } }, uniquingKeysWith: { a, _ in a })
    let vertices = pack.vertices, indices = pack.indices, records = pack.structures

    struct Stats {
        var triangles = 0, boundaryEdges = 0, nonManifoldEdges = 0, components = 0, fragments = 0
        var area: Float = 0, largestShare: Float = 1, boundaryLength: Float = 0, flatShare: Float = 0
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
    }
    func analyse(_ mesh: Int, level: Int) -> Stats {
        var st = Stats()
        let r = records[mesh]
        let start = Int(r.lodIndexStart(level)), count = Int(r.lodIndexCount(level))
        guard count >= 3 else { return st }
        // I vertici sono duplicati lungo gli spigoli vivi: si saldano per posizione.
        var welded: [SIMD3<Int32>: Int32] = [:]
        var local: [Int32] = []
        local.reserveCapacity(count)
        var positions: [SIMD3<Float>] = []
        for k in 0..<count {
            let v = vertices[Int(indices[start + k])]
            let p = SIMD3(v.px, v.py, v.pz)
            let key = SIMD3<Int32>(Int32((p.x * 50).rounded()), Int32((p.y * 50).rounded()), Int32((p.z * 50).rounded()))
            if let w = welded[key] { local.append(w) } else {
                let w = Int32(positions.count)
                welded[key] = w; positions.append(p); local.append(w)
                st.lo = simd_min(st.lo, p); st.hi = simd_max(st.hi, p)
            }
        }
        var parent = Array(0..<Int32(positions.count))
        func find(_ x: Int32) -> Int32 {
            var x = x
            while parent[Int(x)] != x { parent[Int(x)] = parent[Int(parent[Int(x)])]; x = parent[Int(x)] }
            return x
        }
        var edges: [UInt64: (count: Int32, a: Int32, b: Int32)] = [:]
        edges.reserveCapacity(count)
        var triArea: [(root: Int32, area: Float)] = []
        var planes: [SIMD4<Int32>: Float] = [:]
        for t in stride(from: 0, to: count - 2, by: 3) {
            let a = local[t], b = local[t + 1], c = local[t + 2]
            guard a != b, b != c, a != c else { continue }
            st.triangles += 1
            let pa = positions[Int(a)], pb = positions[Int(b)], pc = positions[Int(c)]
            let n = simd_cross(pb - pa, pc - pa)
            let area = simd_length(n) / 2
            st.area += area
            for (x, y) in [(a, b), (b, c), (c, a)] {
                let key = UInt64(UInt32(min(x, y))) << 32 | UInt64(UInt32(max(x, y)))
                edges[key, default: (0, x, y)].count += 1
                let rx = find(x), ry = find(y)
                if rx != ry { parent[Int(rx)] = ry }
            }
            triArea.append((a, area))
            if area > 1e-6 {
                // Facce complanari: stessa normale (a passi di circa 6°) e stessa quota (0,5 mm).
                let u = n / (area * 2)
                let key = SIMD4<Int32>(Int32((u.x * 10).rounded()), Int32((u.y * 10).rounded()), Int32((u.z * 10).rounded()),
                                       Int32((simd_dot(u, pa) * 2).rounded()))
                planes[key, default: 0] += area
            }
        }
        for e in edges.values {
            if e.count == 1 {
                st.boundaryEdges += 1
                st.boundaryLength += simd_distance(positions[Int(e.a)], positions[Int(e.b)])
            } else if e.count > 2 { st.nonManifoldEdges += 1 }
        }
        var areaByRoot: [Int32: Float] = [:]
        for t in triArea { areaByRoot[find(t.root), default: 0] += t.area }
        st.components = areaByRoot.count
        let largest = areaByRoot.values.max() ?? 0
        st.largestShare = st.area > 0 ? largest / st.area : 1
        st.fragments = areaByRoot.values.filter { $0 < st.area * 0.02 }.count
        st.flatShare = st.area > 0 ? (planes.values.max() ?? 0) / st.area : 0
        return st
    }

    var rows = ["concept;nome;sistema;triangoli;superficie;spigoli_aperti;lunghezza_aperta_mm;componenti;frammenti;quota_maggiore;faccia_piana;non_manifold;ingombro_scarto_mm;lod_ridotti;riferimenti;tendini;origine;inserzione;esito;intervento"]
    var tally: [String: Int] = [:]
    var bySystem: [String: [String: Int]] = [:]
    for mesh in 0..<pack.structureCount {
        guard let s = byMesh[mesh] else { continue }
        let st = analyse(mesh, level: 0)
        let r = records[mesh]
        // Ingombro registrato nel pack rispetto ai vertici veri.
        let boundsError = st.triangles > 0 ? max(simd_reduce_max(simd_abs(r.boundsMin - st.lo)), simd_reduce_max(simd_abs(r.boundsMax - st.hi))) : 0
        // Un livello ridotto che lacera la superficie ha molti più spigoli aperti del livello pieno.
        var lodNote = "ok"
        for level in 1...2 where r.resolvedLOD(level) == level {
            let l = analyse(mesh, level: level)
            if l.triangles == 0 { lodNote = "livello \(level) vuoto"; break }
            if l.boundaryLength > st.boundaryLength * 1.6 + sqrt(st.area) * 0.6 { lodNote = "livello \(level) lacerato"; break }
        }
        scene.setContext(for: [mesh], attached: contextBones(of: [mesh], db: db, pack: pack))
        let refs = scene.contextStructures.count
        var tendons = "", origin = "", insertion = ""
        if s.system == .muscular {
            tendons = String(db.tendons(ofMuscle: s.conceptID).count)
            let prints = db.footprints(ofMuscle: s.conceptID)
            origin = prints.contains { $0.isOrigin == true } ? "sì" : "no"
            insertion = prints.contains { $0.isOrigin == false } ? "sì" : "no"
        }
        // Esito: ciò che conta per chi guarda la vista isolata, e chi lo risolve.
        // «motore» = già corretto nella resa; «modello» = serve rifare la mesh.
        let openRatio = st.area > 0 ? st.boundaryLength / sqrt(st.area) : 0
        let junctionCut = (s.system == .muscular && tendons != "0" && tendons != "") || s.system == .tendon
        var verdict = "integra"
        var action = ""
        if st.triangles == 0 { verdict = "senza geometria"; action = "modello" }
        else if st.largestShare < 0.5 && st.components > 1 && !s.nameEN.lowercased().hasPrefix("set of") {
            verdict = "più parti separate"; action = "verifica a vista: parti multiple per natura o residui"
        }
        else if s.system == .attachment { verdict = "foglio di superficie (impronta)"; action = "nessuna: è una superficie per natura" }
        else if openRatio > 0.15 && junctionCut {
            verdict = "aperta alla giunzione muscolo-tendinea"; action = "motore: isolata insieme a tendini e ventre"
        }
        else if openRatio > 1.5 { verdict = "superficie aperta"; action = "modello: chiudere la superficie" }
        else if st.flatShare > 0.05 { verdict = "faccia piana di taglio"; action = "motore: resa come sezione; verifica se il taglio è voluto" }
        else if st.fragments > 0 { verdict = "frammenti minori"; action = "modello: rimuovere isole sotto il 2% dell'area" }
        else if openRatio > 0.15 { verdict = "piccole aperture"; action = "modello: chiudere i fori" }
        else if lodNote != "ok" { verdict = "integra a dettaglio pieno"; action = "motore: in isolamento si usa il livello pieno (\(lodNote))" }
        if boundsError > 1 { action += (action.isEmpty ? "" : " · ") + "motore: ingombro ricalcolato dai vertici (registrato errato di \(Int(boundsError)) mm)" }
        tally[verdict, default: 0] += 1
        bySystem[s.system.italianName, default: [:]][verdict, default: 0] += 1
        let name = (s.nameIT ?? s.nameEN).replacingOccurrences(of: ";", with: ",")
        rows.append([s.conceptID, name, s.system.italianName, String(st.triangles), String(format: "%.0f", st.area),
                     String(st.boundaryEdges), String(format: "%.0f", st.boundaryLength), String(st.components),
                     String(st.fragments), String(format: "%.2f", st.largestShare), String(format: "%.2f", st.flatShare),
                     String(st.nonManifoldEdges), String(format: "%.1f", boundsError), lodNote, String(refs),
                     tendons, origin, insertion, verdict, action].joined(separator: ";"))
    }
    try (rows.joined(separator: "\n") + "\n").write(to: out, atomically: true, encoding: .utf8)
    print("Inventario scritto: \(out.path) (\(rows.count - 1) strutture)")
    for (verdict, n) in tally.sorted(by: { $0.value > $1.value }) {
        print(String(format: "  %5d  %@", n, verdict as NSString))
    }
    if args.bools.contains("by-system") {
        for (system, counts) in bySystem.sorted(by: { $0.key < $1.key }) {
            print("  \(system): " + counts.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
    }
}

#endif
