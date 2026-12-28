import Foundation
import simd
import AnatomyCore

/// Scrittura di glTF binario (.glb) a partire dal pack geometrico.
///
/// Serve a portare le strutture fuori dall'app: nel visualizzatore web, nei
/// pannelli che gli assistenti AI mostrano in linea, e in qualsiasi programma
/// 3D. Le coordinate passano da millimetri a metri e restano nella convenzione
/// glTF (Y in alto, terna destrorsa).
public enum GLTFExporter {

    public struct Options {
        /// Tetto di triangoli per singola struttura: chi lo supera scende di
        /// livello finché ci rientra.
        ///
        /// Serve perché la semplificazione non tratta tutte le forme allo
        /// stesso modo: su un ventre muscolare grosso non si nota, su una
        /// lamina sottile — parete addominale, intercostali — apre buchi. Un
        /// livello unico costringe a scegliere fra un file enorme e un corpo
        /// bucato; così le strutture piccole restano piene e solo le grandi,
        /// che reggono bene, si alleggeriscono.
        public var trianglesPerStructure: Int?

        /// Sotto questo numero di triangoli una struttura va a dettaglio
        /// pieno anche quando il resto è ridotto: le lamine sottili costano
        /// poco e sono proprio quelle che la semplificazione rovina.
        public var fullDetailUnder: Int?

        /// Strutture da tenere al dettaglio pieno qualunque sia la loro
        /// dimensione. Serve per i fogli che la riduzione buca e che però si
        /// vedono: l'obliquo esterno costa 112.000 triangoli, e senza di esso
        /// a dettaglio pieno la parete addominale della pagina iniziale si
        /// riempiva di fori. Alzare la soglia per tutti costerebbe il doppio
        /// del file; nominarli costa due megabyte.
        public var fullDetailFor: Set<Int>

        /// Livello di dettaglio da esportare: 0 pieno, 1 e 2 via via più leggeri.
        public var lod: Int
        /// Colore per struttura, dal sistema anatomico di appartenenza.
        public var coloredMaterials: Bool
        /// Colore proprio di singole strutture, che prevale su quello del
        /// sistema: gli organi del digerente, i denti, gli occhi.
        public var colorOverrides: [Int: SIMD3<Float>] = [:]
        /// Per struttura: asse delle fibre (xyz) e piani di giunzione
        /// muscolo-tendinea nelle coordinate del dataset. Finiscono negli
        /// `extras` del nodo, già riportati nel sistema del file, così il sito
        /// sfuma il confine come fa l'app.
        public var fiberAxes: [Int: SIMD3<Float>] = [:]
        public var junctions: [Int: [SIMD4<Float>]] = [:]
        /// Fattore di scala applicato alle coordinate (1/1000 = millimetri → metri).
        public var scale: Float
        /// Centra il risultato sull'origine.
        public var centered: Bool
        /// Punto che finisce nell'origine del file esportato.
        ///
        /// Lasciandolo vuoto, ogni file si centra sul proprio contenuto: giusto
        /// per un modello che si guarda da solo. Passando invece lo stesso
        /// punto a tutti gli export — il centro dell'intero corpo — le
        /// strutture conservano le posizioni reciproche, e una struttura
        /// sovrapposta a uno scheletro di contesto cade dove le spetta invece
        /// che al centro del torace.
        public var origin: SIMD3<Float>?
        /// Autori e licenza, nel campo `asset.copyright` del file: viaggiano con
        /// il modello anche quando lascia l'app o il sito.
        public var copyright: String?

        public init(lod: Int = 1, coloredMaterials: Bool = true,
                    scale: Float = 0.001, centered: Bool = true,
                    origin: SIMD3<Float>? = nil, trianglesPerStructure: Int? = nil,
                    fullDetailUnder: Int? = nil, fullDetailFor: Set<Int> = []) {
            self.lod = lod; self.coloredMaterials = coloredMaterials
            self.scale = scale; self.centered = centered; self.origin = origin
            self.trianglesPerStructure = trianglesPerStructure
            self.fullDetailUnder = fullDetailUnder
            self.fullDetailFor = fullDetailFor
        }
    }

    public struct Result {
        public var data: Data
        public var structureCount: Int
        public var triangleCount: Int
        public var vertexCount: Int
    }

