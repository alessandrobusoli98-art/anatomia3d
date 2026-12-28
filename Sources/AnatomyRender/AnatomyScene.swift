import Foundation
import simd
import AnatomyCore

/// Stato visivo della scena anatomica: visibilità, opacità, isolamento,
/// selezione, strati, vista esplosa, piano di taglio.
///
/// Non contiene geometria: lavora su indici del pack e produce ogni frame il
/// buffer delle proprietà e il piano di disegno.
public final class AnatomyScene {

    public let pack: MeshPack
    public let structureCount: Int

    public var visibleSystems: Set<AnatomySystem>
    public var systemOpacity: [AnatomySystem: Float] = [:]
    /// Strutture nascoste singolarmente.
    public var hidden: Set<Int> = []
    /// Se non vuoto, solo queste strutture (e la selezione) sono visibili.
    public var isolated: Set<Int> = [] {
        didSet { if isolated != oldValue { refreshContext() } }
    }
    /// Strutture sempre presenti a prescindere dal sistema acceso: occhi e
    /// denti, senza i quali il cranio appare vuoto. Restano soggette a
    /// isolamento e a chi le nasconde esplicitamente.
    public var alwaysVisible: Set<Int> = []
    /// Strutture che compaiono solo con il loro contesto acceso: le
    /// cartilagini del naso senza il volto. Restano raggiungibili con la
    /// selezione e l'isolamento.
    public var contextHidden: Set<Int> = []
    /// Distretto isolato (testa, un arto…): se non nil, si vede solo ciò che
    /// vi appartiene, sempre secondo i sistemi accesi. È diverso
    /// dall'isolamento, che mostra le strutture scelte a prescindere dai
    /// sistemi: qui si sceglie la parte del corpo e poi gli strati.
    public var districtFilter: Set<Int>?
    /// Ciò che si vede attraverso una cute opaca: occhi, labbra, orecchie,
    /// capelli. Tutto il resto con la cute accesa e opaca resta sotto la
    /// pelle, e dove il dataset lo fa sporgere — punta del naso, muscoli del
    /// collo, vene delle gambe — la bucava a chiazze. Non disegnarlo toglie
    /// i buchi e il lavoro di tutto ciò che non si vedrebbe comunque.
    public var skinSurface: Set<Int> = []
    /// Strutture sempre al dettaglio pieno: i livelli ridotti le bucano.
    public var fullDetail: Set<Int> = []
    public var selected: [Int] = []
    /// Opacità per singola struttura, prevale su quella del sistema.
    public var structureOpacity: [Int: Float] = [:]
    public var colorOverrides: [Int: SIMD3<Float>] = [:]
    /// Materiale per singola struttura (ruvidità, speculare, sheen,
    /// traslucenza), che prevale su quello del sistema: i capelli.
    public var materialOverrides: [Int: SIMD4<Float>] = [:]

    /// Rende semitrasparente tutto ciò che non è selezionato (modalità Focus).
    public var ghostOthers = false
    public var ghostAlpha: Float = 0.10
    /// 0 = nessuna esplosione, 1 = massima separazione.
    public var explode: Float = 0
    public var clip: ClipPlane?
    /// Limite di profondità degli strati: nasconde i sistemi più superficiali.
    public var layerDepthMin: Int = 0
    public var lodBias: Float = 1
    /// Livello minimo della geometria che proietta le ombre: la mappa
    /// d'ombra non distingue i dettagli fini, e sui telefoni conta.
    public var shadowMinLOD = 1
    /// Fogli coperti (indice → indici di tutte le strutture che li coprono) e
    /// livello minimo da usare mentre le coperture sono tutte visibili e
    /// opache; 0 disattiva la regola.
    public var coveredBy: [Int: [Int]] = [:]
    public var coveredLOD = 0
    public var frustumCulling = true

