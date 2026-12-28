#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Rendering, prestazioni e anteprime: comandi di a3dtool.

/// `a3dtool render`
func runRender() throws {
    guard let id = resolveDatasetID(args) else { print("Nessun dataset installato."); exit(1) }
    let out = args.url("out") ?? URL(fileURLWithPath: "anatomia.png")
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let scene = AnatomyScene(pack: pack, visibleSystems: AnatomySystem.defaultVisible)
    // I colori propri di occhi e denti si assegnano comunque; quali
    // strutture restino in scena dipende dai sistemi accesi, e si decide
    // più sotto, dopo aver letto --systems.
    let keepDetails = !args.bools.contains("no-extras")
    if keepDetails { applyAtlasDetails(scene, db: db, dataset: id) }
    // Come sui telefoni: fogli coperti al livello ridotto (--covered-lod 1).
    if let lod = args.flags["covered-lod"].flatMap({ Int($0) }) {
        for (sheet, covers) in CoveredSheets.bodyparts3d {
            guard let si = db.structure(conceptID: sheet)?.meshIndex else { continue }
            let ci = covers.compactMap { db.structure(conceptID: $0)?.meshIndex }
            if ci.count == covers.count { scene.coveredBy[si] = ci }
        }
        scene.coveredLOD = lod
    }

    // Sistemi anatomici: nomi italiani separati da virgola, oppure "tutti".
    if let list = args.flags["systems"] {
        if list.lowercased() == "tutti" || list.lowercased() == "all" {
            scene.visibleSystems = Set(AnatomySystem.allCases)
        } else {
            let wanted = list.components(separatedBy: ",").map {
                $0.trimmingCharacters(in: .whitespaces).lowercased()
            }
            scene.visibleSystems = Set(AnatomySystem.allCases.filter { s in
                wanted.contains(where: { s.italianName.lowercased().contains($0) })
            })
            if scene.visibleSystems.isEmpty {
                print("Nessun sistema corrisponde a \"\(list)\". Valori possibili:")
                for s in AnatomySystem.allCases { print("  \(s.italianName)") }
                exit(1)
            }
        }
    }

    // Deciso ora, a sistemi noti: con il solo scheletro restano i denti,
    // senza bulbi oculari né gengive — la stessa regola dell'app.
    if keepDetails {
        scene.alwaysVisible = Set(db.meshIndices(
            nameLike: AnatomyDetails.patterns(forVisible: scene.visibleSystems)))
    }

    if let opacityList = args.flags["opacity"] {
        // formato: "muscoli=0.3,scheletro=1"
        for pair in opacityList.components(separatedBy: ",") {
            let kv = pair.components(separatedBy: "=")
            guard kv.count == 2, let v = Float(kv[1]) else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespaces).lowercased()
            for s in AnatomySystem.allCases where s.italianName.lowercased().contains(key) {
                scene.systemOpacity[s] = v
            }
        }
    }
    if let e = args.flags["explode"].flatMap({ Float($0) }) { scene.explode = e }
    if let axisName = args.flags["clip"] {
        let axis: ClipPlane.Axis = axisName.hasPrefix("tra") ? .transverse
            : (axisName.hasPrefix("fro") ? .frontal : .sagittal)
        scene.clip = ClipPlane(axis: axis,
                               offset: args.flags["clip-offset"].flatMap { Float($0) } ?? 0,
                               flipped: args.bools.contains("clip-flip"))
    }

    let renderer = try AnatomyRenderer(pack: pack, scene: scene)
    renderer.isDarkBackground = !args.bools.contains("light")
    if args.bools.contains("debug-ao") { renderer.debugView = 1 }
    if let bg = args.flags["bg"] {
        renderer.backgroundPalette = bg.hasPrefix("avo") ? .avorio
            : (bg.hasPrefix("cli") ? .clinico : .neutro)
        renderer.isDarkBackground = false
    }
    if let q = args.flags["quality"] {
        renderer.quality = q.hasPrefix("alta") ? .alta : (q.hasPrefix("prest") ? .prestazioni : .standard)
    }
    if let ao = args.flags["ao"].flatMap({ Float($0) }) { renderer.ambientOcclusionIntensity = ao }
    if let r = args.flags["ao-radius"].flatMap({ Float($0) }) { renderer.ambientOcclusionRadius = r }
    if let ex = args.flags["exposure"].flatMap({ Float($0) }) { renderer.exposure = ex }
    let width = Int(args.flags["width"] ?? "1600") ?? 1600
    let height = Int(args.flags["height"] ?? "1000") ?? 1000
    let aspect = Float(width) / Float(height)

    var motionPlayer: MotionPlayer?
    if let mid = args.flags["movement"] {
        // Sezione Biomeccanica: un movimento a una data fase, come nell'app.
        guard let movement = MovementCatalog.movement(id: mid), movement.status == .complete else {
            print("Movimento sconosciuto o non ancora animato: \(mid)"); exit(1)
        }
        let player = MotionPlayer(pack: pack, db: db)
        let prepared = player.load(movement)
        motionPlayer = player
        player.options.roleColors = !args.bools.contains("no-roles")
        player.options.showAntagonists = !args.bools.contains("no-antagonists")
        player.options.showStabilizers = !args.bools.contains("no-stabilizers")
        player.options.showAxis = !args.bools.contains("no-axis")
        if let o = args.flags["skeleton-opacity"].flatMap({ Float($0) }) { player.options.skeletonOpacity = o }
        let excursion = args.flags["excursion"].flatMap { Float($0) } ?? 1
        player.apply(to: scene, excursion: excursion)
        let angles = player.cameraAngles(for: movement)
        renderer.camera.yaw = angles.yaw
        renderer.camera.pitch = angles.pitch
        let fb = player.focusBounds
        renderer.camera.frame(boundsMin: fb.min, boundsMax: fb.max, aspect: aspect, padding: 1.12, obscuredBottom: 0)
        print("Movimento «\(movement.name)» a escursione \(excursion): \(prepared.units.count) unità muscolari")
        for d in prepared.diagnostics { print("  ⚠︎ \(d)") }
        print("  ingombro del gesto: \(fb.min) … \(fb.max)")
    } else if let did = args.flags["district"] {
        // Come la figura delle app: un distretto con i sistemi richiesti,
        // visto di fronte e inquadrato per intero.
        guard let choice = DistrictChoice.all.first(where: { $0.id == did }),
              let map = DistrictMap.load(dataset: id) else {
            print("Distretto sconosciuto o mappa assente: \(did)"); exit(1)
        }
        var indices: [Int] = []
        for s in db.allStructures() {
            if let mi = s.meshIndex, choice.contains(any: map.places(of: s.conceptID)) { indices.append(mi) }
        }
        scene.districtFilter = Set(indices)
        let visible = indices.filter { scene.isVisible($0) }
        renderer.frame(visible, from: .anterior, aspect: aspect, animated: false)
        print("Distretto \(choice.italianName): \(visible.count) strutture visibili su \(indices.count)")
    } else if let cid = args.flags["structure"] {
        var indices = db.meshIndices(ofConcept: cid)
        if indices.isEmpty, let s = db.structure(conceptID: cid), let mi = s.meshIndex { indices = [mi] }
        guard !indices.isEmpty else { print("Struttura senza geometria: \(cid)"); exit(1) }
        // Con --no-select si inquadra senza evidenziare: per guardare la
        // struttura con i suoi colori, non con la tinta della selezione.
        if !args.bools.contains("no-select") { scene.selected = indices }
        for i in indices { scene.visibleSystems.insert(scene.system(of: i)) }
        // Vista isolata come nell'app: il muscolo con tendini e impronte,
        // e con --context i riferimenti che sfumano attorno.
        var isolated = indices
        var extraContext: [Int] = []
        if args.bools.contains("isolate") {
            let companions = isolationCompanions(of: indices, db: db, pack: pack)
            if !args.bools.contains("alone") { isolated += companions.joined; extraContext = companions.context }
            scene.contextEnabled = args.bools.contains("context")
            scene.attachmentProvider = { contextBones(of: $0, db: db, pack: pack) }
            scene.extraContext = extraContext
            scene.isolate(isolated)
            for i in isolated { scene.visibleSystems.insert(scene.system(of: i)) }
            if let o = args.flags["context-opacity"].flatMap({ Float($0) }) { scene.contextOpacity = o }
        }
        if args.bools.contains("ghost") { scene.ghostOthers = true }
        renderer.frameStructures(isolated, aspect: aspect, animated: false)
        let names = indices.prefix(3).map { pack.name(of: $0) }.joined(separator: ", ")
        print("Inquadrate \(indices.count) strutture: \(names)")
    } else {
        renderer.frameAll(aspect: aspect, animated: false)
    }
    if let v = args.flags["view"], let preset = OrbitCamera.Preset(rawValue: v) {
        renderer.apply(preset: preset, animated: false)
    }

    guard let image = renderer.renderImage(width: width, height: height) else {
        print("Rendering non riuscito."); exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        print("Codifica PNG non riuscita."); exit(1)
    }
    try data.write(to: out)
    print("Immagine scritta: \(out.path) (\(width)×\(height))")
    print("  strutture visibili \(scene.visibleStructureCount) su \(pack.structureCount)")

    if let frames = args.flags["benchmark"].flatMap({ Int($0) }) {
        // Misura il tempo di costruzione del frame e del rendering reale,
        // ruotando la telecamera come durante un trascinamento.
        var times: [Double] = []
        for i in 0..<frames {
            renderer.camera.orbit(deltaX: 6, deltaY: 1.5)
            // In Biomeccanica la misura comprende l'aggiornamento della posa a ogni fotogramma.
            motionPlayer?.apply(to: scene, phase: Float(i) / Float(max(frames, 1)))
            let t0 = Date()
            _ = renderer.renderImage(width: width, height: height)
            times.append(Date().timeIntervalSince(t0) * 1000)
            if i == 0 { times.removeAll() }       // scarta il primo frame
        }
        let sorted = times.sorted()
        let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        let worst = sorted.last ?? 0
        print(String(format: "  benchmark %d frame a %d×%d: mediana %.2f ms (%.0f FPS), peggiore %.2f ms",
                     times.count, width, height, median, 1000 / max(median, 0.001), worst))
    }
}

