import Foundation
import QuartzCore
import simd
import AnatomyCore
import AnatomyRender

// Sessione d'uso automatica della sezione Biomeccanica e delle viste isolate.
//
// Percorre ciò che farebbe una persona — entrare nella sezione, aprire ogni
// movimento, usare i comandi, tornare all'atlante, isolare una struttura — e
// a ogni passo verifica lo stato dell'app e misura il tempo per fotogramma.
// Gira nell'app vera, quindi su ogni piattaforma su cui l'app gira:
//
//   ANATOMY_SESSION=1 Anatomy3DPro                       (Mac)
//   SIMCTL_CHILD_ANATOMY_SESSION=1 xcrun simctl launch … (simulatore)
//   Scripts/ios-session.sh                               (iPhone o iPad collegato)
//
// Il rapporto esce sulla console (righe «SESSION …») e in
// Application Support/Anatomy3DPro/session-report.txt.
extension AppModel {

    public static var sessionReportURL: URL { AppPaths.applicationSupport.appendingPathComponent("session-report.txt") }

    func runBiomechanicsSession() {
        guard let renderer, let scene, let view = metalView else { return }
        var lines: [String] = []
        var failures = 0
        func log(_ s: String) { lines.append(s); print("SESSION " + s) }
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            if !ok { failures += 1 }
            log((ok ? "ok    " : "FALLITO ") + name + (detail.isEmpty ? "" : " — " + detail))
        }
        func near(_ a: OrbitCamera, _ b: OrbitCamera) -> Bool {
            simd_distance(a.target, b.target) < 1 && abs(a.distance - b.distance) < 1
                && abs(a.yaw - b.yaw) < 0.01 && abs(a.pitch - b.pitch) < 0.01
        }
        let width = max(Int(view.drawableSize.width), 64), height = max(Int(view.drawableSize.height), 64)
        #if os(iOS)
        let platform = "iOS"
        #else
        let platform = "macOS"
        #endif
        log("piattaforma \(platform), vista \(width)×\(height) pixel, dispositivo \(renderer.deviceName)")

        // La vista si sospende quando la finestra non è visibile (app
        // lanciata da terminale, in secondo piano): la sessione fa avanzare
        // comunque i fotogrammi, così gesto e telecamera si muovono come a
        // finestra visibile. Su simulatore e dispositivo la vista non è sospesa.
        let pump = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { _ in
            if view.isPaused { view.draw() }
        }
        log("vista \(view.isPaused ? "sospesa (finestra non visibile): fotogrammi comandati dalla sessione" : "attiva")")

        var steps: [(delay: Double, run: () -> Void)] = []
        func step(after delay: Double = 0.15, _ run: @escaping () -> Void) { steps.append((delay, run)) }

        // Stato dell'atlante prima di entrare: deve tornare identico.
        selectConcept("FMA24474")
        // La telecamera si fotografa all'ingresso nella sezione: su iPhone la
        // selezione fa partire un'inquadratura, che deve prima finire.
        var atlasCamera = renderer.camera
        let atlasSelection = selectedIndices
        let atlasSystems = scene.visibleSystems
        let atlasHidden = scene.hidden
        var times: [(String, Double, Double)] = []

        step(after: 1.2) {
            check("atlante caricato con una selezione", !atlasSelection.isEmpty)
            atlasCamera = renderer.camera
            self.setMode(.biomechanics)
            check("ingresso in Biomeccanica", self.mode == .biomechanics && scene.motion != nil && renderer.motionClock != nil)
            check("la riproduzione parte da sola", self.motionPlaying && renderer.isAnimating)
            check("la selezione dell'atlante resta sotto la posa", self.selectedIndices == atlasSelection)
        }
        step(after: 0.6) {
            check("il gesto avanza con il tempo", (renderer.motionClock?.phase ?? 0) > 0.02,
                       String(format: "fase %.2f dopo 0,6 s", renderer.motionClock?.phase ?? 0))
            let before = self.selectedIndices
            self.handleSelect(at: SIMD2(Float(width) / 2, Float(height) / 2), modifier: .none)
            check("un clic sul modello non seleziona in Biomeccanica", self.selectedIndices == before)
            self.resetAll()
            check("«Ripristina» non azzera l'atlante sotto la posa", scene.visibleSystems == atlasSystems && self.mode == .biomechanics)
        }

        for movement in MovementCatalog.complete {
            step(after: 0.05) {
                let started = CACurrentMediaTime()
                self.show(movement: movement)
                let openMS = (CACurrentMediaTime() - started) * 1000
                let prepared = self.motionPlayer?.prepared
                let found = prepared?.units.count ?? 0
                check("apre «\(movement.name)»", self.movement?.id == movement.id && scene.motion != nil && found > 0,
                           String(format: "%d unità muscolari, apertura %.0f ms", found, openMS))
                // Scorrimento manuale a metà e a fine corsa, poi misura.
                self.scrubMotion(to: 0.24)
                let mid = scene.motion?.segments ?? []
                self.scrubMotion(to: 0.48)
                let end = scene.motion?.segments ?? []
                let moved = zip(mid, end).contains { simd_distance($0.columns.3, $1.columns.3) > 0.5 || simd_distance($0.columns.0, $1.columns.0) > 0.01 }
                check("  il cursore porta il gesto a fine corsa", !self.motionPlaying && moved && abs(self.motionExcursion - 1) < 0.01)
                let r = renderer.benchmark(width: width, height: height, frames: 24)
                times.append((movement.id, r.medianMS, r.worstMS))
                check("  resa entro 16,67 ms", r.medianMS < 16.67, String(format: "mediana %.2f ms, peggiore %.2f ms", r.medianMS, r.worstMS))
            }
        }