    /// Riferimenti anatomici di contesto per una vista isolata: le strutture
    /// vicine (scheletro, ossa su cui un muscolo si attacca) restano in scena
    /// come un velo che si dissolve con la distanza dalla struttura isolata.
    /// Non sono «visibili» per ombre e selezione: accompagnano soltanto.
    /// Ossa su cui si attaccano le strutture date (dal database): chi carica
    /// l'atlante la fornisce, così i riferimenti includono origine e inserzione.
    public var attachmentProvider: (([Int]) -> [Int])?
    /// Riferimenti aggiunti a mano all'isolamento in corso (il muscolo di un
    /// tendine): restano finché l'isolamento non si svuota.
    public var extraContext: [Int] = []
    public var contextStructures: Set<Int> = []
    public var contextEnabled = true
    /// Opacità dei riferimenti accanto alla struttura (0…1).
    public var contextOpacity: Float = 0.38
    /// Ingombro della struttura isolata: la dissolvenza si misura da qui.
    public var contextFocus: (center: SIMD3<Float>, halfExtent: SIMD3<Float>)?
    /// Distanze (mm) dall'ingombro a cui il riferimento è pieno e a cui sparisce.
    public var contextFade = SIMD2<Float>(12, 120)
    /// Superfici di sezione rese come facce tagliate quando c'è un piano di taglio.
    public var sectionCaps = true

    /// Posa di un movimento (sezione Biomeccanica). Quando c'è, decide lei
    /// che cosa si vede e come: lo stato dell'atlante resta intatto sotto, e
    /// togliendola si torna esattamente dov'era.
    public struct MotionState {
        public var bindings: [Int: PoseBinding]
        /// Matrice di ogni segmento dello scheletro in questo istante.
        public var segments: [simd_float4x4]
        /// Strutture in scena con la loro opacità; le altre non si disegnano.
        public var opacity: [Int: Float]
        /// Colore di ruolo (agonista, antagonista…); assente = colore proprio.
        public var tints: [Int: SIMD3<Float>]
        /// Ingombro dell'intero movimento: ombre e inquadratura non cambiano
        /// a ogni fotogramma.
        public var boundsMin: SIMD3<Float>
        public var boundsMax: SIMD3<Float>
        /// Pesi per vertice dei fogli muscolari e un numero che cambia quando
        /// cambiano: il renderer li carica una volta per movimento.
        public var vertexWeights: [Int: [Float]] = [:]
        public var weightsToken = 0
        /// Asse articolare e piano del movimento da disegnare in scena:
        /// centro, direzione dell'asse e raggio del disco (mm), già in posa.
        public var axis: (pivot: SIMD3<Float>, direction: SIMD3<Float>, radius: Float)?

        public init(bindings: [Int: PoseBinding], segments: [simd_float4x4], opacity: [Int: Float],
                    tints: [Int: SIMD3<Float>], boundsMin: SIMD3<Float>, boundsMax: SIMD3<Float>) {
            self.bindings = bindings; self.segments = segments; self.opacity = opacity
            self.tints = tints; self.boundsMin = boundsMin; self.boundsMax = boundsMax
        }
    }
    public var motion: MotionState?

    private var systemOf: [AnatomySystem]
    private var centers: [SIMD3<Float>]
    private var radii: [Float]
    private var explodeDirections: [SIMD3<Float>]
    /// Asse lungo di muscoli e tendini, per orientare la grana delle fibre.
    /// È un'approssimazione di resa: le fibre di un muscolo fusiforme corrono
    /// davvero lungo l'asse, quelle di un muscolo pennato o di un foglio no.
    /// Non è un dato anatomico e la scheda non lo dichiara come tale.
    private var fiberAxes: [SIMD4<Float>]
    /// Piani delle giunzioni muscolo-tendinee per struttura (al più due).
    private var junctions: [[SIMD4<Float>]]
    /// Grana degli organi per struttura (0 = nessuna), viaggia in fiberAxis.w
    /// con il bit «organo» acceso.
    public var organGrain: [SIMD2<Float>]

