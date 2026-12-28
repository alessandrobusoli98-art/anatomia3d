import Foundation
import simd

/// Come una struttura segue lo scheletro in movimento.
///
/// Un osso è rigido: `segmentA == segmentB`. Un muscolo va dall'origine
/// (segmento A) all'inserzione (segmento B): ogni vertice si colloca lungo la
/// corda origine→inserzione e passa da un segmento all'altro dentro `window`.
public struct PoseBinding: Sendable, Equatable {
    public var segmentA: Int
    public var segmentB: Int
    public var origin: SIMD3<Float>
    public var insertion: SIMD3<Float>
    public var window: SIMD2<Float>
    public var bulge: Float
    /// Modalità avvolgente: il muscolo si piega attorno all'asse
    /// dell'articolazione (centro, asse, angolo corrente in radianti) restando
    /// alla stessa distanza da lei. `segmentA` è allora il segmento prossimale;
    /// `wrapReversed` dice che l'origine sta su quello distale.
    public var wraps = false
    public var wrapReversed = false
    public var wrapPivot = SIMD3<Float>.zero
    public var wrapAxis = SIMD3<Float>(1, 0, 0)
    public var wrapAngle: Float = 0
    /// Avvolgente: quanto il ventre si ingrossa (positivo) o si assottiglia
    /// in questo istante, dal cambio di lunghezza del percorso.
    public var wrapThicken: Float = 0
    /// Vero se il peso di ogni vertice viene dalla vicinanza alle ossa
    /// (`PreparedMovement.vertexWeights`) e non dalla posizione lungo la corda.
    public var usesVertexWeights = false

    public static func rigid(_ segment: Int) -> PoseBinding {
        PoseBinding(segmentA: segment, segmentB: segment, origin: .zero, insertion: SIMD3(0, 1, 0),
                    window: SIMD2(0, 1), bulge: 0)
    }
    public var isRigid: Bool { segmentA == segmentB }
}

/// Un movimento pronto da animare su un dato atlante.
public struct PreparedMovement: Sendable {
    public struct Unit: Sendable {
        public var unit: MuscleUnit
        public var side: MotionSide
        /// Ventri muscolari e tendini, per indice di mesh.
        public var muscles: [Int]
        public var tendons: [Int]
        /// Distanza fra l'estremità geometrica e l'osso di inserzione (mm):
        /// oltre qualche centimetro il modello non arriva all'osso.
        public var insertionGap: Float
        public var originGap: Float
        /// Segmenti di origine e inserzione risolti per il lato.
        public var originSegment: Segment
        public var insertionSegment: Segment
    }

    public var movement: Movement
    public var bindings: [Int: PoseBinding] = [:]
    public var roles: [Int: MuscleRole] = [:]
    public var units: [Unit] = []
    /// Ossa e strutture solidali (cartilagini, dischi, denti).
    public var skeleton: Set<Int> = []
    public var tendons: Set<Int> = []
    /// Centro, asse e segmento padre del movimento principale, per disegnare
    /// asse e piano.
    public var axisPivot: SIMD3<Float> = .zero
    public var axisDirection: SIMD3<Float> = SIMD3(1, 0, 0)
    public var axisParent: Int = 0
    /// Segmento che si muove di più: su di lui si disegna l'arco del movimento.
    public var movingSegment: Int = 0
    /// Rotazioni locali: (segmento, centro, asse, gradi di base, gradi animati).
    var rotations: [(segment: Segment, pivot: SIMD3<Float>, axis: SIMD3<Float>, base: Float, animated: Float, inSpace: Bool)] = []
    /// Vero se l'asse del movimento principale resta fermo nello spazio.
    public var axisFixedInSpace = false
    /// Muscoli avvolgenti: indici, gradi (di base, animati) dell'articolazione
    /// e quanto si ingrossano accorciandosi.
    var wrapped: [(indices: [Int], base: Float, animated: Float, bulge: Float, inSpace: Bool, axis: SIMD3<Float>)] = []
    /// Peso di ogni vertice (0 = segue l'origine, 1 = l'inserzione) per i
    /// fogli muscolari, per indice di mesh, nell'ordine dei vertici del pack.
    public var vertexWeights: [Int: [Float]] = [:]
    /// Ciò che il modello non ha permesso di fare bene, da riportare.
    public var diagnostics: [String] = []