/// `a3dtool bench`
func runBench() throws {
    guard let id = resolveDatasetID(args) else { print("Nessun dataset."); exit(1) }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let width = Int(args.flags["width"] ?? "3024") ?? 3024
    let height = Int(args.flags["height"] ?? "1890") ?? 1890
    let frames = Int(args.flags["frames"] ?? "40") ?? 40
    let aspect = Float(width) / Float(height)

    print("Prestazioni di rendering — \(width)×\(height), MSAA 4×, \(frames) frame per scenario")
    func pad(_ t: String, _ n: Int) -> String { t.padding(toLength: max(n, t.count), withPad: " ", startingAt: 0) }
    func rpad(_ t: String, _ n: Int) -> String { String(repeating: " ", count: max(0, n - t.count)) + t }
    print(pad("scenario", 34) + rpad("mediana", 10) + rpad("95°", 10) + rpad("peggiore", 10)
          + rpad("CPU", 9) + rpad("draw", 7) + rpad("triangoli", 12))

    struct Scenario {
        var name: String
        var systems: Set<AnatomySystem>
        var transparent = false
        var closeUp = false
    }
    let scenarios: [Scenario] = [
        Scenario(name: "scheletro + muscoli (default)", systems: AnatomySystem.defaultVisible),
        Scenario(name: "tutti i sistemi", systems: Set(AnatomySystem.allCases)),
        Scenario(name: "tutti, muscoli trasparenti", systems: Set(AnatomySystem.allCases), transparent: true),
        Scenario(name: "ravvicinato (LOD pieno)", systems: Set(AnatomySystem.allCases), closeUp: true),
    ]
    var worstMedian = 0.0
    for sc in scenarios {
        let scene = AnatomyScene(pack: pack, visibleSystems: sc.systems)
        if sc.transparent {
            scene.systemOpacity[.muscular] = 0.3
            scene.systemOpacity[.integument] = 0.25
        }
        let renderer = try AnatomyRenderer(pack: pack, scene: scene)
        renderer.frameAll(aspect: aspect, animated: false)
        if sc.closeUp {
            // Inquadratura stretta sul torace: nessuna struttura passa a
            // un livello di dettaglio ridotto.
            renderer.camera.distance = pack.radius * 0.35
            renderer.camera.target = pack.center + SIMD3<Float>(0, pack.radius * 0.45, 0)
        }
        let r = renderer.benchmark(width: width, height: height, frames: frames)
        worstMedian = max(worstMedian, r.p95MS)
        print(pad(sc.name, 34)
              + rpad(String(format: "%.2f ms", r.medianMS), 10)
              + rpad(String(format: "%.2f ms", r.p95MS), 10)
              + rpad(String(format: "%.2f ms", r.worstMS), 10)
              + rpad(String(format: "%.2f ms", r.cpuMedianMS), 9)
              + rpad("\(r.drawCalls)", 7)
              + rpad(humanCount(r.triangles), 12))
    }

    // Selezione: costo di un clic e di un passaggio del cursore.
    let scene = AnatomyScene(pack: pack, visibleSystems: Set(AnatomySystem.allCases))
    let renderer = try AnatomyRenderer(pack: pack, scene: scene)
    renderer.frameAll(aspect: aspect, animated: false)
    let drawable = SIMD2<Float>(Float(width), Float(height))
    print("\nSelezione (picking GPU)")
    for (label, point) in [("centro del torace", SIMD2<Float>(Float(width) / 2, Float(height) * 0.38)),
                           ("coscia", SIMD2<Float>(Float(width) / 2 - Float(width) / 22, Float(height) * 0.66)),
                           ("sfondo vuoto", SIMD2<Float>(Float(width) * 0.12, Float(height) * 0.5))] {
        let r = renderer.benchmarkPick(atPixel: point, drawableSize: drawable)
        let name = r.hit.map { "\(pack.name(of: $0))" } ?? "nessuna struttura"
        print("  " + pad(label, 20)
              + rpad(String(format: "%.2f ms", r.medianMS), 9)
              + rpad("\(r.structures)", 5) + " strutture, "
              + rpad(humanCount(r.triangles), 8) + " triangoli   → " + name)
    }
    let budget = 1000.0 / 60
    print("\nMargine a 60 FPS (" + String(format: "%.2f", budget) + " ms per frame): 95° percentile peggiore "
          + String(format: "%.2f", worstMedian) + " ms → "
          + (worstMedian < budget ? "rientra" : "NON rientra"))
}

