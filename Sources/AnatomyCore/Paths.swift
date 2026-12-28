import Foundation

/// Posizioni standard dei dati dell'app. Tutto resta in locale.
public enum AppPaths {
    public static let bundleID = "com.raiseyouraudience.Anatomy3DPro"

    public static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Anatomy3DPro", isDirectory: true)
    }

    public static var datasetsDirectory: URL {
        applicationSupport.appendingPathComponent("datasets", isDirectory: true)
    }

    public static func datasetDirectory(_ id: String) -> URL {
        datasetsDirectory.appendingPathComponent(id, isDirectory: true)
    }

    public static func packURL(dataset id: String) -> URL {
        datasetDirectory(id).appendingPathComponent("geometry.a3dpack")
    }

    public static func databaseURL(dataset id: String) -> URL {
        datasetDirectory(id).appendingPathComponent("anatomy.sqlite")
    }

    public static func manifestURL(dataset id: String) -> URL {
        datasetDirectory(id).appendingPathComponent("manifest.json")
    }

    /// Segnalibri, note e viste salvate: fuori dalla cartella dell'atlante,
    /// così sopravvivono a ogni suo aggiornamento senza migrazioni.
    public static var userDataURL: URL {
        applicationSupport.appendingPathComponent("userdata.sqlite")
    }

    public static var screenshotsDirectory: URL {
        let d = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? applicationSupport
        return d.appendingPathComponent("Anatomy 3D Pro", isDirectory: true)
    }

    public static func ensureDirectories() {
        try? FileManager.default.createDirectory(at: datasetsDirectory, withIntermediateDirectories: true)
    }
}

/// Descrive un dataset installato: provenienza, licenza, copertura reale.
public struct DatasetManifest: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var displayName: String
    public var version: String
    public var sourceURL: String
    public var license: String
    public var attribution: String
    public var importedAt: Date
    public var structureCount: Int
    public var triangleCount: Int
    public var vertexCount: Int
    /// Conteggio strutture per sistema anatomico (chiave = raw value).
    public var systemCounts: [String: Int]
    /// Sistemi anatomici richiesti dal progetto ma assenti in questo dataset.
    public var missingSystems: [String]
    public var notes: String

    public init(id: String, displayName: String, version: String, sourceURL: String, license: String,
                attribution: String, importedAt: Date, structureCount: Int, triangleCount: Int,
                vertexCount: Int, systemCounts: [String: Int], missingSystems: [String], notes: String) {
        self.id = id; self.displayName = displayName; self.version = version
        self.sourceURL = sourceURL; self.license = license; self.attribution = attribution
        self.importedAt = importedAt; self.structureCount = structureCount
        self.triangleCount = triangleCount; self.vertexCount = vertexCount
        self.systemCounts = systemCounts; self.missingSystems = missingSystems; self.notes = notes
    }

    public func write(to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(self).write(to: url, options: .atomic)
    }

    public static func read(from url: URL) -> DatasetManifest? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(DatasetManifest.self, from: d))?.withCurrentLicensing
    }

    public static func installed() -> [DatasetManifest] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: AppPaths.datasetsDirectory,
                                                     includingPropertiesForKeys: nil) else { return [] }
        return dirs.compactMap { DatasetManifest.read(from: $0.appendingPathComponent("manifest.json")) }
            .sorted { $0.importedAt > $1.importedAt }
    }
}

/// Stato salvabile di una vista anatomica (segnalibri e "modalità studio").
public struct AnatomyViewState: Codable, Sendable, Hashable {
    public var cameraTarget: [Float]
    public var cameraDistance: Float
    public var cameraYaw: Float
    public var cameraPitch: Float
    public var visibleSystems: [UInt32]
    public var systemOpacity: [String: Float]
    public var hiddenStructures: [String]
    public var isolatedStructures: [String]
    public var selected: [String]
    public var clipEnabled: Bool
    public var clipAxis: Int
    public var clipOffset: Float
    public var clipFlipped: Bool
    public var explode: Float
    public var ghostOthers: Bool

