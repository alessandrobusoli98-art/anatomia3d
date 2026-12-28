#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Argomenti, messaggi e funzioni condivise dai comandi di a3dtool.

struct Args {
    var positional: [String] = []
    var flags: [String: String] = [:]
    var bools: Set<String> = []

    init(_ argv: [String]) {
        var i = 0
        while i < argv.count {
            let a = argv[i]
            if a.hasPrefix("--") {
                let key = String(a.dropFirst(2))
                if i + 1 < argv.count && !argv[i + 1].hasPrefix("--") {
                    flags[key] = argv[i + 1]; i += 2
                } else {
                    bools.insert(key); i += 1
                }
            } else {
                positional.append(a); i += 1
            }
        }
    }
    func url(_ key: String) -> URL? {
        flags[key].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    }
}

func usage() -> Never {
    print("""
    a3dtool — strumenti dataset di Anatomy 3D Pro

    USO
      a3dtool import-bodyparts3d --metadata <dir> --obj <dir> [--id <dataset>] [--no-lod] [--report <file.tsv>]
      a3dtool import --input <file|dir> --id <dataset> --name <nome> --license <licenza> \\
                     --attribution <testo> --source <url> [--units-per-mm <n>] [--weld <tolleranza>]
      a3dtool list
      a3dtool info [--id <dataset>]
      a3dtool search <testo> [--id <dataset>] [--limit <n>]
      a3dtool structure <FMAxxxxx> [--id <dataset>]
      a3dtool verify [--id <dataset>]
      a3dtool audit [--id <dataset>] [--full]
      a3dtool bench [--id <dataset>] [--width <px>] [--height <px>] [--frames <n>]
      a3dtool pick-test [--id <dataset>] [--view <preset>] [--systems …] [--out <file.png>]
      a3dtool export-gltf --out <file.glb> [--structure <FMA>] [--system <nome,nome,…>] [--all] [--district <id>]
                          [--lod <0-2>] [--world] [--triangle-budget <n>]
                          [--full-under <n>] [--full-for <FMA,…>] [--exclude <FMA,…>] [--id <dataset>]
      a3dtool relod [--id <dataset>] [--out <file.a3dpack>]
      a3dtool import-attachments --input <file.json> [--id <dataset>]
      a3dtool import-structures --input <file.json> [--id <dataset>] [--dry-run]
      a3dtool smooth-normals --structures <FMA,…> [--iterations <n>] [--id <dataset>]
      a3dtool split-tendons [--id <dataset>] [--dry-run]
      a3dtool refresh-manifest [--id <dataset>] [--attribution <testo>] [--note <testo>]
      a3dtool lod-explain <FMAxxxxx> [--id <dataset>]
      a3dtool districts [--id <dataset>] [--out <file.json>]
      a3dtool full-detail [--id <dataset>] [--out <file.json>] [--ratio <n>]
      a3dtool junctions [--id <dataset>] [--out <file.json>]
      a3dtool bridge-tendons --input <coppie.json> --out <file.json> [--id <dataset>]
      a3dtool prune-duplicates --structure <id> --members <id,…> [--dry-run] [--id <dataset>]
      a3dtool sheet-wrap --input <lamine.json> --out <file.json> [--id <dataset>]
      a3dtool reindex-search [--id <dataset>]
      a3dtool previews --out <cartella> [--only-missing] [--id <dataset>]
      a3dtool fetch-dataset [--id <dataset>] [--catalog <url>]
      a3dtool pack-dataset [--id <dataset>] [--out <dir>] [--revision <n>] [--base-url <url>] \\
                           [--min-app-version <v>] [--signing-key <file>]
                           [--app-version <v> --app-dmg <file> [--app-build <n>]]
      a3dtool catalog-keygen [--key <file>]
      a3dtool sign-catalog [--catalog <file>] [--signing-key <file>]
      a3dtool export-open-models --out <dir> [--id <dataset>]
      a3dtool export-web --out <dir> [--lod <0-2>] [--id <dataset>] [--limit <n>]
      a3dtool render --out <file.png> [--id <dataset>] [--width <px>] [--height <px>]
                     [--view anterior|posterior|left|right|superior|inferior]
                     [--systems scheletro,muscoli,…] [--structure <FMAxxxxx>] [--isolate]
                     [--explode <0-1>] [--clip sagittal|transverse|frontal --clip-offset <mm>]
                     [--light|--dark] [--benchmark <frame>]

    I percorsi dei dataset installati stanno in
      \(AppPaths.datasetsDirectory.path)
    """)
    exit(2)
}