/// `a3dtool pick-test`
func runPickTest() throws {
    guard let id = resolveDatasetID(args) else { print("Nessun dataset."); exit(1) }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let scene = AnatomyScene(pack: pack, visibleSystems: Set(AnatomySystem.allCases))
    let width = Int(args.flags["width"] ?? "1400") ?? 1400
    let height = Int(args.flags["height"] ?? "1800") ?? 1800
    let aspect = Float(width) / Float(height)
    let drawable = SIMD2<Float>(Float(width), Float(height))
    let renderer = try AnatomyRenderer(pack: pack, scene: scene)

    func cell(_ t: String, _ n: Int) -> String {
        t.count >= n ? t + " " : t + String(repeating: " ", count: n - t.count)
    }

    // Prova di andata e ritorno: si proiettano sullo schermo punti che
    // stanno davvero sulla superficie della struttura (vertici della mesh)
    // e si verifica che il clic in quel punto restituisca quella struttura.
    // Il centro geometrico non va bene: in un osso curvo come una costa
    // cade nel vuoto.
    let sampleCount = Int(args.flags["samples"] ?? "120") ?? 120
    let step = max(1, pack.structureCount / sampleCount)
    var exact = 0, tested = 0
    var failures: [String] = []

    for index in stride(from: 0, to: pack.structureCount, by: step) {
        scene.isolate([index])
        scene.selected = []
        renderer.frameStructures([index], aspect: aspect, animated: false)
        let rec = pack.structures[index]
        let vertices = pack.vertices
        let first = Int(rec.vertexStart)
        let count = Int(rec.vertexCount)
        guard count > 8 else { continue }

        // Si sceglie il vertice più vicino alla telecamera, il più lontano
        // dal bordo della sagoma: è il punto più rappresentativo da colpire.
        let camPos = renderer.camera.position
        var bestIndex = first
        var bestDistance = Float.greatestFiniteMagnitude
        for k in stride(from: first, to: first + count, by: max(1, count / 400)) {
            let d = simd_distance_squared(vertices[k].position, camPos)
            if d < bestDistance { bestDistance = d; bestIndex = k }
        }
        let surfacePoint = vertices[bestIndex].position
        guard let projected = renderer.camera.project(surfacePoint, viewSize: drawable) else { continue }
        tested += 1
        let hit = renderer.pick(atPixel: SIMD2(projected.x, projected.y), drawableSize: drawable)
        if hit == index {
            exact += 1
        } else {
            let got = hit.map { pack.name(of: $0) } ?? "nessuna struttura"
            failures.append("\(pack.name(of: index)) → \(got)")
        }
    }
    scene.clearIsolation()
    print("Selezione, prova di andata e ritorno su \(tested) strutture isolate")
    print("  punto cliccato = vertice della superficie più vicino alla telecamera")
    print("  corrispondenza esatta: \(exact)/\(tested) (\(tested > 0 ? exact * 100 / tested : 0)%)")
    if !failures.isEmpty {
        print("  casi non esatti:")
        for f in failures.prefix(args.bools.contains("full") ? 200 : 10) { print("      \(f)") }
    }

    // Scena di default (scheletro e muscoli): si punta il vertice più
    // vicino alla telecamera di strutture note e si guarda cosa viene
    // selezionato. Ciò che sta davanti vince, come in un atlante reale.
    scene.visibleSystems = AnatomySystem.defaultVisible
    renderer.frameAll(aspect: aspect, animated: false)
    if let v = args.flags["view"], let preset = OrbitCamera.Preset(rawValue: v) {
        renderer.apply(preset: preset, animated: false)
    }
    let landmarks = ["skull", "mandible", "body of sternum", "right femur", "left humerus",
                     "right patella", "right gluteus maximus", "left soleus", "heart",
                     "right lung", "liver", "right kidney"]
    print("\nScena di default (scheletro + muscoli): struttura colpita puntando")
    print("  " + cell("bersaglio", 26) + cell("selezionato", 34) + "sistema")
    for name in landmarks {
        let hits = db.search(name, limit: 12)
        guard let target = hits.first(where: { $0.nameEN.lowercased() == name })?.meshIndex
                ?? hits.first(where: { $0.meshIndex != nil })?.meshIndex else { continue }
        let rec = pack.structures[target]
        let camPos = renderer.camera.position
        var best = Int(rec.vertexStart)
        var bestD = Float.greatestFiniteMagnitude
        for k in stride(from: Int(rec.vertexStart), to: Int(rec.vertexStart) + Int(rec.vertexCount),
                        by: max(1, Int(rec.vertexCount) / 300)) {
            let d = simd_distance_squared(pack.vertices[k].position, camPos)
            if d < bestD { bestD = d; best = k }
        }
        guard let projected = renderer.camera.project(pack.vertices[best].position, viewSize: drawable)
        else { continue }
        let hit = renderer.pick(atPixel: SIMD2(projected.x, projected.y), drawableSize: drawable)
        let hitName = hit.map { i -> String in
            db.structure(conceptID: pack.conceptID(of: i))?.displayName ?? pack.name(of: i)
        } ?? "nessuna struttura"
        let hitSystem = hit.map { scene.system(of: $0).italianName } ?? "—"
        print("  " + cell(name, 26) + cell(hitName, 34) + hitSystem)
    }
}

