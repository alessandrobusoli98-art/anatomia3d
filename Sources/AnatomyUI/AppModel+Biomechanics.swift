import Foundation
import Observation
import SwiftUI
import QuartzCore
import simd
import AnatomyCore
import AnatomyRender

// Sezione Biomeccanica: movimenti animati con i muscoli che li producono.
extension AppModel {

    /// Movimenti per distretto, come compaiono in elenco.
    public var movementsByDistrict: [(district: Movement.District, movements: [Movement])] {
        Movement.District.allCases.compactMap { d in
            let m = MovementCatalog.movements.filter { $0.district == d }
            return m.isEmpty ? nil : (d, m)
        }
    }

    /// Crea il lettore dei movimenti e li prepara in secondo piano.
    func prepareBiomechanicsInBackground(pack: MeshPack, database: AnatomyDB) {
        let player = MotionPlayer(pack: pack, db: database)
        motionPlayer = player
        movementsPending = MovementCatalog.complete.count
        player.warmUp(MovementCatalog.complete, databaseURL: database.url) { [weak self] remaining in
            self?.movementsPending = remaining
        }
    }

    public func setMode(_ new: Mode) {
        guard new != mode, let renderer, let scene else { return }
        switch new {
        case .biomechanics:
            // L'atlante resta com'è sotto la posa: si ricorda solo la vista.
            cameraBeforeBiomechanics = renderer.camera
            measureMode = false
            hoveredLabel = nil; hoveredPoint = nil
            if motionPlayer == nil, let pack, let db { motionPlayer = MotionPlayer(pack: pack, db: db) }
            mode = .biomechanics
            show(movement: movement ?? MovementCatalog.complete.first)
        case .atlas:
            mode = .atlas
            renderer.motionClock = nil
            renderer.onMotionTick = nil
            scene.motion = nil
            motionPlaying = false
            if let camera = cameraBeforeBiomechanics { renderer.animate(to: camera) }
            cameraBeforeBiomechanics = nil
            redraw()
        }
    }

    /// Apre un movimento: lo prepara sull'atlante, inquadra il gesto e parte.
    public func show(movement new: Movement?) {
        guard mode == .biomechanics, let new, new.status == .complete,
              let player = motionPlayer, let renderer, let scene else { return }
        movement = new
        player.options = motionOptions
        let prepared = player.load(new)
        movementDiagnostics = prepared.diagnostics

        var clock = AnatomyRenderer.MotionClock()
        clock.rate = motionRate
        clock.loops = motionLoops
        clock.isPlaying = true
        renderer.motionClock = clock
        renderer.onMotionTick = { [weak self] phase in self?.motionTick(phase) }
        motionPlaying = true
        motionPhase = 0
        player.apply(to: scene, phase: 0)
        lastAppliedPhase = 0
        resetMotionView(animated: true)
        redraw()
    }

    /// A ogni fotogramma: la posa segue l'orologio; il cursore si aggiorna
    /// una ventina di volte al secondo, non a ogni fotogramma.
    private func motionTick(_ phase: Double) {
        guard mode == .biomechanics, let player = motionPlayer, let scene else { return }
        // La posa si ricalcola solo se la fase è cambiata: in pausa, ruotando
        // la vista, i fotogrammi riusano quella corrente.
        if phase != lastAppliedPhase {
            player.apply(to: scene, phase: Float(phase))
            lastAppliedPhase = phase
        }
        let now = CACurrentMediaTime()
        let playing = renderer?.motionClock?.isPlaying ?? false
        if now - lastPhasePublish > 0.05 || playing != motionPlaying {
            lastPhasePublish = now
            motionPhase = phase
            if playing != motionPlaying { motionPlaying = playing }
        }
    }

    public func toggleMotionPlayback() {
        guard mode == .biomechanics, renderer?.motionClock != nil else { return }
        let playing = !(renderer?.motionClock?.isPlaying ?? false)
        // Ripartire da fine corsa, senza ripetizione, ricomincia il gesto.
        if playing, !motionLoops, (renderer?.motionClock?.phase ?? 0) > 0.99 { renderer?.motionClock?.phase = 0 }
        renderer?.motionClock?.isPlaying = playing
        motionPlaying = playing
        redraw()
    }

    public func setMotionRate(_ rate: Double) {
        motionRate = rate
        renderer?.motionClock?.rate = rate
        redraw()
    }

    public func setMotionLoops(_ loops: Bool) {
        motionLoops = loops
        renderer?.motionClock?.loops = loops
        redraw()
    }

    /// Scorrimento manuale: ferma la riproduzione e porta il gesto alla fase data.
    public func scrubMotion(to phase: Double) {
        guard mode == .biomechanics else { return }
        renderer?.motionClock?.isPlaying = false
        renderer?.motionClock?.phase = min(max(phase, 0), 0.9999)
        motionPlaying = false
        motionPhase = phase
        if let player = motionPlayer, let scene { player.apply(to: scene, phase: Float(phase)) }
        lastAppliedPhase = phase
        redraw()
    }

    func applyMotionOptions() {
        guard mode == .biomechanics, let player = motionPlayer, let scene else { return }
        player.options = motionOptions
        player.apply(to: scene, phase: Float(renderer?.motionClock?.phase ?? 0))
        redraw()
    }

    /// Riporta l'inquadratura sul gesto, dall'angolo che lo mostra meglio.
    public func resetMotionView(animated: Bool = true) {
        guard mode == .biomechanics, let player = motionPlayer, let movement, let renderer else { return }
        var camera = renderer.camera
        let angles = player.cameraAngles(for: movement)
        camera.yaw = angles.yaw
        camera.pitch = angles.pitch
        let b = player.focusBounds
        camera.frame(boundsMin: b.min, boundsMax: b.max, aspect: viewAspect, padding: 1.14, obscuredBottom: obscuredBottom)
        if animated { renderer.animate(to: camera) } else { renderer.camera = camera }
        redraw()
    }

    /// Escursione corrente (0 = partenza, 1 = fine corsa), per l'indicatore.
    public var motionExcursion: Double { Double(MotionSolver.excursion(phase: Float(motionPhase))) }
}
