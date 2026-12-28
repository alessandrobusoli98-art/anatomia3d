import XCTest
@testable import AnatomyCore
@testable import AnatomyImport

/// L'archivio distribuibile è la strada con cui ogni utente riceve l'atlante:
/// se perde un byte, l'app si ritrova un pack corrotto da mmappare.
final class DatasetArchiveTests: XCTestCase {

    /// Un atlante minimo ma vero: l'installazione apre pack e database per
    /// verificarli prima di sostituire quello in uso.
    private func makeDataset(in dir: URL, packBytes: Int = 0) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let s: Float = 2
        let p: [SIMD3<Float>] = [SIMD3(-s, -s, -s), SIMD3(s, -s, -s), SIMD3(s, s, -s), SIMD3(-s, s, -s),
                                 SIMD3(-s, -s, s), SIMD3(s, -s, s), SIMD3(s, s, s), SIMD3(-s, s, s)]
        let i: [UInt32] = [0,2,1, 0,3,2, 4,5,6, 4,6,7, 0,5,4, 0,1,5, 1,6,5, 1,2,6, 2,7,6, 2,3,7, 3,4,7, 3,0,4]
        let builder = MeshPackBuilder()
        builder.add(.init(conceptID: "FMA24474", name: "right femur", system: .skeletal, region: .lowerLimb,
                          laterality: .right, positions: p,
                          normals: MeshGeometry.computeNormals(positions: p, indices: i), lodIndices: [i]))
        try builder.write(to: dir.appendingPathComponent("geometry.a3dpack"), datasetName: "Prova", attribution: "")
        do {
            let db = try AnatomyDB(url: dir.appendingPathComponent("anatomy.sqlite"))
            try db.createSchema()
            try db.insert(structures: [AnatomyStructure(conceptID: "FMA24474", meshIndex: 0, nameEN: "right femur")])
        }
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dir.appendingPathComponent("anatomy.sqlite").path + suffix) }
        try Data(#"{"id":"prova"}"#.utf8).write(to: dir.appendingPathComponent("manifest.json"))
    }

    func testArchiveRoundTripPreservesEveryByte() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source, packBytes: 512 * 1024)

        let archive = root.appendingPathComponent("atlante.a3dz")
        let made = try DatasetArchive.create(from: source, to: archive)
        XCTAssertGreaterThan(made.bytes, 0)
        XCTAssertEqual(made.sha256.count, 64)

        let destination = root.appendingPathComponent("installed", isDirectory: true)
        try DatasetArchive.install(archive: archive, into: destination, expecting: made.sha256)

        for name in DatasetArchive.requiredEntries {
            let before = try Data(contentsOf: source.appendingPathComponent(name))
            let after = try Data(contentsOf: destination.appendingPathComponent(name))
            XCTAssertEqual(before, after, "\(name) non è tornato identico")
        }
    }

    func testInstallRefusesAnArchiveWithTheWrongChecksum() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source, packBytes: 64 * 1024)
        let archive = root.appendingPathComponent("atlante.a3dz")
        _ = try DatasetArchive.create(from: source, to: archive)

        let destination = root.appendingPathComponent("installed", isDirectory: true)
        XCTAssertThrowsError(
            try DatasetArchive.install(archive: archive, into: destination,
                                       expecting: String(repeating: "0", count: 64))
        )
        // Un'installazione rifiutata non deve lasciare niente a metà.
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testInstallKeepsThePreviousDatasetWhenTheArchiveIsBroken() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("installed", isDirectory: true)
        try makeDataset(in: destination, packBytes: 16 * 1024)
        let marker = try Data(contentsOf: destination.appendingPathComponent("anatomy.sqlite"))

        let broken = root.appendingPathComponent("rotto.a3dz")
        try Data("non è un archivio".utf8).write(to: broken)
        XCTAssertThrowsError(
            try DatasetArchive.install(archive: broken, into: destination, expecting: nil))

        let after = try Data(contentsOf: destination.appendingPathComponent("anatomy.sqlite"))
        XCTAssertEqual(marker, after, "il dataset già installato è stato danneggiato")
    }

    /// L'indirizzo pubblicato è marcato immutabile: a parità di dataset
    /// l'archivio deve uscire identico, o chi ce l'ha già in cache fallirebbe
    /// la verifica della firma dopo una ripubblicazione.
    func testArchiveIsReproducible() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source, packBytes: 128 * 1024)

        let first = try DatasetArchive.create(from: source, to: root.appendingPathComponent("a.a3dz"))
        // Si tocca la data dei file sorgente: non deve entrare nell'archivio.
        for name in DatasetArchive.requiredEntries {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)],
                                                  ofItemAtPath: source.appendingPathComponent(name).path)
        }
        let second = try DatasetArchive.create(from: source, to: root.appendingPathComponent("b.a3dz"))

        XCTAssertEqual(first.sha256, second.sha256,
                       "due compressioni dello stesso dataset hanno dato firme diverse")
        XCTAssertEqual(first.bytes, second.bytes)
    }

    func testVersionComparison() {
        XCTAssertTrue(DatasetCatalog.isNewer("1.0.1", than: "1.0.0"))
        XCTAssertTrue(DatasetCatalog.isNewer("1.1", than: "1.0.9"))
        XCTAssertTrue(DatasetCatalog.isNewer("2.0.0", than: "1.9.9"))
        XCTAssertFalse(DatasetCatalog.isNewer("1.0.0", than: "1.0.0"))
        XCTAssertFalse(DatasetCatalog.isNewer("1.0.0", than: "1.0.1"))
        XCTAssertFalse(DatasetCatalog.isNewer("", than: "1.0.0"))
    }

    /// L'id del catalogo diventa una cartella in Application Support: una voce
    /// con «..» o senza impronta non deve mai arrivare all'installazione.
    func testCatalogRejectsUnsafeEntries() throws {
        let sha = String(repeating: "ab", count: 32)
        func entry(id: String, sha256: String = sha, archive: String = "https://anatomia3d.app/dl/x.a3dz") -> DatasetCatalog.Entry {
            DatasetCatalog.Entry(id: id, displayName: "x", version: "1", archive: archive,
                                 archiveBytes: 1, installedBytes: 1, sha256: sha256,
                                 structureCount: 1, triangleCount: 1, license: "", attribution: "",
                                 sourceURL: "", notes: "")
        }
        XCTAssertTrue(entry(id: "bodyparts3d-4.0").isInstallable)
        XCTAssertFalse(entry(id: "../../Developer").isInstallable)
        XCTAssertFalse(entry(id: "a/b").isInstallable)
        XCTAssertFalse(entry(id: "a..b").isInstallable)
        XCTAssertFalse(entry(id: ".hidden").isInstallable)
        XCTAssertFalse(entry(id: "").isInstallable)
        XCTAssertFalse(entry(id: "Maiuscole").isInstallable)
        XCTAssertFalse(entry(id: "ok", sha256: "").isInstallable)
        XCTAssertFalse(entry(id: "ok", sha256: "zz").isInstallable)
        XCTAssertFalse(entry(id: "ok", archive: "http://anatomia3d.app/dl/x.a3dz").isInstallable)

        // Compatibilità: formato del pack e versione minima dell'app.
        var future = entry(id: "ok")
        XCTAssertTrue(future.isCompatible(appVersion: "1.0.6"))
        future.packFormat = Int(PackFormat.version) + 1
        XCTAssertFalse(future.isCompatible(appVersion: "1.0.6"))
        future.packFormat = Int(PackFormat.version)
        future.minAppVersion = "1.1.0"
        XCTAssertFalse(future.isCompatible(appVersion: "1.0.6"))
        XCTAssertTrue(future.isCompatible(appVersion: "1.1.0"))

        // Il catalogo pubblicato deve superare la stessa verifica.
        let published = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("web/public/dl/catalog.json")
        let catalog = try JSONDecoder().decode(DatasetCatalog.self, from: Data(contentsOf: published))
        XCTAssertFalse(catalog.datasets.isEmpty)
        for d in catalog.datasets { XCTAssertTrue(d.isInstallable, "voce pubblicata non valida: \(d.id)") }
    }

    /// Un aggiornamento dell'atlante sostituisce il database intero, ma
    /// segnalibri, note e viste salvate sono dell'utente: devono passare nel
    /// nuovo. E l'impronta dell'archivio va registrata, perché è quella che
    /// l'app confronta con il catalogo per sapere se c'è un atlante più recente.
    func testUpdateKeepsBookmarksNotesAndSavedViews() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-update-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // Atlante installato, con i dati dell'utente.
        let installed = root.appendingPathComponent("installed", isDirectory: true)
        try makeDataset(in: installed, packBytes: 64 * 1024)
        do {
            let old = try AnatomyDB(url: installed.appendingPathComponent("anatomy.sqlite"))
            _ = old.toggleBookmark("FMA24474")
            old.setNote("ripassare le inserzioni", for: "FMA24474")
            _ = old.saveView(name: "Ginocchio", payload: "{}")
        }
        XCTAssertNil(DatasetArchive.installedSHA256(of: installed))

        // Atlante nuovo, con il database vuoto di dati utente.
        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source, packBytes: 64 * 1024)
        let archive = root.appendingPathComponent("r10.a3dz")
        let made = try DatasetArchive.create(from: source, to: archive)
        try DatasetArchive.install(archive: archive, into: installed, expecting: made.sha256)

        let db = try AnatomyDB(url: installed.appendingPathComponent("anatomy.sqlite"), readOnly: true)
        XCTAssertEqual(db.bookmarks(), ["FMA24474"])
        XCTAssertEqual(db.note(for: "FMA24474"), "ripassare le inserzioni")
        XCTAssertEqual(db.savedViews().map(\.name), ["Ginocchio"])
        XCTAssertEqual(DatasetArchive.installedSHA256(of: installed), made.sha256)
    }

    /// Distretti, fogli al dettaglio pieno e giunzioni viaggiano con
    /// l'atlante quando ci sono; se mancano l'archivio si fa lo stesso.
    func testDerivedFilesTravelWithTheAtlas() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source, packBytes: 32 * 1024)
        let districts = Data(#"{"dataset":"prova","entries":{}}"#.utf8)
        try districts.write(to: source.appendingPathComponent("districts.json"))
        try Data("estraneo".utf8).write(to: source.appendingPathComponent("appunti.txt"))

        let archive = root.appendingPathComponent("atlante.a3dz")
        let made = try DatasetArchive.create(from: source, to: archive)
        let destination = root.appendingPathComponent("installed", isDirectory: true)
        try DatasetArchive.install(archive: archive, into: destination, expecting: made.sha256)

        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("districts.json")), districts)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("fulldetail.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("appunti.txt").path))
    }

    /// Un archivio con la firma giusta ma un pack illeggibile non deve
    /// prendere il posto dell'atlante che funziona.
    func testInstallRefusesAnAtlasThatDoesNotOpen() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("installed", isDirectory: true)
        try makeDataset(in: destination)
        let before = try Data(contentsOf: destination.appendingPathComponent("geometry.a3dpack"))

        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source)
        try Data("pack di un formato futuro".utf8).write(to: source.appendingPathComponent("geometry.a3dpack"))
        let archive = root.appendingPathComponent("futuro.a3dz")
        let made = try DatasetArchive.create(from: source, to: archive)

        XCTAssertThrowsError(try DatasetArchive.install(archive: archive, into: destination, expecting: made.sha256))
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("geometry.a3dpack")), before)
        XCTAssertNil(DatasetArchive.installedSHA256(of: destination))
    }

    /// L'archivio si prepara dall'atlante di chi lo pubblica: le sue note e
    /// i suoi segnalibri non devono arrivare agli utenti.
    func testArchiveLeavesOutThePublishersUserData() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source)
        do {
            let db = try AnatomyDB(url: source.appendingPathComponent("anatomy.sqlite"))
            db.setNote("appunto personale", for: "FMA24474")
            _ = db.toggleBookmark("FMA24474")
            _ = db.saveView(name: "mia", payload: "{}")
        }
        // L'app di chi pubblica ha già adottato i propri dati: la marcatura
        // non deve viaggiare con l'archivio.
        do {
            let atlas = try AnatomyDB(url: source.appendingPathComponent("anatomy.sqlite"))
            let store = try AnatomyDB.openUserStore(at: root.appendingPathComponent("userdata.sqlite"))
            try store.adoptUserData(fromAtlas: atlas)
            XCTAssertTrue(atlas.hasAdoptedUserData)
        }
        let archive = root.appendingPathComponent("pubblico.a3dz")
        let made = try DatasetArchive.create(from: source, to: archive)
        let destination = root.appendingPathComponent("installed", isDirectory: true)
        try DatasetArchive.install(archive: archive, into: destination, expecting: made.sha256)

        let installed = try AnatomyDB(url: destination.appendingPathComponent("anatomy.sqlite"))
        XCTAssertEqual(installed.userDataRowCount(), 0)
        XCTAssertFalse(installed.hasAdoptedUserData)
        XCTAssertEqual(installed.structureCount(), 1)
        // L'atlante di chi pubblica resta com'era.
        let original = try AnatomyDB(url: source.appendingPathComponent("anatomy.sqlite"))
        XCTAssertEqual(original.note(for: "FMA24474"), "appunto personale")
    }

    /// I dati scritti nell'atlante dalle versioni precedenti passano
    /// all'archivio personale una volta sola: un segnalibro tolto dopo non
    /// deve tornare, e un aggiornamento successivo non deve ricopiarlo.
    func testUserStoreAdoptsAtlasDataOnce() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let installed = root.appendingPathComponent("installed", isDirectory: true)
        try makeDataset(in: installed)
        let atlas = try AnatomyDB(url: installed.appendingPathComponent("anatomy.sqlite"))
        _ = atlas.toggleBookmark("FMA24474")
        atlas.setNote("vecchia", for: "FMA24474")
        _ = atlas.saveView(name: "Ginocchio", payload: "{}")

        let store = try AnatomyDB.openUserStore(at: root.appendingPathComponent("userdata.sqlite"))
        try store.adoptUserData(fromAtlas: atlas)
        XCTAssertEqual(store.bookmarks(), ["FMA24474"])
        XCTAssertEqual(store.note(for: "FMA24474"), "vecchia")
        XCTAssertEqual(store.savedViews().map(\.name), ["Ginocchio"])
        XCTAssertTrue(atlas.hasAdoptedUserData)

        // L'utente toglie il segnalibro; una seconda apertura non lo riporta.
        _ = store.toggleBookmark("FMA24474")
        try store.adoptUserData(fromAtlas: atlas)
        XCTAssertEqual(store.bookmarks(), [])
        XCTAssertEqual(store.savedViews().count, 1)

        // Aggiornamento dell'atlante: i dati già ceduti non passano al nuovo.
        let source = root.appendingPathComponent("source", isDirectory: true)
        try makeDataset(in: source)
        let archive = root.appendingPathComponent("r2.a3dz")
        let made = try DatasetArchive.create(from: source, to: archive)
        try DatasetArchive.install(archive: archive, into: installed, expecting: made.sha256)
        let fresh = try AnatomyDB(url: installed.appendingPathComponent("anatomy.sqlite"))
        XCTAssertEqual(fresh.userDataRowCount(), 0)
        try store.adoptUserData(fromAtlas: fresh)
        XCTAssertEqual(store.bookmarks(), [])
        XCTAssertEqual(store.note(for: "FMA24474"), "vecchia")
    }

    /// Una nota più recente nell'archivio personale non viene sovrascritta
    /// da una più vecchia rimasta nell'atlante.
    func testImportKeepsTheNewestNote() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let older = try AnatomyDB.openUserStore(at: root.appendingPathComponent("vecchio.sqlite"))
        older.setNote("prima stesura", for: "FMA1")
        Thread.sleep(forTimeInterval: 0.01)
        let store = try AnatomyDB.openUserStore(at: root.appendingPathComponent("userdata.sqlite"))
        store.setNote("versione nuova", for: "FMA1")
        try store.importUserData(from: older.url)
        XCTAssertEqual(store.note(for: "FMA1"), "versione nuova")
    }

    /// Il catalogo pubblicato deve portare una firma valida per la chiave
    /// incorporata nell'app, e qualsiasi modifica ai suoi byte la invalida.
    func testCatalogSignature() throws {
        let pair = CatalogSignature.makeKeyPair()
        let data = Data(#"{"formatVersion":1}"#.utf8)
        let sig = try CatalogSignature.sign(data, privateKeyBase64: pair.privateKey)
        XCTAssertTrue(CatalogSignature.isValid(sig, for: data, publicKeyBase64: pair.publicKey))
        XCTAssertFalse(CatalogSignature.isValid(sig, for: Data(#"{"formatVersion":2}"#.utf8), publicKeyBase64: pair.publicKey))
        XCTAssertFalse(CatalogSignature.isValid(sig, for: data))  // chiave dell'app diversa
        XCTAssertFalse(CatalogSignature.isValid("", for: data, publicKeyBase64: pair.publicKey))

        let dl = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("web/public/dl")
        let published = try Data(contentsOf: dl.appendingPathComponent("catalog.json"))
        let signature = try String(contentsOf: dl.appendingPathComponent("catalog.json.sig"), encoding: .utf8)
        XCTAssertTrue(CatalogSignature.isValid(signature, for: published),
                      "catalog.json.sig non corrisponde: rifirmare con a3dtool sign-catalog")
    }
}