    /// Esporta le strutture indicate in un unico file .glb.
    public static func export(pack: MeshPack, structures indices: [Int],
                              names: [Int: String] = [:],
                              options: Options = Options()) -> Result? {
        guard !indices.isEmpty else { return nil }
        let packStructures = pack.structures
        let packVertices = pack.vertices
        let packIndices = pack.indices

        // Centro comune: tutte le strutture mantengono le posizioni relative.
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for i in indices where i >= 0 && i < pack.structureCount {
            lo = simd_min(lo, packStructures[i].boundsMin)
            hi = simd_max(hi, packStructures[i].boundsMax)
        }
        let origin: SIMD3<Float>
        if let shared = options.origin {
            origin = shared
        } else {
            origin = options.centered ? (lo + hi) * 0.5 : SIMD3<Float>(repeating: 0)
        }

        var binary = Data()
        var accessors: [[String: Any]] = []
        var bufferViews: [[String: Any]] = []
        var meshes: [[String: Any]] = []
        var nodes: [[String: Any]] = []
        var materials: [[String: Any]] = []
        var materialBySystem: [UInt32: Int] = [:]
        var materialByColor: [String: Int] = [:]
        var totalTriangles = 0
        var totalVertices = 0

        func align4() {
            while binary.count % 4 != 0 { binary.append(0) }
        }

        func addBufferView(_ bytes: Data, target: Int) -> Int {
            align4()
            let offset = binary.count
            binary.append(bytes)
            bufferViews.append([
                "buffer": 0,
                "byteOffset": offset,
                "byteLength": bytes.count,
                "target": target,
            ])
            return bufferViews.count - 1
        }

        for index in indices {
            guard index >= 0, index < pack.structureCount else { continue }
            let record = packStructures[index]
            var requested = options.lod
            if let threshold = options.fullDetailUnder,
               Int(record.lodIndexCount(record.resolvedLOD(0))) / 3 <= threshold {
                requested = 0
            }
            // Il dettaglio pieno chiesto per nome vince sul budget: sono i
            // fogli che i livelli ridotti bucano.
            let forcedFull = options.fullDetailFor.contains(index)
            if forcedFull { requested = 0 }
            if let budget = options.trianglesPerStructure, !forcedFull {
                while requested < pack.lodCount - 1,
                      Int(record.lodIndexCount(record.resolvedLOD(requested))) / 3 > budget {
                    requested += 1
                }
            }
            let level = record.resolvedLOD(requested)
            let indexStart = Int(record.lodIndexStart(level))
            let indexCount = Int(record.lodIndexCount(level))
            guard indexCount >= 3 else { continue }

            // Rinumerazione locale: nel glb ogni mesh ha i propri vertici.
            var remap = [UInt32: UInt32]()
            var positions = [Float]()
            var normals = [Float]()
            var localIndices = [UInt32]()
            positions.reserveCapacity(indexCount)
            localIndices.reserveCapacity(indexCount)
            var pMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var pMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)

            for k in indexStart..<(indexStart + indexCount) {
                let global = packIndices[k]
                if let local = remap[global] {
                    localIndices.append(local)
                    continue
                }
                let local = UInt32(positions.count / 3)
                remap[global] = local
                let v = packVertices[Int(global)]
                let p = (v.position - origin) * options.scale
                positions.append(p.x); positions.append(p.y); positions.append(p.z)
                let n = v.normal
                normals.append(n.x); normals.append(n.y); normals.append(n.z)
                pMin = simd_min(pMin, p); pMax = simd_max(pMax, p)
                localIndices.append(local)
            }
            let vertexCount = positions.count / 3
            guard vertexCount > 0 else { continue }

            let positionView = addBufferView(positions.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34962)
            accessors.append([
                "bufferView": positionView, "componentType": 5126, "count": vertexCount,
                "type": "VEC3",
                "min": [pMin.x, pMin.y, pMin.z], "max": [pMax.x, pMax.y, pMax.z],
            ])
            let positionAccessor = accessors.count - 1

            let normalView = addBufferView(normals.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34962)
            accessors.append([
                "bufferView": normalView, "componentType": 5126, "count": vertexCount, "type": "VEC3",
            ])
            let normalAccessor = accessors.count - 1

            let indexView = addBufferView(localIndices.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34963)
            accessors.append([
                "bufferView": indexView, "componentType": 5125,
                "count": localIndices.count, "type": "SCALAR",
            ])
            let indexAccessor = accessors.count - 1

            var materialIndex: Int?
            if options.coloredMaterials, let c = options.colorOverrides[index] {
                let key = "\(record.system)-\(c.x)-\(c.y)-\(c.z)"
                if let existing = materialByColor[key] {
                    materialIndex = existing
                } else {
                    let system = AnatomySystem(rawValue: record.system) ?? .unclassified
                    let m = system.surfaceMaterialForExport
                    materials.append([
                        "name": "\(system.italianName) \(materials.count)",
                        "pbrMetallicRoughness": [
                            "baseColorFactor": [c.x, c.y, c.z, 1.0],
                            "metallicFactor": 0.0,
                            "roughnessFactor": m.roughness,
                        ],
                        "doubleSided": true,
                    ])
                    materialByColor[key] = materials.count - 1
                    materialIndex = materials.count - 1
                }
            } else if options.coloredMaterials {
                if let existing = materialBySystem[record.system] {
                    materialIndex = existing
                } else {
                    let system = AnatomySystem(rawValue: record.system) ?? .unclassified
                    let c = system.baseColor
                    let m = system.surfaceMaterialForExport
                    materials.append([
                        "name": system.italianName,
                        "pbrMetallicRoughness": [
                            "baseColorFactor": [c.0, c.1, c.2, 1.0],
                            "metallicFactor": 0.0,
                            "roughnessFactor": m.roughness,
                        ],
                        "doubleSided": true,
                    ])
                    materialBySystem[record.system] = materials.count - 1
                    materialIndex = materials.count - 1
                }
            }

            var primitive: [String: Any] = [
                "attributes": ["POSITION": positionAccessor, "NORMAL": normalAccessor],
                "indices": indexAccessor,
                "mode": 4,
            ]
            if let m = materialIndex { primitive["material"] = m }

            let name = names[index] ?? pack.name(of: index)
            meshes.append(["name": name, "primitives": [primitive]])
            var extras: [String: Any] = ["conceptID": pack.conceptID(of: index)]
            if let axis = options.fiberAxes[index] { extras["fiber"] = [axis.x, axis.y, axis.z] }
            if let planes = options.junctions[index], !planes.isEmpty {
                // Piano n·x = d in mm del dataset → n·x' = (d − n·origin)·scale
                // nel file, con x' = (x − origin)·scale.
                extras["junction"] = planes.map { pl -> [Float] in
                    let n = SIMD3(pl.x, pl.y, pl.z)
                    return [n.x, n.y, n.z, (pl.w - simd_dot(n, origin)) * options.scale]
                }
            }
            nodes.append(["name": name, "mesh": meshes.count - 1, "extras": extras])
            totalTriangles += localIndices.count / 3
            totalVertices += vertexCount
        }