/// Asse delle fibre e piani di giunzione per struttura, per gli extra dei
/// modelli glTF: la stessa resa dell'app, sul sito. I tendini prendono
/// l'asse del proprio muscolo, così la grana continua attraverso il taglio.
func renderExtras(pack: MeshPack, db: AnatomyDB, dataset: String)
    -> (axes: [Int: SIMD3<Float>], junctions: [Int: [SIMD4<Float>]]) {
    var axes: [Int: SIMD3<Float>] = [:]
    var junctions: [Int: [SIMD4<Float>]] = [:]
    let all = db.allStructures()
    for s in all where [.muscular, .tendon, .ligament].contains(s.system) {
        if let mi = s.meshIndex, let a = pack.principalAxis(ofStructure: mi) { axes[mi] = a }
    }
    for t in all where t.system == .tendon {
        if let ti = t.meshIndex,
           let m = db.related(to: t.conceptID).first(where: { $0.kind == .partOf && !$0.incoming }),
           let mi = db.structure(conceptID: m.conceptID)?.meshIndex, let a = axes[mi] { axes[ti] = a }
    }
    if let map = JunctionMap.load(dataset: dataset) {
        for s in all {
            guard let mi = s.meshIndex, let planes = map.entries[s.conceptID] else { continue }
            junctions[mi] = planes.prefix(2).compactMap { $0.count == 4 ? SIMD4($0[0], $0[1], $0[2], $0[3]) : nil }
        }
    }
    return (axes, junctions)
}

/// «2d distal phalanx» → «falange distale del 2º dito», per i nomi italiani
/// delle linguette tendinee verso le dita.
func italianPhalanx(_ en: String) -> String {
    let ord = ["1st": "1º", "2d": "2º", "2nd": "2º", "3d": "3º", "3rd": "3º", "4th": "4º", "5th": "5º"]
    let part = ["distal": "distale", "middle": "media", "proximal": "prossimale"]
    let words = en.lowercased().split(separator: " ").map(String.init)
    guard words.count >= 3, let o = ord[words[0]], let p = part[words[1]], words[2].hasPrefix("phalan") else { return en }
    return "falange \(p) del \(o) dito"
}

/// Colori, materiali, dettaglio pieno dei fogli, giunzioni e grana degli
/// organi: la stessa preparazione della scena che fa l'app all'apertura.
func applyAtlasDetails(_ scene: AnatomyScene, db: AnatomyDB, dataset id: String) {
    for (pattern, color) in AnatomyDetails.colors {
        for index in db.meshIndices(nameLike: [pattern]) { scene.colorOverrides[index] = color }
    }
    scene.skinSurface = Set(db.meshIndices(nameLike: AnatomyDetails.skinSurface))
    let full = FullDetailList.load(dataset: id)
    scene.fullDetail = Set(db.allStructures().compactMap { full.contains($0.conceptID) ? $0.meshIndex : nil })
    if let map = JunctionMap.load(dataset: id) {
        var tendonOf: [Int: Int] = [:]
        for t in db.allStructures() where t.system == .tendon {
            if let ti = t.meshIndex,
               let m = db.related(to: t.conceptID).first(where: { $0.kind == .partOf && !$0.incoming }),
               let mi = db.structure(conceptID: m.conceptID)?.meshIndex { tendonOf[ti] = mi }
        }
        scene.loadJunctions(map, tendonOf: tendonOf)
    }
    for (pattern, speckle, vessel) in AnatomyDetails.organGrain {
        for index in db.meshIndices(nameLike: [pattern]) { scene.organGrain[index] = SIMD2(speckle, vessel) }
    }
    for (pattern, material) in AnatomyDetails.materials {
        for index in db.meshIndices(nameLike: [pattern]) { scene.materialOverrides[index] = material }
    }
    for index in db.meshIndices(nameLike: ["%cornea"]) {
        scene.setOpacity(AnatomyDetails.corneaOpacity, for: index)
    }
}

