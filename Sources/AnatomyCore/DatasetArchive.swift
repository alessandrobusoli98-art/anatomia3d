import Foundation
import AppleArchive
import CryptoKit
import System

/// Archivio distribuibile di un dataset anatomico.
///
/// Un dataset installato è una cartella con `geometry.a3dpack`, `anatomy.sqlite`
/// e `manifest.json`. Per la distribuzione la cartella viene compressa in un
/// unico file `.a3dz` (contenitore Apple Archive, compressione LZMA): un solo
/// download, nessuna dipendenza esterna, e lo stesso codice di estrazione su
/// macOS, iPadOS e iOS.
public enum DatasetArchive {
    public static let fileExtension = "a3dz"

    public enum Failure: LocalizedError {
        case streamUnavailable(String)
        case checksumMismatch(expected: String, found: String)
        case incompleteExtraction([String])

        public var errorDescription: String? {
            switch self {
            case .streamUnavailable(let step):
                return "Impossibile aprire il flusso di archivio (\(step))."
            case .checksumMismatch(let expected, let found):
                return "L'archivio scaricato non corrisponde alla firma attesa "
                     + "(attesa \(expected.prefix(12))…, trovata \(found.prefix(12))…). "
                     + "Il file è incompleto o alterato: riprova il download."
            case .incompleteExtraction(let missing):
                return "Archivio incompleto: mancano \(missing.joined(separator: ", "))."
            }
        }
    }

    /// File che un dataset deve contenere per essere utilizzabile.
    public static let requiredEntries = ["geometry.a3dpack", "anatomy.sqlite", "manifest.json"]
    /// Dati derivati che viaggiano con l'atlante quando ci sono: distretti,
    /// fogli al dettaglio pieno, giunzioni muscolo-tendinee. Le app li leggono
    /// prima dalla cartella dell'atlante e poi dal proprio bundle, così un
    /// atlante nuovo porta con sé i suoi senza aspettare una nuova versione.
    public static let optionalEntries = ["districts.json", "fulldetail.json", "junctions.json"]

    // MARK: - Creazione