        guard !meshes.isEmpty else { return nil }
        align4()

        var asset: [String: Any] = ["version": "2.0", "generator": "Anatomy 3D Pro"]
        if let copyright = options.copyright { asset["copyright"] = copyright }
        var json: [String: Any] = [
            "asset": asset,
            "scene": 0,
            "scenes": [["nodes": Array(0..<nodes.count)]],
            "nodes": nodes,
            "meshes": meshes,
            "accessors": accessors,
            "bufferViews": bufferViews,
            "buffers": [["byteLength": binary.count]],
        ]
        if !materials.isEmpty { json["materials"] = materials }

        guard var jsonData = try? JSONSerialization.data(withJSONObject: json,
                                                         options: [.sortedKeys]) else { return nil }
        while jsonData.count % 4 != 0 { jsonData.append(0x20) }     // riempimento con spazi

        var glb = Data()
        func appendUInt32(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { glb.append(contentsOf: $0) }
        }
        appendUInt32(0x46546C67)                                     // "glTF"
        appendUInt32(2)
        appendUInt32(UInt32(12 + 8 + jsonData.count + 8 + binary.count))
        appendUInt32(UInt32(jsonData.count))
        appendUInt32(0x4E4F534A)                                     // "JSON"
        glb.append(jsonData)
        appendUInt32(UInt32(binary.count))
        appendUInt32(0x004E4942)                                     // "BIN"
        glb.append(binary)

        return Result(data: glb, structureCount: meshes.count,
                      triangleCount: totalTriangles, vertexCount: totalVertices)
    }
}

extension AnatomySystem {
    /// Parametri di superficie nella forma che serve all'esportazione.
    var surfaceMaterialForExport: (roughness: Float, specular: Float) {
        switch self {
        case .skeletal, .cartilage, .tendon, .ligament: return (0.38, 0.5)
        case .arterial, .venous, .sense:                return (0.30, 0.6)
        case .muscular:                                 return (0.45, 0.4)
        // Organi bagnati, come nel motore nativo: la grana nello shader del
        // sito rompe i riflessi, la rugosità di base li tiene stretti.
        case .cardiac, .digestive, .urogenital:         return (0.26, 0.6)
        case .respiratory, .endocrine, .lymphatic:      return (0.30, 0.55)
        default:                                        return (0.50, 0.35)
        }
    }
}