    public init(pack: MeshPack, visibleSystems: Set<AnatomySystem> = AnatomySystem.defaultVisible) {
        self.pack = pack
        self.structureCount = pack.structureCount
        self.visibleSystems = visibleSystems
        let s = pack.structures
        var systems = [AnatomySystem](repeating: .unclassified, count: pack.structureCount)
        var c = [SIMD3<Float>](repeating: .zero, count: pack.structureCount)
        var r = [Float](repeating: 0, count: pack.structureCount)
        for i in 0..<pack.structureCount {
            systems[i] = AnatomySystem(rawValue: s[i].system) ?? .unclassified
            c[i] = s[i].center
            r[i] = s[i].radius
        }
        systemOf = systems
        centers = c
        radii = r
        fiberAxes = Self.computeFiberAxes(pack: pack, systems: systems)
        junctions = Array(repeating: [], count: pack.structureCount)
        organGrain = systems.map { AnatomyDetails.organGrain(for: $0) }
        // Direzione di esplosione: radiale rispetto all'asse verticale del
        // corpo, con una componente verticale ridotta. Le strutture si aprono
        // lateralmente e in avanti senza che testa e piedi si allontanino,
        // come nelle tavole esplose degli atlanti.
        let bodyCenter = pack.center
        let scale = max(pack.radius, 1)
        explodeDirections = zip(c, r).map { center, radius in
            let delta = center - bodyCenter
            let radial = SIMD3<Float>(delta.x, 0, delta.z)
            let radialLength = simd_length(radial)
            var direction = radialLength > 1e-3
                ? radial / radialLength
                : SIMD3<Float>(0, 0, 1)                   // strutture mediane: in avanti
            direction.y = delta.y / max(scale, 1) * 0.25
            direction = simd_normalize(direction)
            // Le strutture che avvolgono il corpo (cute, grandi involucri) si
            // spostano meno: altrimenti nasconderebbero quanto rivelato.
            let enclosure = min(radius / scale, 1)
            let weight = 1 - 0.75 * enclosure
            return direction * scale * 0.7 * weight
        }
    }

    // MARK: Interrogazioni