    /// Comprime la cartella di un dataset installato in un archivio distribuibile.
    @discardableResult
    public static func create(from directory: URL, to archive: URL) throws -> (bytes: Int64, sha256: String) {
        try FileManager.default.createDirectory(at: archive.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: archive)

        // Si archivia una copia ripulita: i file collaterali di SQLite (-wal, -shm)
        // appartengono alla sessione locale e non vanno distribuiti.
        let staging = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        for name in requiredEntries {
            let src = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: src.path) else {
                throw Failure.incompleteExtraction([name])
            }
            try FileManager.default.copyItem(at: src, to: staging.appendingPathComponent(name))
        }
        try sanitizeDatabase(source: directory.appendingPathComponent("anatomy.sqlite"),
                             copy: staging.appendingPathComponent("anatomy.sqlite"))
        for name in optionalEntries {
            let src = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: src.path) else { continue }
            try FileManager.default.copyItem(at: src, to: staging.appendingPathComponent(name))
        }

        guard let out = ArchiveByteStream.fileStream(
            path: FilePath(archive.path), mode: .writeOnly,
            options: [.create, .truncate], permissions: FilePermissions(rawValue: 0o644))
        else { throw Failure.streamUnavailable("destinazione") }
        guard let compressed = ArchiveByteStream.compressionStream(using: .lzma, writingTo: out)
        else { throw Failure.streamUnavailable("compressione") }
        guard let encoder = ArchiveStream.encodeStream(writingTo: compressed)
        else { throw Failure.streamUnavailable("codifica") }
        // Si archiviano tipo, percorso, contenuto e permessi, e nient'altro:
        // senza date nell'intestazione lo stesso dataset produce sempre lo
        // stesso archivio, byte per byte. Serve perché l'indirizzo pubblicato
        // è marcato immutabile: se il contenuto cambiasse a parità di nome,
        // chi ha già il file in cache fallirebbe la verifica della firma.
        guard let keys = ArchiveHeader.FieldKeySet("TYP,PAT,DAT,MOD")
        else { throw Failure.streamUnavailable("campi") }

        try encoder.writeDirectoryContents(archiveFrom: FilePath(staging.path), keySet: keys)
        try encoder.close()
        try compressed.close()
        try out.close()

        let bytes = (try FileManager.default.attributesOfItem(atPath: archive.path)[.size] as? NSNumber)?.int64Value ?? 0
        return (bytes, try sha256(of: archive))
    }

    /// Il database che si archivia è quello dell'atlante di chi lo prepara:
    /// le scritture rimaste nel registro WAL vanno riversate prima della copia
    /// (l'apertura in lettura lo fa), e note, segnalibri o viste di quella
    /// persona non devono arrivare a ogni utente. Senza dati utente la copia
    /// resta identica al file d'origine, byte per byte.
    static func sanitizeDatabase(source: URL, copy: URL) throws {
        // In lettura e scrittura: un database WAL senza il file -shm non si
        // legge da una connessione in sola lettura, e sembrerebbe vuoto.
        guard let original = try? AnatomyDB(url: source) else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: copy)
        try fm.copyItem(at: source, to: copy)
        guard original.userDataRowCount() > 0 || original.hasAdoptedUserData else { return }
        do {
            let db = try AnatomyDB(url: copy)
            try db.clearUserData()
            try db.vacuum()
        }
        for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: copy.path + suffix) }
    }

    // MARK: - Installazione

    /// Estrae un archivio nella cartella indicata, verificando prima la firma.
    /// L'estrazione avviene in una cartella temporanea e viene spostata al suo
    /// posto solo a verifica completata: un'installazione interrotta non lascia
    /// mai un dataset mezzo scritto.
    /// Impronta dell'archivio installato: confrontata con il catalogo dice se
    /// c'è un atlante più recente da scaricare.
    public static let installedArchiveFile = "installed-archive.sha256"

    /// Impronta dell'archivio da cui viene l'atlante installato; nil per gli
    /// atlanti installati prima che l'app la registrasse.
    public static func installedSHA256(of destination: URL) -> String? {
        (try? String(contentsOf: destination.appendingPathComponent(installedArchiveFile), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func install(archive: URL, into destination: URL, expecting sha256Hex: String?) throws {
        if let expected = sha256Hex?.lowercased(), !expected.isEmpty {
            let found = try sha256(of: archive)
            guard found == expected else {
                throw Failure.checksumMismatch(expected: expected, found: found)
            }
        }

        let fm = FileManager.default
        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).incoming", isDirectory: true)
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)

        do {
            try extract(archive: archive, into: staging)
            let missing = requiredEntries.filter { !fm.fileExists(atPath: staging.appendingPathComponent($0).path) }
            guard missing.isEmpty else { throw Failure.incompleteExtraction(missing) }
            // L'atlante nuovo deve aprirsi prima di prendere il posto di quello
            // vecchio: un pack di formato diverso o un database illeggibile
            // lascerebbero l'utente senza atlante.
            try validate(staging)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }

        let previous = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).previous", isDirectory: true)
        try? fm.removeItem(at: previous)
        let hadPrevious = fm.fileExists(atPath: destination.path)
        do {
            if hadPrevious { try fm.moveItem(at: destination, to: previous) }
            try fm.moveItem(at: staging, to: destination)
        } catch {
            // Lo scambio si è fermato a metà: l'atlante vecchio torna al suo posto.
            if hadPrevious, !fm.fileExists(atPath: destination.path) {
                try? fm.moveItem(at: previous, to: destination)
            }
            try? fm.removeItem(at: staging)
            throw error
        }

        if let sha = sha256Hex?.lowercased(), !sha.isEmpty {
            try? sha.write(to: destination.appendingPathComponent(installedArchiveFile),
                           atomically: true, encoding: .utf8)
        }

        // Segnalibri, note e viste stanno nell'archivio personale dalla 1.0.6.
        // Un database vecchio che li ha ancora (e non li ha già ceduti
        // all'archivio) li passa al nuovo atlante, da cui l'app li adotterà
        // all'apertura. Se la copia fallisce il database vecchio si conserva
        // accanto all'atlante invece di sparire.
        let oldDB = previous.appendingPathComponent("anatomy.sqlite")
        var keepOldDB = false
        if hadPrevious, fm.fileExists(atPath: oldDB.path),
           let old = try? AnatomyDB(url: oldDB),
           old.userDataRowCount() > 0, !old.hasAdoptedUserData {
            do {
                let fresh = try AnatomyDB(url: destination.appendingPathComponent("anatomy.sqlite"))
                try fresh.importUserData(from: oldDB)
            } catch {
                keepOldDB = true
            }
        }
        if keepOldDB {
            let backup = destination.deletingLastPathComponent()
                .appendingPathComponent("\(destination.lastPathComponent).userdata-backup.sqlite")
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: oldDB, to: backup)
        }
        try? fm.removeItem(at: previous)
    }

    /// Apre pack e database di un atlante estratto: se uno dei due non si
    /// legge, l'installazione si ferma prima di toccare quello in uso.
    static func validate(_ directory: URL) throws {
        _ = try MeshPack(url: directory.appendingPathComponent("geometry.a3dpack"))
        let db = try AnatomyDB(url: directory.appendingPathComponent("anatomy.sqlite"))
        guard db.structureCount() > 0 else { throw Failure.incompleteExtraction(["anatomy.sqlite (vuoto)"]) }
    }

    public static func extract(archive: URL, into directory: URL) throws {
        guard let input = ArchiveByteStream.fileStream(
            path: FilePath(archive.path), mode: .readOnly, options: [], permissions: [])
        else { throw Failure.streamUnavailable("sorgente") }
        guard let decompressed = ArchiveByteStream.decompressionStream(readingFrom: input)
        else { throw Failure.streamUnavailable("decompressione") }
        guard let decoder = ArchiveStream.decodeStream(readingFrom: decompressed)
        else { throw Failure.streamUnavailable("decodifica") }
        guard let extractor = ArchiveStream.extractStream(
            extractingTo: FilePath(directory.path), flags: [.ignoreOperationNotPermitted])
        else { throw Failure.streamUnavailable("estrazione") }

        _ = try ArchiveStream.process(readingFrom: decoder, writingTo: extractor)
        try extractor.close()
        try decoder.close()
        try decompressed.close()
        try input.close()
    }

    // MARK: - Firma

    /// SHA-256 letto a blocchi: non carica in memoria un file da centinaia di MB.
    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 4 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