        step {
            // Comandi di riproduzione e opzioni sull'ultimo movimento.
            self.toggleMotionPlayback()
            check("riproduzione riparte dopo lo scorrimento", self.motionPlaying)
            self.setMotionRate(0.25)
            check("rallentatore ¼×", renderer.motionClock?.rate == 0.25)
            self.setMotionLoops(false)
            check("ripetizione disattivabile", renderer.motionClock?.loops == false)
            self.setMotionRate(1); self.setMotionLoops(true)
            let all = scene.motion?.opacity.count ?? 0
            self.motionOptions.showSkeleton = false
            let noSkeleton = scene.motion?.opacity.count ?? 0
            self.motionOptions.showSkeleton = true
            self.motionOptions.showAntagonists = false
            let noAntagonists = scene.motion?.opacity.count ?? 0
            self.motionOptions.showAntagonists = true
            check("opzioni: scheletro e antagonisti si nascondono", noSkeleton < all && noAntagonists < all,
                       "\(all) strutture, \(noSkeleton) senza scheletro, \(noAntagonists) senza antagonisti")
            self.motionOptions.roleColors = false
            check("opzioni: colori dei ruoli disattivabili", scene.motion?.tints.isEmpty == true)
            self.motionOptions.roleColors = true
            // Asse e piano: disegnati dal renderer sul centro dell'articolazione, in posa.
            self.motionOptions.showAxis = true
            if let p = self.motionPlayer?.prepared, let m = scene.motion, let axis = m.axis {
                let w = m.segments[p.axisParent] * SIMD4(p.axisPivot, 1)
                check("asse e piano sul centro dell'articolazione", simd_distance(axis.pivot, SIMD3(w.x, w.y, w.z)) < 0.5 && axis.radius > 10)
            } else {
                check("asse e piano sul centro dell'articolazione", false, "assenti dalla scena")
            }
            self.motionOptions.showAxis = false
            check("asse e piano si nascondono", scene.motion?.axis == nil)
            self.motionOptions.showAxis = true
            var camera = renderer.camera
            camera.yaw += 0.8; camera.distance *= 1.4
            renderer.camera = camera
            self.resetMotionView(animated: false)
            check("ripristino dell'inquadratura", abs(renderer.camera.yaw - camera.yaw) > 0.1)
            check("tasto spazio: pausa", self.handleKey(" ", flags: []) && !self.motionPlaying)
        }
        step {
            self.setMode(.atlas)
            check("uscita: posa e orologio rimossi", scene.motion == nil && renderer.motionClock == nil && self.mode == .atlas)
            check("uscita: selezione, sistemi e strutture nascoste intatti",
                       self.selectedIndices == atlasSelection && scene.visibleSystems == atlasSystems && scene.hidden == atlasHidden)
        }
        step(after: 0.9) {
            check("uscita: la telecamera torna dov'era", near(renderer.camera, atlasCamera))
            // Viste isolate con riferimenti di contesto.
            self.selectConcept("FMA22558")
            self.isolateSelection()
            let isolated = scene.isolated.count
            check("vista isolata: il muscolo porta tendini e impronte", self.isolationActive && isolated > 1, "\(isolated) strutture isolate")
            check("vista isolata: riferimenti di contesto presenti", !scene.contextStructures.isEmpty && scene.contextFocus != nil,
                       "\(scene.contextStructures.count) ossa di riferimento")
            self.contextReferences = false
            check("contesto: si nasconde", scene.contextEnabled == false)
            self.contextReferences = true
            self.contextOpacity = 0.6
            check("contesto: opacità regolabile", abs(scene.contextOpacity - 0.6) < 0.001)
            self.contextOpacity = 0.38
            let r = renderer.benchmark(width: width, height: height, frames: 24)
            check("vista isolata: resa entro 16,67 ms", r.medianMS < 16.67, String(format: "mediana %.2f ms", r.medianMS))
            self.clearIsolation()
            check("uscita dall'isolamento: riferimenti rimossi", scene.contextStructures.isEmpty && scene.isolated.isEmpty)
        }
        step {
            let medians = times.map(\.1).sorted()
            if let worst = times.max(by: { $0.2 < $1.2 }), !medians.isEmpty {
                log(String(format: "tempi su %d movimenti: mediana %.2f ms, movimento più lento «%@» %.2f ms (peggiore %.2f ms)",
                           times.count, medians[medians.count / 2], worst.0 as NSString,
                           times.max(by: { $0.1 < $1.1 })?.1 ?? 0, worst.2))
            }
            log("livello del regolatore di qualità a fine sessione: \(renderer.adaptiveLevel)")
            log(failures == 0 ? "ESITO: tutti i controlli superati" : "ESITO: \(failures) controlli falliti")
            pump.invalidate()
            try? (lines.joined(separator: "\n") + "\n").write(to: Self.sessionReportURL, atomically: true, encoding: .utf8)
            if ProcessInfo.processInfo.environment["ANATOMY_SESSION_EXIT"] == "1" { exit(failures == 0 ? 0 : 1) }
        }

        // I passi partono quando i movimenti sono pronti, uno dopo l'altro.
        func runNext(_ index: Int) {
            guard index < steps.count else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + steps[index].delay) {
                steps[index].run()
                runNext(index + 1)
            }
        }
        func waitUntilReady(_ attempts: Int) {
            if self.movementsPending == 0 || attempts <= 0 {
                log("movimenti pronti: \(MovementCatalog.complete.count - self.movementsPending) su \(MovementCatalog.complete.count)")
                runNext(0)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { waitUntilReady(attempts - 1) }
            }
        }
        waitUntilReady(600)
    }
}
