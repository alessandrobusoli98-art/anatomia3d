import Foundation
import simd
import AnatomyCore

/// Importazione di un dataset anatomico generico: una cartella (o un singolo
/// file) con mesh in glTF/GLB, USD/USDZ, STL, PLY oppure OBJ.
///
/// Ogni oggetto nominato del file diventa una struttura selezionabile; il nome
/// viene usato per la classificazione in sistema, regione e lato. Provenienza,
/// licenza e attribuzione sono obbligatorie: senza di esse non si costruisce
/// nessun dataset.
public final class GenericDatasetImporter {

    public struct Options {
        public var input: URL
        public var datasetID: String
        public var displayName: String
        public var license: String
        public var attribution: String
        public var sourceURL: String
        public var unitsPerMillimeter: Float?
        public var weldTolerance: Float
        public var generateLODs: Bool
        public var splitOBJGroups: Bool

        public init(input: URL, datasetID: String, displayName: String, license: String,
                    attribution: String, sourceURL: String, unitsPerMillimeter: Float? = nil,
                    weldTolerance: Float = 0, generateLODs: Bool = true, splitOBJGroups: Bool = true) {
            self.input = input; self.datasetID = datasetID; self.displayName = displayName
            self.license = license; self.attribution = attribution; self.sourceURL = sourceURL
            self.unitsPerMillimeter = unitsPerMillimeter; self.weldTolerance = weldTolerance
            self.generateLODs = generateLODs; self.splitOBJGroups = splitOBJGroups
        }
    }

    private let opt: Options
    public init(options: Options) { self.opt = options }

    public static let supportedExtensions: Set<String> =
        Set(["gltf", "glb", "obj"]).union(ModelIOLoader.supportedExtensions)

    public func run(progress: (ImportProgress) -> Void) throws -> BodyParts3DImporter.Result {
        progress(ImportProgress(0.02, "Ricerca dei file 3D…"))
        var files: [URL] = []
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: opt.input.path, isDirectory: &isDir), isDir.boolValue {
            if let e = fm.enumerator(at: opt.input, includingPropertiesForKeys: nil) {
                for case let u as URL in e where Self.supportedExtensions.contains(u.pathExtension.lowercased()) {
                    files.append(u)
                }
            }
        } else {
            files = [opt.input]
        }
        files.sort { $0.path < $1.path }
        guard !files.isEmpty else { throw ImportError.noOBJFiles(opt.input.path) }

        var meshes: [RawMesh] = []
        for (i, f) in files.enumerated() {
            progress(ImportProgress(0.05 + 0.45 * Double(i) / Double(files.count),
                                    "Lettura \(f.lastPathComponent)…"))
            let ext = f.pathExtension.lowercased()
            switch ext {
            case "gltf", "glb":
                if let m = try? GLTFLoader.load(url: f) { meshes.append(contentsOf: m) }
            case "obj":
                guard let r = try? OBJLoader.load(url: f) else { break }
                let stem = f.deletingPathExtension().lastPathComponent
                if opt.splitOBJGroups && r.groups.count > 1 {
                    for g in r.groups where !g.indices.isEmpty {
                        meshes.append(RawMesh(name: g.name.isEmpty ? stem : g.name,
                                              positions: r.positions, normals: r.normals,
                                              indices: g.indices))
                    }
                } else {
                    meshes.append(RawMesh(name: stem, positions: r.positions,
                                          normals: r.normals, indices: r.allIndices))
                }
            default:
                meshes.append(contentsOf: ModelIOLoader.load(url: f))
            }
        }
        meshes = meshes.filter { !$0.isEmpty }
        guard !meshes.isEmpty else { throw ImportError.noStructures }

        // Unità: dichiarate dall'utente oppure dedotte dall'altezza del modello.
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for mesh in meshes {
            let b = mesh.bounds
            lo = simd_min(lo, b.min); hi = simd_max(hi, b.max)
        }
        let extent = hi - lo
        let vertical = max(extent.x, max(extent.y, extent.z))
        let scaleToMM: Float = opt.unitsPerMillimeter.map { 1 / $0 }
            ?? (vertical > 500 ? 1 : (vertical > 50 ? 10 : (vertical > 5 ? 100 : 1000)))
        let center = (lo + hi) * 0.5

        progress(ImportProgress(0.55, "Costruzione del pack geometrico…"))
        let builder = MeshPackBuilder()
        var records: [(id: String, name: String, system: AnatomySystem, region: BodyRegion, lat: Laterality)] = []
        var usedIDs = Set<String>()

        for (i, mesh) in meshes.enumerated() {
            if i % 25 == 0 {
                progress(ImportProgress(0.55 + 0.3 * Double(i) / Double(meshes.count),
                                        "Geometria \(i)/\(meshes.count)…"))
            }
            var positions = mesh.positions.map { ($0 - center) * scaleToMM }
            var indices = mesh.indices
            if opt.weldTolerance > 0 {
                let w = MeshGeometry.weld(positions: positions, indices: indices, tolerance: opt.weldTolerance)
                positions = w.positions; indices = w.indices
            }
            guard indices.count >= 3 else { continue }
            let normals = mesh.normals.count == mesh.positions.count && opt.weldTolerance <= 0
                ? mesh.normals
                : MeshGeometry.computeNormals(positions: positions, indices: indices)
            var lo2 = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var hi2 = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            for p in positions { lo2 = simd_min(lo2, p); hi2 = simd_max(hi2, p) }
            let lods = opt.generateLODs
                ? MeshGeometry.buildLODs(positions: positions, indices: indices, diagonal: simd_length(hi2 - lo2))
                : [indices]

            let name = mesh.name.isEmpty ? "structure \(i)" : mesh.name
            var id = name.lowercased().replacingOccurrences(of: " ", with: "_")
            if usedIDs.contains(id) { id = "\(id)_\(i)" }
            usedIDs.insert(id)
            let system = AnatomyClassifier.system(name: name)
            let region = AnatomyClassifier.region(name: name)
            let lat = AnatomyClassifier.laterality(name: name)
            records.append((id, name, system, region, lat))
            builder.add(MeshPackBuilder.Mesh(conceptID: id, name: name, system: system, region: region,
                                             laterality: lat, positions: positions, normals: normals,
                                             lodIndices: lods))
        }

