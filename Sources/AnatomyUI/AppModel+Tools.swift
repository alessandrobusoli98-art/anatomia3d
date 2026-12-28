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

// Esportazione, misurazione e scorciatoie.
extension AppModel {
    // MARK: - Esportazione

    public func exportScreenshot(scale: Int = 2) {
        guard let renderer, let view = metalView else { return }
        let width = max(Int(view.drawableSize.width) * scale / 2 * 2, 2)
        let height = max(Int(view.drawableSize.height) * scale / 2 * 2, 2)
        guard let image = renderer.renderImage(width: width, height: height),
              let data = Platform.pngData(from: image) else {
            lastMessage = "Esportazione non riuscita."
            return
        }
        let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
        let name = "anatomia-\(stamp)-\(Int(Date().timeIntervalSince1970) % 100000).png"

        #if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = name
        try? FileManager.default.createDirectory(at: Platform.exportDirectory, withIntermediateDirectories: true)
        panel.directoryURL = Platform.exportDirectory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        #else
        try? FileManager.default.createDirectory(at: Platform.exportDirectory, withIntermediateDirectories: true)
        let url = Platform.exportDirectory.appendingPathComponent(name)
        #endif

        do {
            try data.write(to: url)
            exportedImageURL = url
            lastMessage = "Immagine salvata: \(url.lastPathComponent) (\(image.width)×\(image.height))"
        } catch {
            lastMessage = "Scrittura non riuscita: \(error.localizedDescription)"
        }
    }

    // MARK: - Misurazione

    public func clearMeasurement() {
        measurePoints = []
        redraw()
    }

    public func measurePointsOnScreen(viewSize: SIMD2<Float>) -> [SIMD2<Float>] {
        guard let renderer else { return [] }
        return measurePoints.compactMap { p in
            guard let s = renderer.camera.project(p, viewSize: viewSize) else { return nil }
            return SIMD2(s.x, s.y)
        }
    }

    // MARK: - Scorciatoie da tastiera gestite nel visualizzatore

    public func handleKey(_ key: String, flags: KeyModifiers) -> Bool {
        if mode == .biomechanics {
            // Qui i tasti dell'atlante azzererebbero la scena sotto la posa.
            switch key {
            case " ": toggleMotionPlayback(); return true
            case "r", "f": resetMotionView(); return true
            default: return false
            }
        }
        switch key {
        case "i": isolateSelection(); return true
        case "h": hideSelection(); return true
        case "r": resetAll(); return true
        case "f": focusSelection(); return true
        case "a": apply(preset: .anterior); return true
        case "p": apply(preset: .posterior); return true
        case "s": apply(preset: .superior); return true
        case "l": apply(preset: .left); return true
        case "d": apply(preset: .right); return true
        case "m": setMeasureMode(!measureMode); if !measureMode { clearMeasurement() }; return true
        case "g": setGhostOthers(!ghostOthers); return true
        case "\u{1b}": clearSelection(); return true      // Esc
        default: return false
        }
    }
}