func shortHash(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(String(format: "%016llX", h).prefix(6))
}

func progressPrinter() -> (ImportProgress) -> Void {
    var last = ""
    return { p in
        let pct = Int(p.fraction * 100)
        let line = "[\(String(format: "%3d", pct))%] \(p.message)"
        if line != last {
            FileHandle.standardError.write(("\r" + line + String(repeating: " ", count: max(0, 70 - line.count))).data(using: .utf8)!)
            last = line
        }
    }
}

func resolveDatasetID(_ args: Args) -> String? {
    if let id = args.flags["id"] { return id }
    let installed = DatasetManifest.installed()
    if let last = Preferences.shared.lastDatasetID.isEmpty ? nil : Preferences.shared.lastDatasetID,
       installed.contains(where: { $0.id == last }) { return last }
    return installed.first?.id
}

func humanCount(_ n: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "it_IT")
    return f.string(from: NSNumber(value: n)) ?? String(n)
}



/// Esegue un lavoro asincrono da un contesto sincrono: la CLI non ha un
/// ciclo di esecuzione proprio.
func runBlocking<T>(_ work: @escaping () async throws -> T) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    var result: Result<T, Error>!
    Task {
        do { result = .success(try await work()) }
        catch { result = .failure(error) }
        semaphore.signal()
    }
    semaphore.wait()
    return try result.get()
}


/// Stato dell'avanzamento condiviso fra la callback del download e la CLI.
final class FetchProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var lastPercent = -1
    private var message: String?

    /// Vero quando la percentuale è cambiata e vale la pena riscrivere la riga.
    func note(percent: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard percent != lastPercent else { return false }
        lastPercent = percent
        return true
    }
    func fail(_ m: String) { lock.lock(); message = m; lock.unlock() }
    var failure: String? { lock.lock(); defer { lock.unlock() }; return message }
}

struct Fail: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

func directorySize(_ url: URL) -> Int64 {
    guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
    var total: Int64 = 0
    for case let f as URL in e {
        total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    return total
}

#endif

/// Copia di un file di dati derivati accanto all'atlante installato: le app
/// la leggono prima di quella nel proprio bundle, e `pack-dataset` la mette
/// nell'archivio. Con `--out` si sta provando: l'atlante resta com'è.
func writeBesideAtlas(_ data: Data, named name: String, dataset id: String, unless skip: Bool) throws {
    guard !skip else { return }
    let url = AppPaths.datasetDirectory(id).appendingPathComponent(name)
    try data.write(to: url, options: .atomic)
    print("  copia accanto all'atlante: \(url.path)")
}

/// Firma il catalogo con la chiave privata (`--signing-key`, altrimenti quella
/// predefinita) e controlla che la firma si verifichi con la chiave pubblica
/// incorporata nell'app: una firma che l'app rifiuterebbe è un errore qui.
func signPublishedCatalog(_ catalogURL: URL, args: Args, required: Bool = false) throws {
    let keyURL = args.url("signing-key") ?? CatalogSignature.defaultPrivateKeyURL
    guard FileManager.default.fileExists(atPath: keyURL.path) else {
        if required { throw Fail("Chiave di firma assente: \(keyURL.path)") }
        print("⚠︎ catalogo NON firmato: chiave assente in \(keyURL.path). Le app 1.0.6+ rifiuteranno questo catalogo.")
        return
    }
    let sigURL = try CatalogSignature.signFile(catalogURL, privateKeyURL: keyURL)
    let signature = try String(contentsOf: sigURL, encoding: .utf8)
    guard CatalogSignature.isValid(signature, for: try Data(contentsOf: catalogURL)) else {
        throw Fail("La firma non si verifica con la chiave pubblica dell'app: chiave sbagliata?")
    }
    print("✓ catalogo firmato: \(sigURL.lastPathComponent)")
}
