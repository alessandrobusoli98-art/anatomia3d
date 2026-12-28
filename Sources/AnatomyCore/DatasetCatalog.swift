import Foundation

/// Catalogo pubblicato su anatomia3d.app: dice all'app quali dataset può
/// scaricare, quanto pesano, con che firma verificarli e quale versione
/// dell'applicazione desktop è l'ultima pubblicata.
public struct DatasetCatalog: Codable, Sendable {
    public struct Entry: Codable, Sendable, Identifiable, Hashable {
        public var id: String
        public var displayName: String
        public var version: String
        /// Indirizzo assoluto dell'archivio `.a3dz`.
        public var archive: String
        /// Byte da scaricare.
        public var archiveBytes: Int64
        /// Byte occupati dopo l'installazione.
        public var installedBytes: Int64
        public var sha256: String
        public var structureCount: Int
        public var triangleCount: Int
        public var license: String
        public var attribution: String
        public var sourceURL: String
        public var notes: String
        /// Versione del formato `geometry.a3dpack` contenuto nell'archivio.
        /// Assente nei cataloghi fino alla r22, che usano tutti il formato 1.
        public var packFormat: Int?
        /// Versione minima dell'app che sa aprire questo atlante.
        public var minAppVersion: String?

        public var archiveURL: URL? { URL(string: archive) }

        /// Vero se la voce si può installare senza rischi. L'`id` diventa il
        /// nome di una cartella in Application Support: con «..» o «/» un
        /// catalogo manomesso farebbe spostare e poi cancellare una cartella
        /// qualsiasi dell'utente. L'impronta deve esserci sempre, perché senza
        /// l'installazione salterebbe la verifica dell'archivio.
        public var isInstallable: Bool {
            Self.isValidID(id) && Self.isValidSHA256(sha256) && archiveURL?.scheme == "https"
        }

        /// Vero se questa versione dell'app sa aprire l'atlante. Un'app che
        /// accettasse un pack di formato nuovo lo scaricherebbe per poi non
        /// riuscire ad aprirlo.
        public func isCompatible(appVersion: String?) -> Bool {
            guard (packFormat ?? 1) == Int(PackFormat.version) else { return false }
            if let minimum = minAppVersion, let appVersion, DatasetCatalog.isNewer(minimum, than: appVersion) {
                return false
            }
            return true
        }

        static func isValidID(_ id: String) -> Bool {
            guard let first = id.unicodeScalars.first, id.unicodeScalars.count <= 64,
                  CharacterSet.lowercaseLetters.contains(first) || CharacterSet.decimalDigits.contains(first)
            else { return false }
            return id.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" }
                && !id.contains("..")
        }

        static func isValidSHA256(_ hex: String) -> Bool {
            hex.count == 64 && hex.unicodeScalars.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) || ("A"..."F").contains($0) }
        }

        public init(id: String, displayName: String, version: String, archive: String,
                    archiveBytes: Int64, installedBytes: Int64, sha256: String,
                    structureCount: Int, triangleCount: Int, license: String,
                    attribution: String, sourceURL: String, notes: String,
                    packFormat: Int? = nil, minAppVersion: String? = nil) {
            self.id = id; self.displayName = displayName; self.version = version
            self.archive = archive; self.archiveBytes = archiveBytes
            self.installedBytes = installedBytes; self.sha256 = sha256
            self.structureCount = structureCount; self.triangleCount = triangleCount
            self.license = license; self.attribution = attribution
            self.sourceURL = sourceURL; self.notes = notes
            self.packFormat = packFormat; self.minAppVersion = minAppVersion
        }
    }

    public struct AppRelease: Codable, Sendable, Hashable {
        public var version: String
        public var build: String
        public var download: String
        public var bytes: Int64
        public var minimumSystem: String
        public var notes: String

        public var downloadURL: URL? { URL(string: download) }

        public init(version: String, build: String, download: String, bytes: Int64,
                    minimumSystem: String, notes: String) {
            self.version = version; self.build = build; self.download = download
            self.bytes = bytes; self.minimumSystem = minimumSystem; self.notes = notes
        }
    }

    public var formatVersion: Int
    public var datasets: [Entry]
    public var macApp: AppRelease?

    public init(formatVersion: Int, datasets: [Entry], macApp: AppRelease?) {
        self.formatVersion = formatVersion; self.datasets = datasets; self.macApp = macApp
    }

    /// Indirizzo del catalogo. L'app non contiene altri indirizzi remoti.
    public static let url = URL(string: "https://anatomia3d.app/dl/catalog.json")!

    public static func load(from url: URL = DatasetCatalog.url) async throws -> DatasetCatalog {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CatalogError.badStatus(http.statusCode)
        }
        // Il catalogo vale solo se firmato da chi pubblica l'atlante: decide
        // quali archivi l'app scarica e installa.
        guard let sigURL = URL(string: url.absoluteString + CatalogSignature.fileSuffix) else {
            throw CatalogSignature.Failure.missing
        }
        var sigRequest = URLRequest(url: sigURL)
        sigRequest.cachePolicy = .reloadIgnoringLocalCacheData
        sigRequest.timeoutInterval = 20
        let (sigData, sigResponse) = try await URLSession.shared.data(for: sigRequest)
        if let http = sigResponse as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CatalogSignature.Failure.missing
        }
        guard CatalogSignature.isValid(String(decoding: sigData, as: UTF8.self), for: data) else {
            throw CatalogSignature.Failure.invalid
        }
        var catalog = try JSONDecoder().decode(DatasetCatalog.self, from: data)
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        catalog.datasets = catalog.datasets.filter { $0.isInstallable && $0.isCompatible(appVersion: appVersion) }
        return catalog
    }

    public enum CatalogError: LocalizedError {
        case badStatus(Int)
        public var errorDescription: String? {
            switch self {
            case .badStatus(let code):
                return "Il catalogo dei dataset ha risposto con stato \(code). Riprova fra poco."
            }
        }
    }

    /// Confronta due numeri di versione nella forma `1.2.3`.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0) ?? 0 } }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
