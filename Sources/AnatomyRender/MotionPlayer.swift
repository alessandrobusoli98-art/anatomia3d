import Foundation
import simd
import AnatomyCore

/// Porta un movimento della sezione Biomeccanica nella scena: che cosa si
/// vede, con quale colore, e in che posa a ogni istante.
///
/// Lo usano l'applicazione e `a3dtool render`, così un'immagine di verifica
/// mostra esattamente ciò che l'utente vede.
public final class MotionPlayer {

    public struct Options: Equatable, Sendable {
        public var showSkeleton = true
        public var showTendons = true
        /// Colora i muscoli secondo il ruolo; spento, hanno il colore proprio.
        public var roleColors = true
        public var showAntagonists = true
        public var showStabilizers = true
        /// Opacità dello scheletro (1 = pieno).
        public var skeletonOpacity: Float = 1
        /// Asse articolare e piano del movimento.
        public var showAxis = true
        public init() {}
    }

    public let solver: MotionSolver
    public private(set) var prepared: PreparedMovement?
    public var options = Options() { didSet { if options != oldValue { appearance = nil } } }
    /// Movimenti già preparati: riaprirne uno non rifà la ricerca degli attacchi.
    private var cache: [String: (prepared: PreparedMovement, envelope: (min: SIMD3<Float>, max: SIMD3<Float>),
                                 moving: (min: SIMD3<Float>, max: SIMD3<Float>))] = [:]
    /// Che cosa si vede e con che colore: cambia con le opzioni, non a ogni fotogramma.
    private var appearance: (opacity: [Int: Float], tints: [Int: SIMD3<Float>])?
    /// Cambia a ogni movimento caricato: dice al renderer di ricaricare i pesi.
    private var weightsToken = 0
    private var envelope: (min: SIMD3<Float>, max: SIMD3<Float>) = (.zero, .zero)
    private var movingEnvelope: (min: SIMD3<Float>, max: SIMD3<Float>) = (.zero, .zero)

    public init(pack: MeshPack, db: AnatomyDB) {
        solver = MotionSolver(pack: pack, db: db)
    }

    /// Colore di un ruolo: caldo chi lavora, freddo chi si oppone, ambra chi stabilizza.
    public static func color(of role: MuscleRole) -> SIMD3<Float>? {
        switch role {
        case .agonist: return SIMD3(0.86, 0.24, 0.20)
        case .antagonist: return SIMD3(0.27, 0.47, 0.80)
        case .stabilizer: return SIMD3(0.88, 0.66, 0.24)
        case .passive: return nil
        }
    }

    @discardableResult
    public func load(_ movement: Movement) -> PreparedMovement {
        appearance = nil
        weightsToken &+= 1
        if let hit = cache[movement.id] {
            prepared = hit.prepared; envelope = hit.envelope; movingEnvelope = hit.moving
            return hit.prepared
        }
        let entry = Self.prepare(movement, with: solver)
        cache[movement.id] = entry
        prepared = entry.prepared; envelope = entry.envelope; movingEnvelope = entry.moving
        return entry.prepared
    }

    typealias Entry = (prepared: PreparedMovement, envelope: (min: SIMD3<Float>, max: SIMD3<Float>),
                       moving: (min: SIMD3<Float>, max: SIMD3<Float>))

    static func prepare(_ movement: Movement, with solver: MotionSolver) -> Entry {
        let p = solver.prepare(movement)
        let bounds = computeEnvelope(p, solver: solver)
        return (p, bounds.envelope, bounds.moving)
    }

    /// Vero se il movimento è già pronto: aprirlo non costa niente.
    public func isReady(_ movement: Movement) -> Bool { cache[movement.id] != nil }

    private var warming = false

