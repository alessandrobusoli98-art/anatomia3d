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

// Telecamera ed eventi dal visualizzatore.
extension AppModel {
    // MARK: - Telecamera

    public func apply(preset: OrbitCamera.Preset) {
        renderer?.apply(preset: preset)
        redraw()
    }

    /// Attiva o spegne la misura; in Biomeccanica resta spenta.
    public func setMeasureMode(_ on: Bool) {
        measureMode = on && mode == .atlas
        redraw()
    }


    public func focusSelection() {
        guard let renderer, !selectedIndices.isEmpty else { return }
        renderer.frameStructures(selectedIndices, aspect: viewAspect, obscuredBottom: obscuredBottom)
        redraw()
    }

    /// Vista di partenza sul soggetto: di fronte e per intero, oppure sul
    /// distretto isolato. Selezione, strati e trasparenze restano come sono:
    /// cambia solo la telecamera.
    public func resetView() {
        guard let renderer else { return }
        if district != nil, let scene, let filter = scene.districtFilter {
            let visible = filter.filter { scene.isVisible($0) }
            renderer.frame(Array(visible.isEmpty ? filter : visible), from: .anterior, aspect: viewAspect,
                           obscuredBottom: obscuredBottom)
            redraw()
            return
        }
        renderer.frameAll(aspect: viewAspect, animated: true, from: .anterior, obscuredBottom: obscuredBottom)
        redraw()
    }

    public func frameAll() {
        guard mode == .atlas else { resetMotionView(); return }
        renderer?.frameAll(aspect: viewAspect, animated: true)
        redraw()
    }

    public var orientationLabel: String {
        renderer?.camera.nearestPreset.italianName ?? "—"
    }

    // MARK: - Eventi dal visualizzatore

    public func handleSelect(at pixel: SIMD2<Float>, modifier: PointerModifier) {
        // In Biomeccanica le strutture sono in posa: selezione e misura
        // lavorano sulla geometria a riposo e lì non hanno senso.
        guard mode == .atlas else { return }
        guard let renderer, let view = metalView else { return }
        let drawable = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
        let index = renderer.pick(atPixel: pixel, drawableSize: drawable)
        if measureMode, let index, let scene {
            let scale = Float(Platform.scaleFactor(of: view))
            let ray = renderer.camera.ray(atViewPoint: pixel / scale,
                                          viewSize: SIMD2(Float(view.bounds.width), Float(view.bounds.height)))
            if let p = scene.raycast(origin: ray.origin, direction: ray.direction, structure: index) {
                if measurePoints.count >= 2 { measurePoints.removeAll() }
                measurePoints.append(p)
                redraw()
                return
            }
        }
        select(meshIndex: index, modifier: modifier)
    }

    public func handleDoubleClick(at pixel: SIMD2<Float>) {
        guard mode == .atlas else { resetMotionView(); return }
        guard let renderer, let view = metalView else { return }
        let drawable = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
        guard let index = renderer.pick(atPixel: pixel, drawableSize: drawable) else {
            // Doppio tocco sul vuoto: si torna alla vista di partenza.
            resetView()
            return
        }
        select(meshIndex: index)
        renderer.frameStructures([index], aspect: viewAspect, obscuredBottom: obscuredBottom)
        redraw()
    }

    public func handleHover(at pixel: SIMD2<Float>?) {
        guard mode == .atlas, showLabels, let renderer, let view = metalView, let pixel else {
            if hoveredLabel != nil { hoveredLabel = nil; hoveredPoint = nil }
            return
        }
        let drawable = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
        let scale = Platform.scaleFactor(of: view)
        let point = CGPoint(x: CGFloat(pixel.x) / scale, y: CGFloat(pixel.y) / scale)
        guard let index = renderer.pick(atPixel: pixel, drawableSize: drawable, tolerance: 3) else {
            if hoveredLabel != nil { hoveredLabel = nil; hoveredPoint = nil }
            return
        }
        let name = structure(at: index)?.displayName ?? pack?.name(of: index)
        hoveredPoint = point
        if name != hoveredLabel { hoveredLabel = name }
    }
}