        builder.sortForLocality()
        let packURL = AppPaths.packURL(dataset: opt.datasetID)
        try builder.write(to: packURL, datasetName: opt.displayName, attribution: opt.attribution)
        let pack = try MeshPack(url: packURL)
        let meshIndexByConcept = pack.indexByConceptID

        progress(ImportProgress(0.9, "Costruzione del database anatomico…"))
        let dbURL = AppPaths.databaseURL(dataset: opt.datasetID)
        for path in [dbURL.path, dbURL.path + "-wal", dbURL.path + "-shm"] {
            try? FileManager.default.removeItem(atPath: path)
        }
        let db = try AnatomyDB(url: dbURL)
        try db.createSchema()
        let curated = CuratedContent.load(url: nil)

        var structures: [AnatomyStructure] = []
        var pairs: [(concept: String, meshIndex: Int)] = []
        for r in records {
            var s = AnatomyStructure(conceptID: r.id, meshIndex: meshIndexByConcept[r.id], nameEN: r.name,
                                     system: r.system, region: r.region, laterality: r.lat,
                                     datasetName: opt.displayName)
            if let c = curated.entry(conceptID: r.id, nameEN: r.name) { c.apply(to: &s) }
            structures.append(s)
            if let mi = s.meshIndex { pairs.append((r.id, mi)) }
        }
        // Senza gerarchia nel file di origine, l'albero di navigazione viene
        // costruito su sistema e regione anatomica.
        var systemNodes: [String: Set<Int>] = [:]
        var edges: [(parent: String, child: String, kind: String)] = []
        for s in structures {
            guard let mi = s.meshIndex else { continue }
            let sysID = "system:\(s.system.rawValue)"
            let regID = "system:\(s.system.rawValue):region:\(s.region.rawValue)"
            systemNodes[sysID, default: []].insert(mi)
            systemNodes[regID, default: []].insert(mi)
            edges.append((sysID, regID, "partOf"))
            edges.append((regID, s.conceptID, "partOf"))
            pairs.append((sysID, mi)); pairs.append((regID, mi))
        }
        var concepts: [TaxonomyNode] = structures.compactMap { s in
            s.meshIndex == nil ? nil : TaxonomyNode(id: s.conceptID, name: s.nameEN, nameIT: s.nameIT,
                                                    hasMesh: true, meshDescendants: 1, system: s.system)
        }
        for (id, set) in systemNodes {
            let parts = id.components(separatedBy: ":")
            let sys = AnatomySystem(rawValue: UInt32(parts.count > 1 ? (UInt32(parts[1]) ?? 0) : 0)) ?? .unclassified
            let isRegion = id.contains(":region:")
            let reg = isRegion ? (BodyRegion(rawValue: UInt32(parts.last ?? "0") ?? 0) ?? .unknown) : nil
            concepts.append(TaxonomyNode(id: id, name: reg?.italianName ?? sys.italianName,
                                         nameIT: reg?.italianName ?? sys.italianName,
                                         hasMesh: false, meshDescendants: set.count, system: sys))
        }

        try db.transaction {
            try db.insert(structures: structures)
            try db.insert(concepts: concepts)
            try db.insertTaxonomy(Array(Set(edges.map { "\($0.parent)\u{1}\($0.child)" })).map {
                let p = $0.components(separatedBy: "\u{1}")
                return (parent: p[0], child: p[1], kind: "partOf")
            })
            try db.insertConceptMeshes(pairs)
            try db.setMeta("dataset", opt.displayName)
            try db.setMeta("attribution", opt.attribution)
            try db.setMeta("license", opt.license)
            try db.setMeta("sourceURL", opt.sourceURL)
            try db.setMeta("units", "millimetri (fattore applicato: \(scaleToMM))")
            try db.setMeta("navigationRootKind", "partOf")
        }

        var systemCounts: [String: Int] = [:]
        for s in structures { systemCounts[String(s.system.rawValue), default: 0] += 1 }
        let present = Set(structures.map(\.system))
        let missing = AnatomySystem.allCases.filter { $0 != .unclassified && !present.contains($0) }
        let manifest = DatasetManifest(
            id: opt.datasetID, displayName: opt.displayName, version: "importato",
            sourceURL: opt.sourceURL, license: opt.license, attribution: opt.attribution,
            importedAt: Date(), structureCount: structures.count, triangleCount: pack.triangleCount,
            vertexCount: pack.vertexCount, systemCounts: systemCounts,
            missingSystems: missing.map(\.italianName),
            notes: "Importato da \(files.count) file. Classificazione basata sui nomi degli oggetti del file di origine."
        )
        try manifest.write(to: AppPaths.manifestURL(dataset: opt.datasetID))
        progress(ImportProgress(1.0, "Importazione completata."))
        return BodyParts3DImporter.Result(manifest: manifest, packURL: packURL, databaseURL: dbURL,
                                          unclassified: structures.filter { $0.system == .unclassified }.map(\.nameEN),
                                          missingOBJ: [])
    }
}
