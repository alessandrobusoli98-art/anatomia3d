import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import simd
import UniformTypeIdentifiers
import AnatomyCore
import AnatomyRender
import AnatomyImport

// Apertura di un atlante e preparazione della scena.
extension AppModel {
    // MARK: - Caricamento del dataset

    public func bootstrap() {
        installedDatasets = DatasetManifest.installed()
        let preferred = Preferences.shared.lastDatasetID
        if let m = installedDatasets.first(where: { $0.id == preferred }) ?? installedDatasets.first {
            load(dataset: m.id)
        } else {
            phase = .noDataset
        }
    }

    public func load(dataset id: String) {
        phase = .loading
        do {
            let p = try MeshPack(url: AppPaths.packURL(dataset: id))
            let database = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
            let s = AnatomyScene(pack: p, visibleSystems: AnatomySystem.defaultVisible)
            let r = try AnatomyRenderer(pack: p, scene: s)
            r.quality = RenderQuality(rawValue: Preferences.shared.renderQuality) ?? .standard
            r.isDarkBackground = darkBackground
            r.backgroundPalette = backgroundPalette
            r.onStats = { [weak self] st in
                DispatchQueue.main.async { self?.stats = st }
            }
            pack = p
            db = database
            if userStore == nil { userStore = try? AnatomyDB.openUserStore(at: AppPaths.userDataURL) }
            // I dati scritti dalle versioni precedenti nel database dell'atlante
            // passano all'archivio personale, una volta sola.
            if let store = userStore {
                do { try store.adoptUserData(fromAtlas: database) } catch {
                    NSLog("Anatomy3DPro: dati utente non trasferiti: \(error.localizedDescription)")
                }
            }
            scene = s
            s.contextEnabled = contextReferences
            s.contextOpacity = contextOpacity
            s.attachmentProvider = { [weak database, weak p] indices in
                guard let database, let p else { return [] }
                return contextBones(of: indices, db: database, pack: p)
            }
            // Un atlante nuovo riparte dall'atlante: niente della sezione
            // Biomeccanica di quello precedente deve restare.
            motionPlayer = nil
            mode = .atlas
            movement = nil
            movementDiagnostics = []
            motionPlaying = false
            motionPhase = 0
            cameraBeforeBiomechanics = nil
            // I movimenti si preparano in secondo piano fin da ora: quando si
            // apre la sezione Biomeccanica sono già pronti.
            prepareBiomechanicsInBackground(pack: p, database: database)
            renderer = r
            manifest = DatasetManifest.read(from: AppPaths.manifestURL(dataset: id))
            systemCounts = database.counts()
            // Nessuna geometria per un sistema significa nessun interruttore acceso.
            visibleSystems = AnatomySystem.defaultVisible.filter { (systemCounts[$0] ?? 0) > 0 }
            s.visibleSystems = visibleSystems
            s.ghostOthers = ghostOthers
            s.ghostAlpha = Preferences.shared.ghostOpacity
            s.lodBias = lodBias
            #if os(iOS)
            // La mappa d'ombra non distingue i dettagli fini: sul telefono
            // la proiettano i livelli ridotti.
            s.shadowMinLOD = 2
            #endif
            treeRoots = database.roots(kind: treeKind.rawValue)
            resolveAlwaysVisible()
            resolveDistricts(dataset: id)
            refreshBookmarks()
            refreshSavedViews()
            Preferences.shared.lastDatasetID = id
            phase = .ready
            // Con l'atlante aperto si guarda se nel catalogo ce n'è uno più
            // recente: senza rete non succede niente.
            if catalog == nil { refreshCatalog() } else if let c = catalog { noteDatasetUpdate(c) }
            // L'app si apre sempre sulla stessa immagine: lo scheletro intero.
            // Ripristinare l'ultima vista significava riaprire il corpo come
            // l'avevamo lasciato — scorticato, tagliato, con metà strutture
            // nascoste — e non è un punto di partenza. Per tornare a un lavoro
            // preciso ci sono le viste salvate, che si scelgono apposta.
            cameraIsPlaced = false
            // Aprire l'app su una struttura significa vederla: la si inquadra
            // subito, altrimenti resta selezionata da qualche parte fuori campo.
            if let cid = Self.selectOnLaunch {
                selectConcept(cid)
                if !selectedIndices.isEmpty {
                    focusSelection()
                    cameraIsPlaced = true
                }
            }
            redraw()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func resolveAlwaysVisible() {
        guard let db, let scene else { return }
        dentitionIndices = db.meshIndices(nameLike: AnatomyDetails.dentition)
        softTissueDetailIndices = db.meshIndices(nameLike: AnatomyDetails.softTissue)
        nasalCartilageIndices = db.meshIndices(nameLike: AnatomyDetails.nasalCartilage)
        scene.skinSurface = Set(db.meshIndices(nameLike: AnatomyDetails.skinSurface))
        for entry in AnatomyDetails.colors {
            for index in db.meshIndices(nameLike: [entry.pattern]) {
                scene.colorOverrides[index] = entry.color
            }
        }
        for entry in AnatomyDetails.organGrain {
            for index in db.meshIndices(nameLike: [entry.pattern]) {
                scene.organGrain[index] = SIMD2(entry.speckle, entry.vessel)
            }
        }
        for entry in AnatomyDetails.materials {
            for index in db.meshIndices(nameLike: [entry.pattern]) {
                scene.materialOverrides[index] = entry.material
            }
        }
        for index in db.meshIndices(nameLike: ["%cornea"]) {
            scene.setOpacity(AnatomyDetails.corneaOpacity, for: index)
        }
        applyAlwaysVisible()
    }

    func applyAlwaysVisible() {
        guard let scene else { return }
        let hasFace = !visibleSystems.isDisjoint(with: AnatomySystem.facialContext)
        scene.contextHidden = hasFace ? [] : Set(nasalCartilageIndices)
        guard showEyesAndTeeth else {
            scene.alwaysVisible = []
            alwaysVisibleCount = 0
            Preferences.shared.showEyesAndTeeth = false
            redraw()
            return
        }
        var forced = Set(dentitionIndices)
        if !visibleSystems.isDisjoint(with: AnatomySystem.facialContext) {
            forced.formUnion(softTissueDetailIndices)
        }
        scene.alwaysVisible = forced
        alwaysVisibleCount = forced.count
        Preferences.shared.showEyesAndTeeth = true
        redraw()
    }

    public func redraw() { metalView?.requestRedraw() }

    /// Chiamato quando la vista Metal esiste e ha una dimensione: solo qui si
    /// conosce il rapporto d'aspetto reale.
    public func viewportReady(_ view: AnatomyMetalView) {
        metalView = view
        if ProcessInfo.processInfo.environment["ANATOMY_BENCHMARK"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.runBenchmark() }
        }
        renderer?.isDarkBackground = darkBackground
        // Verifiche dell'interfaccia: apertura su un movimento a una fase
        // data (ANATOMY_MOVEMENT, ANATOMY_PHASE), o su una vista isolata.
        let env = ProcessInfo.processInfo.environment
        if let id = env["ANATOMY_MOVEMENT"], let m = MovementCatalog.movement(id: id) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                self.movement = m
                self.setMode(.biomechanics)
                self.resetMotionView(animated: false)
                if let p = env["ANATOMY_PHASE"].flatMap({ Double($0) }) { self.scrubMotion(to: p) }
            }
        }
        if env["ANATOMY_SESSION"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.runBiomechanicsSession() }
        }
        if env["ANATOMY_ISOLATE"] == "1", !selectedIndices.isEmpty {
            isolateSelection()
        }
        if let id = Self.districtOnLaunch, let choice = DistrictChoice.all.first(where: { $0.id == id }) {
            Self.districtOnLaunch = nil
            showDistrict(choice)
            return
        }
        if cameraIsPlaced {
            // Si conserva l'inquadratura decisa prima, adattandola all'aspetto
            // vero della finestra.
            if !selectedIndices.isEmpty {
                renderer?.frameStructures(selectedIndices, aspect: viewAspect, obscuredBottom: obscuredBottom)
            }
            redraw()
        } else {
            frameAll()
        }
    }

    /// Prova di prestazioni sul dispositivo (variabile ANATOMY_BENCHMARK=1):
    /// tempi per fotogramma alla risoluzione reale dello schermo, per gruppo
    /// di sistemi e per componente della resa. Scrive su stdout, che
    /// `devicectl device process launch --console` riporta sul Mac.
    func runBenchmark() {
        guard let renderer, let scene, let view = metalView else { return }
        let w = Int(view.drawableSize.width), h = Int(view.drawableSize.height)
        let saved = (scene.visibleSystems, renderer.shadows, renderer.fiberDetail, scene.fullDetail, renderer.quality)
        func run(_ label: String, _ w: Int, _ h: Int) {
            renderer.camera.yaw = 0.3; renderer.camera.pitch = 0.1
            let r = renderer.benchmark(width: w, height: h, frames: 45)
            print(String(format: "BENCH %-34@ %4dx%-4d mediana %6.2f ms  p95 %6.2f ms  cpu %5.2f ms  %7d tri  %4d chiamate",
                         label as NSString, w, h, r.medianMS, r.p95MS, r.cpuMedianMS, r.triangles, r.drawCalls))
        }
        for (name, preset) in [("scheletro", SystemPreset.scheletrico), ("muscoli", .muscolare), ("tutto", .completo)] {
            scene.visibleSystems = preset.configuration.visible
            renderer.frameAll(aspect: Float(w) / Float(h))
            run("\(name): resa attuale", w, h)
            let coveredLOD = scene.coveredLOD
            scene.coveredLOD = 0; run("\(name): fogli coperti pieni", w, h)
            scene.coveredLOD = coveredLOD; run("\(name): resa attuale (bis)", w, h)
            scene.coveredLOD = 0; run("\(name): fogli coperti pieni (bis)", w, h)
            scene.coveredLOD = coveredLOD
            renderer.shadows = false; run("\(name): senza ombre", w, h); renderer.shadows = true
            renderer.fiberDetail = false; run("\(name): senza fibre e grana", w, h); renderer.fiberDetail = true
            let full = scene.fullDetail; scene.fullDetail = []; run("\(name): fogli ridotti", w, h); scene.fullDetail = full
            run("\(name): risoluzione 2/3", w * 2 / 3, h * 2 / 3)
            renderer.quality = .prestazioni; run("\(name): qualità Prestazioni", w, h); renderer.quality = saved.4
            let bias = scene.lodBias
            scene.lodBias = 0.6; run("\(name): dettaglio 0,6", w, h)
            scene.lodBias = 0.4; run("\(name): dettaglio 0,4", w, h)
            scene.lodBias = bias
            renderer.shadowMapSize = 1024; run("\(name): ombre 1024", w, h)
            scene.shadowMinLOD = 2; run("\(name): ombre 1024 + LOD 2", w, h)
            renderer.shadowMapSize = 2048; run("\(name): ombre LOD 2", w, h); scene.shadowMinLOD = 1
        }
        (scene.visibleSystems, renderer.shadows, renderer.fiberDetail, scene.fullDetail) = (saved.0, saved.1, saved.2, saved.3)
        print("BENCH fine")
        frameAll()
    }

    var viewAspect: Float {
        guard let v = metalView, v.bounds.height > 1 else { return 1.4 }
        return Float(v.bounds.width / v.bounds.height)
    }
}