/// Anteprime 640×480 di ogni struttura, isolata e di fronte, con i suoi
/// colori (senza la tinta della selezione): le usano il server MCP e le
/// anteprime dei link. Un solo processo per tutte.
/// `a3dtool previews`
func runPreviews() throws {
    guard let outDir = args.url("out"), let id = resolveDatasetID(args) else { usage() }
    let onlyMissing = args.bools.contains("only-missing")
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    let scene = AnatomyScene(pack: pack, visibleSystems: Set(AnatomySystem.allCases))
    applyAtlasDetails(scene, db: db, dataset: id)
    let renderer = try AnatomyRenderer(pack: pack, scene: scene)
    renderer.isDarkBackground = true
    let width = 640, height = 480
    var done = 0, skipped = 0
    for s in db.allStructures() {
        guard let mi = s.meshIndex else { continue }
        let url = outDir.appendingPathComponent("\(s.conceptID).jpg")
        if onlyMissing && FileManager.default.fileExists(atPath: url.path) { skipped += 1; continue }
        scene.isolate([mi])
        renderer.camera = OrbitCamera()
        renderer.frameStructures([mi], aspect: Float(width) / Float(height), animated: false)
        guard let image = renderer.renderImage(width: width, height: height),
              let data = NSBitmapImageRep(cgImage: image)
                .representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { continue }
        try data.write(to: url)
        done += 1
        if done % 200 == 0 { print("  \(done) anteprime…") }
    }
    print("✓ \(done) anteprime scritte in \(outDir.path)" + (skipped > 0 ? " (\(skipped) già presenti)" : ""))
}

#endif