    public var muscleIndices: [Int] { units.flatMap { $0.muscles } }
    public var allIndices: Set<Int> { skeleton.union(bindings.keys) }
}

/// Prepara e risolve le pose: cinematica diretta dello scheletro e
/// collegamento dei muscoli alle ossa.
public final class MotionSolver {
    public let rig: SkeletonRig
    private let structures: [AnatomyStructure]
    private let db: AnatomyDB?
    private var byBaseName: [String: [AnatomyStructure]] = [:]
    private var byConcept: [String: AnatomyStructure] = [:]
    /// Pesi per vertice già calcolati, per (mesh, segmento d'origine, segmento
    /// d'inserzione): lo stesso muscolo ricorre in più movimenti.
    private var weightCache: [SIMD3<Int32>: [Float]] = [:]
    /// Ossa di riferimento di ogni foglio muscolare, per (prima mesh, origine, inserzione).
    private var sheetGrids: [SIMD3<Int32>: (a: PointGrid, b: PointGrid)] = [:]

    public init(pack: MeshPack, db: AnatomyDB) {
        let all = db.allStructures()
        self.structures = all
        self.db = db
        self.rig = SkeletonRig(pack: pack, structures: all)
        for s in all {
            byConcept[s.conceptID] = s
            guard s.meshIndex != nil, s.system == .muscular || s.system == .ligament else { continue }
            byBaseName[Self.baseName(s.nameEN), default: []].append(s)
        }
    }

