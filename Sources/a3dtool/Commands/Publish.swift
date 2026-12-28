#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Archivio, catalogo firmato e download: comandi di a3dtool.

/// Prepara l'archivio distribuibile del dataset e il catalogo che le app
/// scaricano al primo avvio.
/// `a3dtool pack-dataset`
func runPackDataset() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let outDir = args.url("out") ?? URL(fileURLWithPath: "web/public/dl", isDirectory: true)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

    guard let manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        throw Fail("Manifest illeggibile per il dataset \(id).")
    }
    // La lettura corregge la licenza dei manifest vecchi: l'archivio deve
    // portare con sé la stessa dichiarazione del catalogo.
    try manifest.write(to: AppPaths.manifestURL(dataset: id))
    let revision = args.flags["revision"] ?? "1"
    let archiveName = "\(id)-r\(revision).\(DatasetArchive.fileExtension)"
    let archiveURL = outDir.appendingPathComponent(archiveName)
    let baseURL = args.flags["base-url"] ?? "https://anatomia3d.app/dl"

    let source = AppPaths.datasetDirectory(id)
    let installedBytes = directorySize(source)
    print("Compressione di \(id) (\(humanCount(Int(installedBytes / 1_048_576))) MB)…")
    let result = try DatasetArchive.create(from: source, to: archiveURL)
    print("  archivio   \(archiveName)")
    print("  dimensione \(humanCount(Int(result.bytes / 1_048_576))) MB "
          + String(format: "(%.0f%% dell'originale)", Double(result.bytes) / Double(installedBytes) * 100))
    print("  sha256     \(result.sha256)")

    var catalog = DatasetCatalog(formatVersion: 1, datasets: [], macApp: nil)
    let catalogURL = outDir.appendingPathComponent("catalog.json")
    if let existing = try? Data(contentsOf: catalogURL),
       let decoded = try? JSONDecoder().decode(DatasetCatalog.self, from: existing) {
        catalog = decoded
    }
    let entry = DatasetCatalog.Entry(
        id: id,
        displayName: manifest.displayName,
        version: manifest.version,
        archive: "\(baseURL)/\(archiveName)",
        archiveBytes: result.bytes,
        installedBytes: installedBytes,
        sha256: result.sha256,
        structureCount: manifest.structureCount,
        triangleCount: manifest.triangleCount,
        license: manifest.license,
        attribution: manifest.attribution,
        sourceURL: manifest.sourceURL,
        notes: manifest.notes,
        packFormat: Int(PackFormat.version),
        // --min-app-version: da indicare quando l'atlante richiede funzioni
        // che le versioni precedenti dell'app non hanno.
        minAppVersion: args.flags["min-app-version"])
    catalog.datasets.removeAll { $0.id == id }
    catalog.datasets.append(entry)
    catalog.datasets.sort { $0.structureCount > $1.structureCount }

    // Le informazioni sull'app desktop arrivano dallo script di packaging.
    if let version = args.flags["app-version"], let dmg = args.flags["app-dmg"] {
        let dmgURL = URL(fileURLWithPath: dmg)
        let bytes = (try? FileManager.default.attributesOfItem(atPath: dmgURL.path)[.size] as? NSNumber)?
            .flatMap { Int64(truncating: $0) } ?? 0
        catalog.macApp = DatasetCatalog.AppRelease(
            version: version,
            build: args.flags["app-build"] ?? "",
            download: "\(baseURL)/\(dmgURL.lastPathComponent)",
            bytes: bytes,
            minimumSystem: args.flags["app-minimum"] ?? "macOS 15",
            notes: args.flags["app-notes"] ?? "")
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(catalog).write(to: catalogURL, options: .atomic)
    print("  catalogo   \(catalogURL.path)")

    // Riletto e riverificato: il catalogo pubblicato deve corrispondere al file.
    let check = try JSONDecoder().decode(DatasetCatalog.self, from: Data(contentsOf: catalogURL))
    guard let packed = check.datasets.first(where: { $0.id == id }),
          packed.sha256 == result.sha256 else {
        throw Fail("Il catalogo scritto non corrisponde all'archivio.")
    }
    print("✓ catalogo coerente con l'archivio (\(check.datasets.count) dataset)")
    try signPublishedCatalog(catalogURL, args: args)
}