    public init(cameraTarget: [Float], cameraDistance: Float, cameraYaw: Float, cameraPitch: Float,
                visibleSystems: [UInt32], systemOpacity: [String: Float], hiddenStructures: [String],
                isolatedStructures: [String], selected: [String], clipEnabled: Bool, clipAxis: Int,
                clipOffset: Float, clipFlipped: Bool, explode: Float, ghostOthers: Bool) {
        self.cameraTarget = cameraTarget; self.cameraDistance = cameraDistance
        self.cameraYaw = cameraYaw; self.cameraPitch = cameraPitch
        self.visibleSystems = visibleSystems; self.systemOpacity = systemOpacity
        self.hiddenStructures = hiddenStructures; self.isolatedStructures = isolatedStructures
        self.selected = selected; self.clipEnabled = clipEnabled; self.clipAxis = clipAxis
        self.clipOffset = clipOffset; self.clipFlipped = clipFlipped
        self.explode = explode; self.ghostOthers = ghostOthers
    }

    public func encodedString() -> String {
        guard let d = try? JSONEncoder().encode(self) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }
    public static func decode(_ s: String) -> AnatomyViewState? {
        guard let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AnatomyViewState.self, from: d)
    }
}

/// Preferenze persistite (UserDefaults): soddisfano il requisito 13 dell'MVP.
public final class Preferences {
    public static let shared = Preferences()
    private let d = UserDefaults.standard
    private init() {
        // Sul telefono i livelli ridotti scattano prima: lo schermo è piccolo e
        // fittissimo, la differenza non si vede, e la scena dei muscoli resta
        // sotto i 16,7 ms di un fotogramma a 60 Hz anche con i muscoli da
        // Z-Anatomy (misurato su iPhone 16 Pro, 2026-11-06).
        #if os(iOS)
        let defaultLODBias = 0.6
        #else
        let defaultLODBias = 1.0
        #endif
        d.register(defaults: [
            "showLabels": true,
            "ghostOthersOnSelect": true,
            "ghostOpacity": 0.10,
            "selectionTint": 0.55,
            "renderQuality": 0,
            "lodBias": defaultLODBias,
            "darkBackground": true,
            "backgroundPalette": 0,
            "showEyesAndTeeth": true,
            "measureUnits": "mm",
            "lastDatasetID": "",
        ])
    }

    public var lastDatasetID: String {
        get { d.string(forKey: "lastDatasetID") ?? "" }
        set { d.set(newValue, forKey: "lastDatasetID") }
    }
    public var showLabels: Bool {
        get { d.bool(forKey: "showLabels") } set { d.set(newValue, forKey: "showLabels") }
    }
    public var ghostOthersOnSelect: Bool {
        get { d.bool(forKey: "ghostOthersOnSelect") } set { d.set(newValue, forKey: "ghostOthersOnSelect") }
    }
    /// Riferimenti di contesto nelle viste isolate: spenti = true (così il
    /// valore assente, falso, li lascia accesi) e opacità (0 = mai impostata).
    public var contextReferencesOff: Bool {
        get { d.bool(forKey: "contextReferencesOff") } set { d.set(newValue, forKey: "contextReferencesOff") }
    }
    public var contextOpacity: Float {
        get { d.float(forKey: "contextOpacity") } set { d.set(newValue, forKey: "contextOpacity") }
    }
    public var ghostOpacity: Float {
        get { d.float(forKey: "ghostOpacity") } set { d.set(newValue, forKey: "ghostOpacity") }
    }
    /// 0 standard, 1 alta definizione, 2 prestazioni.
    public var renderQuality: Int {
        get { d.integer(forKey: "renderQuality") } set { d.set(newValue, forKey: "renderQuality") }
    }
    public var lodBias: Float {
        get { d.float(forKey: "lodBias") } set { d.set(newValue, forKey: "lodBias") }
    }
    /// Sfondo del visualizzatore: scuro per impostazione predefinita.
    public var darkBackground: Bool {
        get { d.bool(forKey: "darkBackground") } set { d.set(newValue, forKey: "darkBackground") }
    }
    /// Occhi e dentatura sempre in scena: il cranio nudo risulta incompleto.
    public var showEyesAndTeeth: Bool {
        get { d.bool(forKey: "showEyesAndTeeth") } set { d.set(newValue, forKey: "showEyesAndTeeth") }
    }
    /// Tonalità dello sfondo chiaro: 0 neutro, 1 avorio, 2 clinico.
    public var backgroundPalette: Int {
        get { d.integer(forKey: "backgroundPalette") } set { d.set(newValue, forKey: "backgroundPalette") }
    }
    /// Ultima vista usata, ripristinata all'avvio.
    public var lastViewState: AnatomyViewState? {
        get {
            guard let s = d.string(forKey: "lastViewState") else { return nil }
            return AnatomyViewState.decode(s)
        }
        set { d.set(newValue?.encodedString(), forKey: "lastViewState") }
    }
}