    /// Prepara in secondo piano i movimenti dati, con un proprio risolutore e
    /// una propria connessione al database: cercare gli attacchi di un foglio
    /// muscolare da centomila triangoli sul thread principale fermerebbe
    /// l'interfaccia. Ogni movimento pronto entra nella memoria sul thread
    /// principale; `progress` riceve quanti ne restano.
    public func warmUp(_ movements: [Movement], databaseURL: URL, progress: @escaping (Int) -> Void = { _ in }) {
        guard !warming else { return }
        let pending = movements.filter { $0.status == .complete && cache[$0.id] == nil }
        guard !pending.isEmpty else { progress(0); return }
        warming = true
        let pack = solver.rig.pack
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let db = try? AnatomyDB(url: databaseURL) else {
                DispatchQueue.main.async { self?.warming = false }
                return
            }
            let background = MotionSolver(pack: pack, db: db)
            for (n, movement) in pending.enumerated() {
                guard self != nil else { return }
                let entry = MotionPlayer.prepare(movement, with: background)
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.cache[movement.id] == nil { self.cache[movement.id] = entry }
                    progress(pending.count - n - 1)
                    if n == pending.count - 1 { self.warming = false }
                }
            }
        }
    }

    /// Strutture in scena con le opzioni correnti.
    private func shown(_ p: PreparedMovement) -> [Int: Float] {
        var out: [Int: Float] = [:]
        if options.showSkeleton {
            for i in p.skeleton { out[i] = options.skeletonOpacity }
        }
        for u in p.units {
            if u.unit.role == .antagonist && !options.showAntagonists { continue }
            if u.unit.role == .stabilizer && !options.showStabilizers { continue }
            for m in u.muscles { out[m] = 1 }
            if options.showTendons { for t in u.tendons { out[t] = 1 } }
        }
        return out
    }

    /// Aggiorna la scena alla fase data (0…1 lungo il ciclo).
    public func apply(to scene: AnatomyScene, phase: Float) {
        apply(to: scene, excursion: MotionSolver.excursion(phase: phase))
    }

    public func apply(to scene: AnatomyScene, excursion: Float) {
        guard let p = prepared else { scene.motion = nil; return }
        if appearance == nil {
            var tints: [Int: SIMD3<Float>] = [:]
            if options.roleColors {
                let tendonColor = AnatomySystem.tendon.baseColor
                for u in p.units {
                    guard let c = Self.color(of: u.unit.role) else { continue }
                    for m in u.muscles { tints[m] = c }
                    // Il tendine tiene il suo colore, ma detto esplicitamente: la
                    // giunzione non deve sfumare verso il rosso di serie.
                    for t in u.tendons { tints[t] = SIMD3(tendonColor.0, tendonColor.1, tendonColor.2) }
                }
            }
            appearance = (shown(p), tints)
        }
        scene.motion = AnatomyScene.MotionState(
            bindings: solver.bindings(for: p, excursion: excursion),
            segments: solver.segments(for: p, excursion: excursion),
            opacity: appearance!.opacity, tints: appearance!.tints, boundsMin: envelope.min, boundsMax: envelope.max)
        scene.motion?.vertexWeights = p.vertexWeights
        scene.motion?.weightsToken = weightsToken
        if options.showAxis, let segments = scene.motion?.segments {
            // L'asse sta sul segmento prossimale: si muove con lui (la spalla
            // sale con la scapola), non con il segmento che ruota.
            let parent = segments[p.axisParent]
            let pivot = parent * SIMD4(p.axisPivot, 1)
            let direction = p.axisFixedInSpace ? SIMD4(p.axisDirection, 0) : parent * SIMD4(p.axisDirection, 0)
            let extent = simd_length(movingEnvelope.max - movingEnvelope.min)
            scene.motion?.axis = (SIMD3(pivot.x, pivot.y, pivot.z),
                                  simd_normalize(SIMD3(direction.x, direction.y, direction.z)),
                                  max(extent * 0.16, 40))
        }
    }

    // MARK: Ingombro

    /// Ingombro di ciò che partecipa al movimento, lungo tutto il gesto: su
    /// questo si inquadra, così niente esce dalla vista a fine corsa.
    public var focusBounds: (min: SIMD3<Float>, max: SIMD3<Float>) { movingEnvelope }
    /// Ingombro di tutto ciò che è in scena (per le ombre).
    public var sceneBounds: (min: SIMD3<Float>, max: SIMD3<Float>) { envelope }

    private static func computeEnvelope(_ p: PreparedMovement, solver: MotionSolver)
        -> (envelope: (min: SIMD3<Float>, max: SIMD3<Float>), moving: (min: SIMD3<Float>, max: SIMD3<Float>)) {
        let s = solver.rig.pack.structures
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        var mlo = lo, mhi = hi
        let samples: [Float] = [0, 0.25, 0.5, 0.75, 1]
        let poses = samples.map { solver.segments(for: p, excursion: $0) }
        let posedBindings = samples.map { solver.bindings(for: p, excursion: $0) }
        // Segmenti che si spostano davvero, e i loro vicini diretti: il
        // soggetto dell'inquadratura.
        var moving = Set<Int>()
        for (i, m) in poses[4].enumerated() where !isIdentity(m) || !isIdentity(poses[0][i]) { moving.insert(i) }
        let muscles = Set(p.muscleIndices).union(p.tendons)
        for (index, b) in p.bindings {
            let isSubject = muscles.contains(index) || moving.contains(b.segmentA) || moving.contains(b.segmentB)
            // Un osso è rigido: bastano gli otto vertici del suo ingombro. Un
            // muscolo si deforma: si seguono alcuni dei suoi punti con la
            // stessa formula dello shader.
            var probes: [SIMD3<Float>] = []
            if b.isRigid {
                let bmin = s[index].boundsMin, bmax = s[index].boundsMax
                for cx in [bmin.x, bmax.x] { for cy in [bmin.y, bmax.y] { for cz in [bmin.z, bmax.z] {
                    probes.append(SIMD3(cx, cy, cz))
                } } }
            } else {
                probes = solver.rig.points(ofMesh: index, limit: 90)
            }
            let sheetUnit = b.usesVertexWeights ? p.units.first { $0.muscles.contains(index) || $0.tendons.contains(index) } : nil
            let weights = sheetUnit.map { unit in probes.map { solver.sheetWeight($0, unit: unit) } }
            for (k, pose) in poses.enumerated() {
                let current = posedBindings[k][index] ?? b
                for (n, q) in probes.enumerated() {
                    let v = MotionSolver.posed(q, binding: current, segments: pose, weight: weights?[n])
                    lo = simd_min(lo, v); hi = simd_max(hi, v)
                    if isSubject { mlo = simd_min(mlo, v); mhi = simd_max(mhi, v) }
                }
            }
        }
        let envelope: (min: SIMD3<Float>, max: SIMD3<Float>) = lo.x <= hi.x ? (lo, hi) : (.zero, .zero)
        return (envelope, mlo.x <= mhi.x ? (mlo, mhi) : envelope)
    }

    static func isIdentity(_ m: simd_float4x4) -> Bool {
        simd_distance(m.columns.0, SIMD4(1, 0, 0, 0)) + simd_distance(m.columns.1, SIMD4(0, 1, 0, 0))
            + simd_distance(m.columns.2, SIMD4(0, 0, 1, 0)) + simd_distance(m.columns.3, SIMD4(0, 0, 0, 1)) < 1e-5
    }

    /// Orientamento della telecamera suggerito per il movimento (yaw, pitch in radianti).
    public func cameraAngles(for movement: Movement) -> (yaw: Float, pitch: Float) {
        // Di lato si guarda dal lato dell'arto che si muove.
        let side: Float = (movement.side ?? .right) == .right ? -1 : 1
        switch movement.camera {
        case .anterior: return (0, 0.06)
        case .posterior: return (.pi, 0.06)
        case .lateral: return (side * .pi / 2, 0.04)
        case .anterolateral: return (side * .pi / 4.2, 0.12)
        case .posterolateral: return (side * .pi * 0.75, 0.12)
        }
    }
}