/// Scarica e installa un dataset dal catalogo pubblicato: è lo stesso
/// percorso di codice che l'app esegue al primo avvio.
/// `a3dtool fetch-dataset`
func runFetchDataset() throws {
    let catalogURL = args.flags["catalog"].flatMap { URL(string: $0) } ?? DatasetCatalog.url
    print("Catalogo: \(catalogURL.absoluteString)")
    let catalog = try runBlocking { try await DatasetCatalog.load(from: catalogURL) }
    guard !catalog.datasets.isEmpty else { throw Fail("Il catalogo non elenca dataset.") }
    let wanted = args.flags["id"]
    guard let entry = wanted.flatMap({ id in catalog.datasets.first { $0.id == id } }) ?? catalog.datasets.first else {
        throw Fail("Dataset \(wanted ?? "") assente dal catalogo.")
    }
    print("Dataset:  \(entry.displayName) — \(humanCount(entry.structureCount)) strutture")
    print("Archivio: \(entry.archive)")
    print("          \(humanCount(Int(entry.archiveBytes / 1_048_576))) MB da scaricare, "
          + "\(humanCount(Int(entry.installedBytes / 1_048_576))) MB installati")

    let semaphore = DispatchSemaphore(value: 0)
    let progress = FetchProgress()
    let download = DatasetDownload(entry: entry) { stage in
        switch stage {
        case .downloading(let received, let total):
            let pct = total > 0 ? Int(Double(received) / Double(total) * 100) : 0
            if progress.note(percent: pct) {
                FileHandle.standardError.write("\r[\(String(format: "%3d", pct))%] download".data(using: .utf8)!)
            }
        case .verifying:
            FileHandle.standardError.write("\r[ 93%] verifica SHA-256   ".data(using: .utf8)!)
        case .installing:
            FileHandle.standardError.write("\r[ 97%] installazione      ".data(using: .utf8)!)
        case .done:
            FileHandle.standardError.write("\r[100%] completato         \n".data(using: .utf8)!)
            semaphore.signal()
        case .failed(let message):
            progress.fail(message)
            semaphore.signal()
        case .preparing:
            break
        }
    }
    download.start()
    semaphore.wait()
    if let message = progress.failure { throw Fail(message) }

    guard let installed = DatasetManifest.read(from: AppPaths.manifestURL(dataset: entry.id)) else {
        throw Fail("Dataset installato ma manifest illeggibile.")
    }
    // Prova vera: si aprono pack e database come fa l'app.
    let checkPack = try MeshPack(url: AppPaths.packURL(dataset: entry.id))
    let checkDB = try AnatomyDB(url: AppPaths.databaseURL(dataset: entry.id))
    print("✓ installato in \(AppPaths.datasetDirectory(entry.id).path)")
    print("  manifest   \(installed.displayName) \(installed.version)")
    print("  pack       \(humanCount(checkPack.structures.count)) strutture, "
          + "\(humanCount(checkPack.triangleCount)) triangoli")
    print("  database   \(humanCount(checkDB.counts().values.reduce(0, +))) strutture classificate")
    guard checkPack.structures.count == installed.structureCount else {
        throw Fail("Il pack installato contiene \(checkPack.structures.count) strutture, "
                   + "il manifest ne dichiara \(installed.structureCount).")
    }
}

/// `a3dtool refresh-manifest`
func runRefreshManifest() throws {
    // Dopo un'aggiunta al pack i conteggi del manifest non corrispondono
    // più: qui si ricalcolano dal pack e dal database, che sono la fonte.
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    guard var manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id)) else {
        throw Fail("Manifest illeggibile.")
    }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id), readOnly: true)
    manifest.structureCount = pack.structureCount
    manifest.triangleCount = pack.triangleCount
    manifest.vertexCount = pack.vertexCount
    var counts: [String: Int] = [:]
    for (system, n) in db.counts() { counts[String(system.rawValue)] = n }
    manifest.systemCounts = counts
    if let extra = args.flags["attribution"] { manifest.attribution = extra }
    if let note = args.flags["note"], !manifest.notes.contains(note) {
        manifest.notes += (manifest.notes.isEmpty ? "" : " ") + note
    }
    try manifest.write(to: AppPaths.manifestURL(dataset: id))
    print("✓ manifest aggiornato: \(manifest.structureCount) strutture, \(humanCount(manifest.triangleCount)) triangoli")
}

/// Crea la coppia di chiavi con cui si firma il catalogo. La privata resta
/// fuori dal progetto; la pubblica va in CatalogSignature.publicKeyBase64.
/// `a3dtool catalog-keygen`
func runCatalogKeygen() throws {
    let keyURL = args.url("key") ?? CatalogSignature.defaultPrivateKeyURL
    guard !FileManager.default.fileExists(atPath: keyURL.path) else {
        throw Fail("Esiste già una chiave in \(keyURL.path): non la sovrascrivo.")
    }
    let pair = CatalogSignature.makeKeyPair()
    try FileManager.default.createDirectory(at: keyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: keyURL.path, contents: Data((pair.privateKey + "\n").utf8),
                                   attributes: [.posixPermissions: 0o600])
    print("Chiave privata: \(keyURL.path) (permessi 600, conservane una copia sicura)")
    print("Chiave pubblica: \(pair.publicKey)")
}

/// Firma (o rifirma) un catalogo già scritto.
/// `a3dtool sign-catalog`
func runSignCatalog() throws {
    let catalogURL = args.url("catalog") ?? URL(fileURLWithPath: "web/public/dl/catalog.json")
    try signPublishedCatalog(catalogURL, args: args, required: true)
}

#endif