    public func system(of index: Int) -> AnatomySystem {
        index >= 0 && index < systemOf.count ? systemOf[index] : .unclassified
    }
    public func center(of index: Int) -> SIMD3<Float> {
        index >= 0 && index < centers.count ? centers[index] : .zero
    }
    public func radius(of index: Int) -> Float {
        index >= 0 && index < radii.count ? radii[index] : 0
    }
    public func bounds(of indices: [Int]) -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        guard !indices.isEmpty else { return nil }
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        let s = pack.structures
        // Poche strutture (una vista isolata, una selezione): l'ingombro si
        // misura sui vertici. Quello registrato nel pack per alcune è
        // sbagliato di centimetri (cornea e sclera destre), e l'inquadratura
        // ne usciva decentrata.
        let exact = indices.count <= 96
        for i in indices where i >= 0 && i < structureCount {
            if exact, let b = exactBounds(of: i) {
                lo = simd_min(lo, b.min); hi = simd_max(hi, b.max)
            } else {
                lo = simd_min(lo, s[i].boundsMin); hi = simd_max(hi, s[i].boundsMax)
            }
        }
        return lo.x > hi.x ? nil : (lo, hi)
    }

    private var exactBoundsCache: [Int: (min: SIMD3<Float>, max: SIMD3<Float>)] = [:]

    /// Ingombro di una struttura dai vertici del livello di dettaglio pieno.
    public func exactBounds(of index: Int) -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        if let cached = exactBoundsCache[index] { return cached }
        let r = pack.structures[index]
        let start = Int(r.lodIndexStart(0)), count = Int(r.lodIndexCount(0))
        guard count > 0 else { return nil }
        let vertices = pack.vertices, indices = pack.indices
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for k in start..<(start + count) {
            let v = vertices[Int(indices[k])]
            let p = SIMD3(v.px, v.py, v.pz)
            lo = simd_min(lo, p); hi = simd_max(hi, p)
        }
        exactBoundsCache[index] = (lo, hi)
        return (lo, hi)
    }

    /// Dettaglio pieno per i fogli che i livelli ridotti bucano e per ciò che
    /// è isolato, finché l'isolamento è di poche strutture: una vista isolata
    /// di centinaia di strutture torna ai livelli normali.
    func forcesFullDetail(_ index: Int) -> Bool {
        fullDetail.contains(index) || (isolated.count <= Self.detailedIsolationLimit && isolated.contains(index))
    }
    static let detailedIsolationLimit = 96

    public func isVisible(_ index: Int) -> Bool {
        guard index >= 0 && index < structureCount else { return false }
        if let m = motion { return m.opacity[index] != nil }
        if !isolated.isEmpty { return isolated.contains(index) || selected.contains(index) }
        if hidden.contains(index) { return false }
        if contextHidden.contains(index) && !selected.contains(index) { return false }
        if let f = districtFilter, !f.contains(index), !selected.contains(index) { return false }
        if visibleSystems.contains(.integument), (systemOpacity[.integument] ?? 1) > 0.98,
           systemOf[index] != .integument, !skinSurface.contains(index), !selected.contains(index),
           structureOpacity[index] == nil { return false }
        if alwaysVisible.contains(index) { return true }
        let sys = systemOf[index]
        guard visibleSystems.contains(sys) else { return false }
        return sys.defaultLayerDepth >= layerDepthMin
    }

    public func opacity(_ index: Int) -> Float {
        if let m = motion { return m.opacity[index] ?? 0 }
        if let a = structureOpacity[index] { return a }
        // Le strutture sempre presenti restano piene anche quando il loro
        // sistema è stato sfumato: sfumare gli occhi non avrebbe senso.
        if alwaysVisible.contains(index) && !visibleSystems.contains(systemOf[index]) { return 1 }
        return systemOpacity[systemOf[index]] ?? 1
    }

    public func setOpacity(_ value: Float, for index: Int) {
        if abs(value - 1) < 0.001 { structureOpacity.removeValue(forKey: index) }
        else { structureOpacity[index] = max(0, min(1, value)) }
    }

    public func toggleVisible(system: AnatomySystem) {
        if visibleSystems.contains(system) { visibleSystems.remove(system) }
        else { visibleSystems.insert(system) }
    }

    public func isolate(_ indices: [Int]) {
        isolated = Set(indices)
    }
    public func clearIsolation() { isolated.removeAll() }

    public func reset(visibleSystems systems: Set<AnatomySystem> = AnatomySystem.defaultVisible) {
        self.visibleSystems = systems
        hidden.removeAll(); isolated.removeAll(); structureOpacity.removeAll()
        systemOpacity.removeAll(); colorOverrides.removeAll()
        explode = 0; clip = nil; layerDepthMin = 0; ghostOthers = false
        districtFilter = nil
    }

    public var visibleStructureCount: Int {
        (0..<structureCount).reduce(0) { $0 + (isVisible($1) && opacity($1) > 0.002 ? 1 : 0) }
    }

    // MARK: Piano di disegno

    public struct DrawRange {
        public var indexStart: Int
        public var indexCount: Int
        public var sortKey: Float
    }

    public struct DrawPlan {
        public var opaque: [DrawRange] = []
        public var transparent: [DrawRange] = []
        /// Geometria per la mappa d'ombra: un livello di dettaglio più
        /// leggero, che in una mappa da 2048 pixel non si distingue.
        public var shadow: [DrawRange] = []
        public var triangles = 0
        public var visibleStructures = 0
        public var culled = 0
    }

    /// Scrive le proprietà per struttura e calcola il piano di disegno.
    /// Le strutture opache adiacenti nel pack con lo stesso livello di
    /// dettaglio vengono accorpate in un unico intervallo di indici.
    public func buildFrame(camera: OrbitCamera,
                           viewSize: SIMD2<Float>,
                           props: UnsafeMutablePointer<StructureProps>) -> DrawPlan {
        let s = pack.structures
        let cameraPos = camera.position
        let aspect = viewSize.x / max(viewSize.y, 1)
        let vp = camera.viewProjection(aspect: aspect)
        // In posa le strutture non stanno dove dice il loro ingombro a riposo:
        // sono poche, e si disegnano tutte.
        let planes = frustumCulling && motion == nil ? Self.frustumPlanes(vp) : []
        let showContext = motion == nil && contextEnabled && contextFocus != nil && !contextStructures.isEmpty
        let pixelScale = viewSize.y / (2 * tan(camera.fovY / 2))
        let selectedSet = Set(selected)
        // In posa l'esplosione dell'atlante non vale: i muscoli volerebbero via dalle ossa.
        let explodeFactor = motion == nil ? explode : 0
        let clipPlane = motion == nil ? clip?.packed : nil

        var plan = DrawPlan()
        var currentRun: DrawRange?
        var shadowRun: DrawRange?

        func flush() {
            if let r = currentRun { plan.opaque.append(r); currentRun = nil }
            if let r = shadowRun { plan.shadow.append(r); shadowRun = nil }
        }

        for i in 0..<structureCount {
            var p = StructureProps()
            let visible = isVisible(i)
            var alpha = visible ? opacity(i) : 0
            let isSelected = selectedSet.contains(i)
            if visible && ghostOthers && !selectedSet.isEmpty && !isSelected && motion == nil {
                alpha = min(alpha, ghostAlpha)
            }
            let isContext = !visible && showContext && contextStructures.contains(i)
            if isContext { alpha = min(max(contextOpacity, 0), 0.98) }
            let tint = motion?.tints[i]
            let color = tint ?? colorOverrides[i] ?? {
                let c = systemOf[i].baseColor
                return SIMD3(c.0, c.1, c.2)
            }()
            p.colorAlpha = SIMD4(color.x, color.y, color.z, alpha)
            let dir = explodeDirections[i]
            var bits: Float = isSelected && motion == nil ? StructureProps.selectedFlag : 0
            if isContext { bits += StructureProps.contextFlag }
            // Solo ciò che il piano di taglio attraversa davvero può mostrare
            // una superficie di sezione.
            if let pl = clipPlane, abs(simd_dot(SIMD3(pl.x, pl.y, pl.z), centers[i]) + pl.w) < radii[i] {
                bits += StructureProps.sectionFlag
            }
            if systemOf[i] == .tendon { bits += StructureProps.tendonFlag }
            if organGrain[i].x > 0 || organGrain[i].y > 0 {
                bits += StructureProps.organFlag
                // x = vasi, w = chiazze: l'asse delle fibre qui non serve.
                p.fiberAxis = SIMD4(organGrain[i].y, 1, 0, organGrain[i].x)
            }
            // Un muscolo colorato per ruolo non sfuma verso il colore del
            // tendine: la giunzione riporterebbe il rosso di serie.
            if !junctions[i].isEmpty && tint == nil {
                bits += StructureProps.junctionFlag
                p.junction0 = junctions[i][0]
                if junctions[i].count > 1 { p.junction1 = junctions[i][1] }
            }
            p.explodeFlags = SIMD4(dir.x, dir.y, dir.z, bits)
            p.material = materialOverrides[i] ?? systemOf[i].surfaceMaterial
            if organGrain[i].x <= 0 && organGrain[i].y <= 0 { p.fiberAxis = fiberAxes[i] }
            if let b = motion?.bindings[i] {
                p.poseA = SIMD4(b.origin, Float(b.segmentA))
                p.poseB = SIMD4(b.insertion, Float(b.segmentB))
                p.poseC = SIMD4(b.window.x, b.window.y, b.wraps ? b.wrapThicken : b.bulge, b.usesVertexWeights ? 2 : 1)
                if b.wraps {
                    p.poseD = SIMD4(b.wrapPivot, b.wrapAngle)
                    p.poseE = SIMD4(b.wrapAxis, b.wrapReversed ? 2 : 1)
                }
            }
            props[i] = p

            guard visible || isContext, alpha > 0.002 else {
                if alpha <= 0.002 { flush() }
                continue
            }

            let center = centers[i] + dir * explodeFactor
            let radius = max(radii[i], 0.001)
            if !planes.isEmpty, Self.sphereOutside(planes, center: center, radius: radius) {
                plan.culled += 1
                flush()
                continue
            }

            // Livello di dettaglio dalla dimensione proiettata in pixel.
            let dist = max(simd_length(cameraPos - center), 0.001)
            let projected = radius / dist * pixelScale * max(lodBias, 0.05)
            var wanted = 0
            if projected < 14 { wanted = 2 } else if projected < 55 { wanted = 1 }
            // Una struttura isolata è il soggetto della vista: sempre al
            // dettaglio pieno, perché i livelli ridotti ne lacerano molte.
            var level = s[i].resolvedLOD(forcesFullDetail(i) ? 0 : wanted)
            if coveredLOD > 0, !isSelected, explodeFactor == 0, clip == nil, let covers = coveredBy[i],
               covers.allSatisfy({ j in
                   isVisible(j) && opacity(j) >= 0.999 && !selectedSet.contains(j)
                       && !(ghostOthers && !selectedSet.isEmpty)
               }) {
                level = s[i].resolvedLOD(max(wanted, coveredLOD))
            }
            let start = Int(s[i].lodIndexStart(level))
            let count = Int(s[i].lodIndexCount(level))
            guard count > 0 else { flush(); continue }

            plan.visibleStructures += 1
            plan.triangles += count / 3

            if alpha < 0.999 {
                plan.transparent.append(DrawRange(indexStart: start, indexCount: count,
                                                  sortKey: -simd_length_squared(cameraPos - center)))
                flush()
                continue
            }
            if var run = currentRun, run.indexStart + run.indexCount == start {
                run.indexCount += count
                currentRun = run
            } else {
                if let r = currentRun { plan.opaque.append(r) }
                currentRun = DrawRange(indexStart: start, indexCount: count, sortKey: 0)
            }
            let shadowLevel = s[i].resolvedLOD(max(wanted, shadowMinLOD))
            let sStart = Int(s[i].lodIndexStart(shadowLevel)), sCount = Int(s[i].lodIndexCount(shadowLevel))
            if sCount > 0 {
                if var run = shadowRun, run.indexStart + run.indexCount == sStart {
                    run.indexCount += sCount
                    shadowRun = run
                } else {
                    if let r = shadowRun { plan.shadow.append(r) }
                    shadowRun = DrawRange(indexStart: sStart, indexCount: sCount, sortKey: 0)
                }
            }
        }
        flush()
        // Dal più lontano al più vicino: la trasparenza si compone correttamente.
        plan.transparent.sort { $0.sortKey < $1.sortKey }
        return plan
    }

    /// Piano di disegno per la selezione: contiene solo le strutture la cui
    /// proiezione sullo schermo tocca davvero il cursore. Riduce di due ordini
    /// di grandezza la geometria elaborata a ogni clic o passaggio del mouse.
    public func buildPickFrame(camera: OrbitCamera,
                               viewSize: SIMD2<Float>,
                               cursor: SIMD2<Float>,
                               tolerance: Float,
                               props: UnsafeMutablePointer<StructureProps>) -> DrawPlan {
        let s = pack.structures
        let cameraPos = camera.position
        let aspect = viewSize.x / max(viewSize.y, 1)
        let vp = camera.viewProjection(aspect: aspect)
        let pixelScale = viewSize.y / (2 * tan(camera.fovY / 2))
        var plan = DrawPlan()

        for i in 0..<structureCount {
            var p = StructureProps()
            let visible = isVisible(i)
            let alpha = visible ? opacity(i) : 0
            let color = colorOverrides[i] ?? {
                let c = systemOf[i].baseColor
                return SIMD3(c.0, c.1, c.2)
            }()
            p.colorAlpha = SIMD4(color.x, color.y, color.z, alpha)
            let dir = explodeDirections[i]
            p.explodeFlags = SIMD4(dir.x, dir.y, dir.z, 0)
            p.material = materialOverrides[i] ?? systemOf[i].surfaceMaterial
            p.fiberAxis = fiberAxes[i]
            props[i] = p
            guard visible, alpha > 0.02 else { continue }

            let center = centers[i] + dir * explode
            let radius = max(radii[i], 0.001)
            let clip = simd_mul(vp, SIMD4(center, 1))
            // Una struttura che contiene la telecamera va sempre considerata.
            let cameraDistance = simd_length(cameraPos - center)
            if clip.w > 0.0001 && cameraDistance > radius {
                let ndc = SIMD2(clip.x / clip.w, clip.y / clip.w)
                let screen = SIMD2((ndc.x * 0.5 + 0.5) * viewSize.x,
                                   (1 - (ndc.y * 0.5 + 0.5)) * viewSize.y)
                let screenRadius = radius / cameraDistance * pixelScale
                if simd_distance(screen, cursor) > screenRadius + tolerance { continue }
            } else if clip.w <= 0.0001 && cameraDistance > radius {
                continue
            }

            // Stesso livello di dettaglio del disegno a schermo: la selezione
            // deve corrispondere esattamente alla silhouette che l'utente vede.
            // Il costo resta minimo perché si disegna solo ciò che sta sotto
            // il cursore.
            let dist = max(simd_length(cameraPos - center), 0.001)
            let projected = radius / dist * pixelScale * max(lodBias, 0.05)
            var wanted = 0
            if projected < 14 { wanted = 2 } else if projected < 55 { wanted = 1 }
            let level = s[i].resolvedLOD(forcesFullDetail(i) ? 0 : wanted)
            let start = Int(s[i].lodIndexStart(level))
            let count = Int(s[i].lodIndexCount(level))
            guard count > 0 else { continue }
            plan.opaque.append(DrawRange(indexStart: start, indexCount: count, sortKey: 0))
            plan.visibleStructures += 1
            plan.triangles += count / 3
        }
        return plan
    }

    // MARK: Frustum

    static func frustumPlanes(_ m: simd_float4x4) -> [SIMD4<Float>] {
        let r0 = SIMD4(m.columns.0.x, m.columns.1.x, m.columns.2.x, m.columns.3.x)
        let r1 = SIMD4(m.columns.0.y, m.columns.1.y, m.columns.2.y, m.columns.3.y)
        let r2 = SIMD4(m.columns.0.z, m.columns.1.z, m.columns.2.z, m.columns.3.z)
        let r3 = SIMD4(m.columns.0.w, m.columns.1.w, m.columns.2.w, m.columns.3.w)
        var planes = [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r2, r3 - r2]
        for i in planes.indices {
            let n = SIMD3(planes[i].x, planes[i].y, planes[i].z)
            let len = simd_length(n)
            if len > 1e-9 { planes[i] /= len }
        }
        return planes
    }

    static func sphereOutside(_ planes: [SIMD4<Float>], center: SIMD3<Float>, radius: Float) -> Bool {
        for p in planes {
            if simd_dot(SIMD3(p.x, p.y, p.z), center) + p.w < -radius { return true }
        }
        return false
    }

    // MARK: Ray cast sulla CPU

    /// Primo triangolo colpito all'interno di una struttura: serve per le
    /// misurazioni e per centrare la vista sul punto cliccato.
    public func raycast(origin: SIMD3<Float>, direction: SIMD3<Float>, structure index: Int) -> SIMD3<Float>? {
        guard index >= 0, index < structureCount else { return nil }
        let rec = pack.structures[index]
        let offset = explodeDirections[index] * explode
        let o = origin - offset
        let vertices = pack.vertices
        let indices = pack.indices
        let level = rec.resolvedLOD(0)
        let start = Int(rec.lodIndexStart(level))
        let count = Int(rec.lodIndexCount(level))
        var bestT = Float.greatestFiniteMagnitude

        var k = start
        while k + 2 < start + count {
            let a = vertices[Int(indices[k])].position
            let b = vertices[Int(indices[k + 1])].position
            let c = vertices[Int(indices[k + 2])].position
            k += 3
            let e1 = b - a, e2 = c - a
            let pv = simd_cross(direction, e2)
            let det = simd_dot(e1, pv)
            if abs(det) < 1e-9 { continue }
            let invDet = 1 / det
            let tv = o - a
            let u = simd_dot(tv, pv) * invDet
            if u < -0.0001 || u > 1.0001 { continue }
            let qv = simd_cross(tv, e1)
            let v = simd_dot(direction, qv) * invDet
            if v < -0.0001 || u + v > 1.0001 { continue }
            let t = simd_dot(e2, qv) * invDet
            if t > 0.001 && t < bestT { bestT = t }
        }
        guard bestT < Float.greatestFiniteMagnitude else { return nil }
        return origin + direction * bestT + offset
    }

    /// Offset applicato dalla vista esplosa a una struttura.
    /// Carica i piani delle giunzioni e allinea l'asse delle fibre di ogni
    /// tendine a quello del suo muscolo: così grana e digitazione continuano
    /// attraverso il taglio invece di cambiare direzione sulla linea.
    public func loadJunctions(_ map: JunctionMap, tendonOf: [Int: Int]) {
        for i in 0..<structureCount {
            let planes = map.entries[pack.conceptID(of: i)] ?? []
            junctions[i] = planes.prefix(2).compactMap { $0.count == 4 ? SIMD4($0[0], $0[1], $0[2], $0[3]) : nil }
        }
        for (tendon, muscle) in tendonOf where tendon < fiberAxes.count && muscle < fiberAxes.count {
            let amount = fiberAxes[tendon].w
            fiberAxes[tendon] = SIMD4(fiberAxes[muscle].x, fiberAxes[muscle].y, fiberAxes[muscle].z, amount)
        }
    }

    /// Asse delle fibre per struttura: PCA di muscoli e tendini, calcolata
    /// dal pack (MeshPack.principalAxis), la stessa che usa l'esportazione.
    private static func computeFiberAxes(pack: MeshPack, systems: [AnatomySystem]) -> [SIMD4<Float>] {
        var out = [SIMD4<Float>](repeating: SIMD4(0, 1, 0, 0), count: pack.structureCount)
        for i in 0..<pack.structureCount {
            let amount: Float
            switch systems[i] {
            case .muscular: amount = 1
            case .tendon, .ligament: amount = 0.30
            default: continue
            }
            if let axis = pack.principalAxis(ofStructure: i) { out[i] = SIMD4(axis, amount) }
        }
        return out
    }

    public func explodeOffset(of index: Int) -> SIMD3<Float> {
        guard index >= 0, index < explodeDirections.count else { return .zero }
        return explodeDirections[index] * explode
    }
}