    /// Nome senza il lato: «medial head of right gastrocnemius» → «medial head of gastrocnemius».
    static func baseName(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "right ", with: "").replacingOccurrences(of: "left ", with: "")
    }

    // MARK: Curva del movimento

    /// Andata, breve sosta, ritorno: accelera e decelera come un movimento
    /// volontario (profilo a minimo strappo), e il ciclo si richiude senza scatti.
    public static func excursion(phase: Float) -> Float {
        let p = phase - floor(phase)
        func smooth(_ x: Float) -> Float {
            let t = min(max(x, 0), 1)
            return t * t * t * (t * (6 * t - 15) + 10)
        }
        if p < 0.44 { return smooth(p / 0.44) }
        if p < 0.52 { return 1 }
        if p < 0.96 { return 1 - smooth((p - 0.52) / 0.44) }
        return 0
    }

    // MARK: Preparazione

    public func prepare(_ movement: Movement) -> PreparedMovement {
        var out = PreparedMovement(movement: movement)

        // Scheletro: ogni osso con il suo segmento.
        for (mesh, segment) in rig.boneSegment {
            out.bindings[mesh] = .rigid(segment.index)
            out.skeleton.insert(mesh)
        }
        attachSkeletonExtras(&out)

        // Rotazioni locali dei segmenti.
        let side = movement.side ?? .right
        func add(_ step: JointStep, animated: Bool) {
            for r in rotations(for: step, side: side) {
                out.rotations.append((r.segment, r.pivot, r.axis, animated ? 0 : r.degrees, animated ? r.degrees : 0, step.fixedInSpace))
            }
        }
        movement.base.forEach { add($0, animated: false) }
        movement.steps.forEach { add($0, animated: true) }
        if let main = out.rotations.filter({ $0.animated != 0 }).max(by: { abs($0.animated) < abs($1.animated) }) {
            out.axisPivot = main.pivot
            out.axisDirection = main.axis
            out.axisParent = main.segment.parent?.index ?? 0
            out.movingSegment = main.segment.index
            out.axisFixedInSpace = main.inSpace
        }

        // Muscoli.
        var claimed = Set<Int>()
        for unit in movement.units {
            let sides: [MotionSide] = unit.side.map { [$0] } ?? (movement.side.map { [$0] } ?? [.right, .left])
            for s in sides {
                guard let resolved = resolve(unit, side: s, claimed: &claimed, into: &out) else {
                    out.diagnostics.append("«\(unit.label)» (\(s == .right ? "destro" : "sinistro")): non trovato nell'atlante")
                    continue
                }
                out.units.append(resolved)
            }
        }
        return out
    }

    /// Cartilagini costali, dischi, menischi e denti seguono l'osso più vicino.
    private func attachSkeletonExtras(_ out: inout PreparedMovement) {
        let keep = ["costal cartilage", "intervertebral dis", "articular dis", "labrum", "meniscus", "tooth"]
        let bones = rig.boneSegment.map { (mesh: $0.key, segment: $0.value) }
        let s = rig.pack.structures
        for st in structures {
            guard let mesh = st.meshIndex, out.bindings[mesh] == nil else { continue }
            let name = st.nameEN.lowercased()
            guard keep.contains(where: { name.contains($0) }) else { continue }
            let c = s[mesh].center
            var best: (Float, Segment)?
            for b in bones {
                let d = simd_distance(c, s[b.mesh].center) - s[b.mesh].radius
                if best == nil || d < best!.0 { best = (d, b.segment) }
            }
            // I denti inferiori stanno nella mandibola, che è dentro la sfera
            // del cranio: decide la quota.
            var segment = best?.1 ?? Segment(.pelvis)
            if name.contains("lower") && name.contains("tooth") { segment = Segment(.mandible) }
            if name.contains("upper") && name.contains("tooth") { segment = Segment(.skull) }
            out.bindings[mesh] = .rigid(segment.index)
            out.skeleton.insert(mesh)
        }
    }

    private func rotations(for step: JointStep, side: MotionSide)
        -> [(segment: Segment, pivot: SIMD3<Float>, axis: SIMD3<Float>, degrees: Float)] {
        func axis(_ f: JointFrame) -> SIMD3<Float> {
            switch step.axis {
            case .flexion: return f.flexion
            case .abduction: return f.abduction
            case .rotation: return f.rotation
            }
        }
        func limb(_ joint: SkeletonRig.Joint, _ kind: SegmentKind) -> [(Segment, SIMD3<Float>, SIMD3<Float>, Float)] {
            let f = rig.frame(joint, side)
            return [(Segment(kind, side), f.pivot, axis(f), step.degrees)]
        }
        switch step.joint {
        case .glenohumeral: return limb(.glenohumeral, .humerus)
        case .scapulothoracic: return limb(.scapulothoracic, .scapula)
        case .elbow: return limb(.elbow, .ulna)
        case .radioulnar: return limb(.radioulnar, .radius)
        case .wrist: return limb(.wrist, .hand)
        case .hip: return limb(.hip, .femur)
        case .ankle: return limb(.ankle, .foot)
        case .knee:
            // Il legamento rotuleo non si allunga: la rotula resta alla stessa
            // distanza dalla tuberosità tibiale e scivola nella gola femorale
            // attorno ai condili, seguendo la gamba quasi per intero. Il
            // piccolo ritardo viene dal rotolamento della tibia sui condili.
            let f = rig.frame(.knee, side)
            var out = [(Segment(.shank, side), f.pivot, axis(f), step.degrees)]
            if step.axis == .flexion { out.append((Segment(.patella, side), f.pivot, f.flexion, step.degrees * 0.92)) }
            return out
        case .lumbar:
            // Ripartizione fra i livelli: di più in basso per flesso-estensione
            // (White e Panjabi), più uniforme per inclinazione e rotazione.
            let kinds: [SegmentKind] = [.l5, .l4, .l3, .l2, .l1, .thorax]
            let share: [Float] = step.axis == .flexion ? [0.24, 0.21, 0.18, 0.15, 0.13, 0.09]
                : step.axis == .abduction ? [0.10, 0.18, 0.20, 0.20, 0.18, 0.14]
                : [0.06, 0.08, 0.08, 0.08, 0.10, 0.60]
            return zip(kinds, share).map { k, w in
                let f = rig.spinalFrame(k)
                return (Segment(k), f.pivot, axis(f), step.degrees * w)
            }
        case .cervical:
            // Metà della rotazione avviene fra atlante ed epistrofeo; il
            // «sì» soprattutto fra occipite e atlante.
            let kinds: [SegmentKind] = [.c7, .c6, .c5, .c4, .c3, .c2, .c1, .skull]
            let share: [Float] = step.axis == .flexion ? [0.10, 0.13, 0.15, 0.14, 0.12, 0.10, 0.06, 0.20]
                : step.axis == .abduction ? [0.10, 0.15, 0.17, 0.17, 0.15, 0.12, 0.04, 0.10]
                : [0.06, 0.08, 0.09, 0.09, 0.09, 0.07, 0.50, 0.02]
            return zip(kinds, share).map { k, w in
                let f = rig.spinalFrame(k)
                return (Segment(k), f.pivot, axis(f), step.degrees * w)
            }
        }
    }

    private func resolve(_ unit: MuscleUnit, side: MotionSide, claimed: inout Set<Int>,
                         into out: inout PreparedMovement) -> PreparedMovement.Unit? {
        let muscles = unit.names.flatMap { byBaseName[$0.lowercased()] ?? [] }
            .filter { $0.laterality == side.laterality || $0.laterality == .unpaired }
        let muscleMeshes = muscles.compactMap(\.meshIndex).filter { claimed.insert($0).inserted }
        guard !muscleMeshes.isEmpty else { return nil }
        var tendonMeshes: [Int] = []
        for m in muscles {
            for t in db?.tendons(ofMuscle: m.conceptID) ?? [] {
                if let mesh = byConcept[t]?.meshIndex, claimed.insert(mesh).inserted { tendonMeshes.append(mesh) }
            }
        }

        let segA = Segment(unit.origin, side), segB = Segment(unit.insertion, side)
        let all = muscleMeshes + tendonMeshes
        let cloud = all.flatMap { rig.points(ofMesh: $0, limit: max(120, 900 / all.count)) }
        let bonesA = rig.points(of: segA), bonesB = rig.points(of: segB)

        // Dove il muscolo tocca le ossa: prima le impronte dell'atlante, poi
        // la parte del muscolo più vicina all'osso.
        let prints = muscles.flatMap { db?.footprints(ofMuscle: $0.conceptID) ?? [] }
        func footprintCenter(origin: Bool, on segment: Segment) -> SIMD3<Float>? {
            let centers: [SIMD3<Float>] = prints.compactMap { p in
                guard p.isOrigin == origin, let mesh = byConcept[p.concept]?.meshIndex else { return nil }
                if let bone = p.bone, let boneMesh = byConcept[bone]?.meshIndex,
                   let seg = rig.boneSegment[boneMesh], seg != segment { return nil }
                return rig.pack.structures[mesh].center
            }
            return centers.isEmpty ? nil : SkeletonRig.centroid(centers)
        }
        let nearA = Self.nearest(cloud, to: bonesA), nearB = Self.nearest(cloud, to: bonesB)
        var origin = footprintCenter(origin: true, on: segA) ?? nearA.center
        var insertion = footprintCenter(origin: false, on: segB) ?? nearB.center
        // Se il modello non arriva all'osso, la corda prosegue fin lì: il
        // ventre si muove come se il tendone mancante ci fosse.
        if nearB.gap > 28, let p = Self.closestPoint(in: bonesB, to: nearB.center) { insertion = p }
        if nearA.gap > 28, let p = Self.closestPoint(in: bonesA, to: nearA.center) { origin = p }
        if simd_distance(origin, insertion) < 12 {
            // Origine e inserzione coincidono (muscolo tutto su un segmento):
            // si usa l'asse lungo del muscolo.
            let axis = SkeletonRig.principalAxis(cloud)
            let lo = SkeletonRig.centroid(SkeletonRig.cap(cloud, along: axis, fraction: 0.08, top: false))
            let hi = SkeletonRig.centroid(SkeletonRig.cap(cloud, along: axis, fraction: 0.08, top: true))
            let loFirst = Self.distance(lo, to: bonesA) <= Self.distance(hi, to: bonesA)
            origin = loFirst ? lo : hi
            insertion = loFirst ? hi : lo
        }

        let authored = SIMD2(unit.window.lowerBound, unit.window.upperBound)
        let window = unit.fixedWindow ? authored
            : Self.window(from: segA, to: segB, origin: origin, insertion: insertion,
                          rotations: out.rotations.map { ($0.segment, $0.pivot) }) ?? authored
        var binding = PoseBinding(segmentA: segA.index, segmentB: segB.index, origin: origin, insertion: insertion,
                                  window: window, bulge: unit.bulge)
        // Avvolgente solo se fra i due attacchi si muove una sola
        // articolazione attorno a un solo asse: altrimenti resta a corda.
        if unit.wraps {
            let between = Self.between(segA, segB)
            let moving = out.rotations.filter { between.contains($0.segment) }
            if let first = moving.first,
               moving.allSatisfy({ $0.segment == first.segment && simd_distance($0.axis, first.axis) < 1e-4 }) {
                let distalIsB = Self.chain(segB).contains(first.segment)
                binding.wraps = true
                binding.wrapReversed = !distalIsB
                binding.segmentA = (first.segment.parent ?? Segment(.pelvis)).index
                binding.segmentB = first.segment.index
                binding.wrapPivot = first.pivot
                binding.wrapAxis = simd_normalize(first.axis)
                out.wrapped.append((all, moving.reduce(0) { $0 + $1.base }, moving.reduce(0) { $0 + $1.animated }, unit.bulge,
                                    first.inSpace, simd_normalize(first.axis)))
            }
        }
        if unit.sheet {
            // Foglio muscolare: ogni vertice pesa secondo l'osso a cui è più vicino.
            binding.usesVertexWeights = true
            // L'origine di un foglio è larga: conta tutto l'osso. L'inserzione
            // è un punto preciso: conta solo l'osso lì attorno. Altrimenti il
            // lembo basso del gran dorsale, che a braccio lungo il fianco sta
            // vicino al gomito, seguirebbe l'omero.
            let reach = max(70, simd_distance(origin, insertion) * 0.6)
            let nearInsertion = rig.densePoints(of: segB).filter { simd_distance($0, insertion) < reach }
            let gridA = rig.grid(of: segA)
            let gridB = nearInsertion.count >= 30 ? PointGrid(nearInsertion) : rig.grid(of: segB)
            sheetGrids[SIMD3(Int32(all[0]), Int32(segA.index), Int32(segB.index))] = (gridA, gridB)
            let v = rig.pack.vertices
            for m in all {
                let key = SIMD3<Int32>(Int32(m), Int32(segA.index), Int32(segB.index))
                if let cached = weightCache[key] { out.vertexWeights[m] = cached; continue }
                let r = rig.pack.structures[m]
                let start = Int(r.vertexStart), count = Int(r.vertexCount)
                var weights = [Float](repeating: 0, count: count)
                weights.withUnsafeMutableBufferPointer { w in
                    for k in 0..<count {
                        let p = SIMD3(v[start + k].px, v[start + k].py, v[start + k].pz)
                        w[k] = Self.proximityWeight(p, gridA, gridB)
                    }
                }
                weightCache[key] = weights
                out.vertexWeights[m] = weights
            }
        }
        for m in all {
            out.bindings[m] = binding
            out.roles[m] = unit.role
        }
        tendonMeshes.forEach { out.tendons.insert($0) }
        if nearB.gap > 28 {
            out.diagnostics.append("«\(unit.label)»: il modello si ferma a \(Int(nearB.gap)) mm dall'osso di inserzione")
        }
        return PreparedMovement.Unit(unit: unit, side: side, muscles: muscleMeshes, tendons: tendonMeshes,
                                     insertionGap: nearB.gap, originGap: nearA.gap,
                                     originSegment: segA, insertionSegment: segB)
    }

    /// Tratto della corda in cui il muscolo passa dal segmento d'origine a
    /// quello d'inserzione: attorno alle articolazioni che si muovono fra i due.
    ///
    /// Il ventre di un tricipite sta sull'omero e solo il tendine scavalca il
    /// gomito: deve restare con il braccio fin quasi all'olecrano. Un
    /// brachioradiale nasce appena sopra il gomito e ha il ventre
    /// nell'avambraccio: passa subito. Un ischiocrurale scavalca anca e
    /// ginocchio: fra le due articolazioni si tende in linea retta. Tutti e
    /// tre i casi escono dalla posizione delle articolazioni lungo la corda.
    static func window(from a: Segment, to b: Segment, origin: SIMD3<Float>, insertion: SIMD3<Float>,
                       rotations: [(segment: Segment, pivot: SIMD3<Float>)]) -> SIMD2<Float>? {
        let between = Self.between(a, b)
        let d = insertion - origin
        let l2 = max(simd_length_squared(d), 1e-6)
        let ts = rotations.filter { between.contains($0.segment) }.map { simd_dot($0.pivot - origin, d) / l2 }
        guard let lo = ts.min(), let hi = ts.max() else { return nil }
        // Il passaggio sta tutto dentro il muscolo: all'origine (t = 0) il
        // vertice deve appartenere per intero al primo osso e all'inserzione
        // (t = 1) per intero al secondo, anche quando l'articolazione cade
        // vicino a un'estremità o oltre. Altrimenti l'attacco seguirebbe
        // l'osso solo in parte e se ne staccherebbe.
        let t1 = min(max(hi + 0.09, 0.12), 0.97)
        let t0 = min(max(lo - 0.09, 0.03), t1 - 0.09)
        return SIMD2(t0, t1)
    }

    /// Peso di un punto fra due ossa: 0 a contatto con la prima, 1 a
    /// contatto con la seconda, con un passaggio morbido a metà strada.
    static func proximityWeight(_ p: SIMD3<Float>, _ a: PointGrid, _ b: PointGrid) -> Float {
        let da = a.distance(to: p), db = b.distance(to: p)
        let r = da / max(da + db, 1e-4)
        // Sotto il 30% della distanza relativa il punto resta con l'origine:
        // un lembo lontano da entrambe le ossa non deve farsi trascinare.
        let x = min(max((r - 0.30) / 0.50, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Peso di un punto qualsiasi di un'unità a foglio (per inquadrature e test:
    /// lo stesso calcolo dei pesi per vertice).
    public func sheetWeight(_ p: SIMD3<Float>, unit: PreparedMovement.Unit) -> Float {
        let key = SIMD3<Int32>(Int32((unit.muscles + unit.tendons).first ?? -1),
                               Int32(unit.originSegment.index), Int32(unit.insertionSegment.index))
        guard let grids = sheetGrids[key] else {
            return Self.proximityWeight(p, rig.grid(of: unit.originSegment), rig.grid(of: unit.insertionSegment))
        }
        return Self.proximityWeight(p, grids.a, grids.b)
    }

    static func chain(_ s: Segment) -> [Segment] {
        var out = [s]
        var current = s
        while let parent = current.parent { out.append(parent); current = parent }
        return out
    }

    /// Segmenti che stanno fra due attacchi: quelli della catena dell'uno che
    /// non appartengono a quella dell'altro. Sono i segmenti le cui
    /// articolazioni il muscolo scavalca.
    static func between(_ a: Segment, _ b: Segment) -> Set<Segment> {
        Set(chain(a)).symmetricDifference(Set(chain(b)))
    }

    static func distance(_ p: SIMD3<Float>, to cloud: [SIMD3<Float>]) -> Float {
        var best = Float.greatestFiniteMagnitude
        cloud.withUnsafeBufferPointer { buffer in
            for q in buffer {
                let d = simd_distance_squared(q, p)
                if d < best { best = d }
            }
        }
        return best.squareRoot()
    }

    static func closestPoint(in cloud: [SIMD3<Float>], to p: SIMD3<Float>) -> SIMD3<Float>? {
        var best = Float.greatestFiniteMagnitude
        var point: SIMD3<Float>?
        for q in cloud {
            let d = simd_distance_squared(q, p)
            if d < best { best = d; point = q }
        }
        return point
    }

    /// Baricentro della parte di `cloud` più vicina a `target` (l'8% dei
    /// punti) e distanza minima fra le due nuvole.
    static func nearest(_ cloud: [SIMD3<Float>], to target: [SIMD3<Float>]) -> (center: SIMD3<Float>, gap: Float) {
        guard !cloud.isEmpty, !target.isEmpty else { return (SkeletonRig.centroid(cloud), .greatestFiniteMagnitude) }
        let d = cloud.map { distance($0, to: target) }
        let order = d.indices.sorted { d[$0] < d[$1] }
        let take = max(6, cloud.count * 8 / 100)
        let near = order.prefix(take).map { cloud[$0] }
        return (SkeletonRig.centroid(near), d[order[0]])
    }

    /// I collegamenti con l'angolo corrente dei muscoli avvolgenti.
    public func bindings(for prepared: PreparedMovement, excursion e: Float) -> [Int: PoseBinding] {
        var out = prepared.bindings
        let world = prepared.wrapped.contains { $0.inSpace } ? segments(for: prepared, excursion: e) : []
        for w in prepared.wrapped {
            let angle = (w.base + w.animated * e) * .pi / 180
            guard let first = w.indices.first, var b = out[first] else { continue }
            b.wrapAngle = angle
            if w.inSpace {
                // Rotazione data rispetto al tronco: nel riferimento del
                // segmento prossimale diventa un'altra rotazione, di cui il
                // muscolo avvolgente usa asse e angolo di questo istante.
                let q = Self.localRotation(degrees: w.base + w.animated * e, axis: w.axis, inSpace: true, parent: world[b.segmentA])
                if abs(q.angle) > 1e-4 {
                    b.wrapAngle = q.angle
                    b.wrapAxis = simd_normalize(q.axis)
                }
            }
            // Il percorso attorno all'articolazione si allunga o si accorcia
            // con l'angolo: il ventre si assottiglia o si ingrossa di
            // conseguenza, a volume costante (entro limiti prudenti).
            var length: Float = 0, rest: Float = 0
            var previous: SIMD3<Float>?
            let identity = [simd_float4x4](repeating: matrix_identity_float4x4, count: Segment.count)
            for k in 0...12 {
                let q0 = simd_mix(b.origin, b.insertion, SIMD3(repeating: Float(k) / 12))
                let q = Self.posed(q0, binding: b, segments: identity)
                if let previous { length += simd_distance(previous, q) }
                previous = q
            }
            rest = simd_distance(b.origin, b.insertion)
            let k = (rest / max(length, 1e-3)).squareRoot()
            b.wrapThicken = min(max((k - 1) * w.bulge, -0.12), 0.16)
            for i in w.indices {
                out[i]?.wrapAngle = b.wrapAngle
                out[i]?.wrapThicken = b.wrapThicken
                out[i]?.wrapAxis = b.wrapAxis
            }
        }
        return out
    }

    // MARK: Cinematica

    /// Matrici dei segmenti a una data fase del ciclo (0…1).
    public func segments(for prepared: PreparedMovement, phase: Float) -> [simd_float4x4] {
        segments(for: prepared, excursion: Self.excursion(phase: phase))
    }

    /// Matrici dei segmenti a una data escursione (0 = partenza, 1 = fine corsa).
    public func segments(for prepared: PreparedMovement, excursion e: Float) -> [simd_float4x4] {
        // I padri precedono i figli: la matrice del padre è pronta quando
        // serve al figlio, anche per riportare nel suo riferimento un asse
        // che deve restare fermo nello spazio.
        var world = [simd_float4x4](repeating: matrix_identity_float4x4, count: Segment.count)
        var bySegment: [Int: [Int]] = [:]
        for (k, r) in prepared.rotations.enumerated() { bySegment[r.segment.index, default: []].append(k) }
        for segment in Segment.all {
            let parent = segment.parent.map { world[$0.index] } ?? matrix_identity_float4x4
            var local = matrix_identity_float4x4
            for k in bySegment[segment.index] ?? [] {
                let r = prepared.rotations[k]
                let degrees = r.base + r.animated * e
                guard abs(degrees) > 1e-4 else { continue }
                let q = Self.localRotation(degrees: degrees, axis: r.axis, inSpace: r.inSpace, parent: parent)
                // Più rotazioni sullo stesso segmento: quella di base resta
                // più vicina all'osso, come una posizione di partenza.
                local = Self.translation(r.pivot) * simd_float4x4(q) * Self.translation(-r.pivot) * local
            }
            world[segment.index] = parent * local
        }
        return world
    }

    /// Rotazione locale di un segmento. Se è data rispetto al tronco, si
    /// annulla prima la rotazione del segmento prossimale: l'orientamento
    /// nello spazio resta quello della sola rotazione indicata.
    static func localRotation(degrees: Float, axis: SIMD3<Float>, inSpace: Bool, parent: simd_float4x4) -> simd_quatf {
        let q = simd_quatf(angle: degrees * .pi / 180, axis: simd_normalize(axis))
        guard inSpace else { return q }
        let rotation = simd_float3x3(SIMD3(parent.columns.0.x, parent.columns.0.y, parent.columns.0.z),
                                     SIMD3(parent.columns.1.x, parent.columns.1.y, parent.columns.1.z),
                                     SIMD3(parent.columns.2.x, parent.columns.2.y, parent.columns.2.z))
        return simd_quatf(rotation).inverse * q
    }

    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t.x, t.y, t.z, 1)
        return m
    }

    /// Posizione di un punto a riposo dopo la posa: la stessa formula dello
    /// shader, per inquadrature, test e misure.
    public static func posed(_ p: SIMD3<Float>, binding b: PoseBinding, segments: [simd_float4x4],
                             weight: Float? = nil) -> SIMD3<Float> {
        func apply(_ m: simd_float4x4, _ v: SIMD3<Float>, _ w: Float) -> SIMD3<Float> {
            let r = m * SIMD4(v.x, v.y, v.z, w)
            return SIMD3(r.x, r.y, r.z)
        }
        let ma = segments[b.segmentA]
        if b.isRigid { return apply(ma, p, 1) }
        let mb = segments[b.segmentB]
        let d = b.insertion - b.origin
        let l0sq = max(simd_length_squared(d), 1e-6)
        let t = simd_dot(p - b.origin, d) / l0sq
        let x = min(max((t - b.window.x) / max(b.window.y - b.window.x, 1e-4), 0), 1)
        let w = weight ?? (x * x * (3 - 2 * x))
        let tb = min(max(t, 0), 1)                             // il ventre sta a metà della corda
        if b.wraps {
            let angle = b.wrapAngle * (b.wrapReversed ? 1 - w : w)
            let q = simd_quatf(angle: angle, axis: b.wrapAxis)
            let c0 = b.origin + d * t
            let fat = c0 + (p - c0) * (1 + b.wrapThicken * 4 * tb * (1 - tb))
            return apply(ma, b.wrapPivot + q.act(fat - b.wrapPivot), 1)
        }
        let c = b.origin + d * t                               // punto sulla corda
        let radial = p - c
        let c2 = simd_mix(apply(ma, c, 1), apply(mb, c, 1), SIMD3(repeating: w))
        var r2 = simd_mix(apply(ma, radial, 0), apply(mb, radial, 0), SIMD3(repeating: w))
        let rl = simd_length(radial), r2l = simd_length(r2)
        if r2l > 1e-5 { r2 *= rl / r2l }
        let o2 = apply(ma, b.origin, 1), i2 = apply(mb, b.insertion, 1)
        let k = min(max((l0sq.squareRoot() / max(simd_distance(o2, i2), 1e-3)).squareRoot(), 0.8), 1.4)
        return c2 + r2 * (1 + (k - 1) * b.bulge * 4 * tb * (1 - tb))
    }
}
