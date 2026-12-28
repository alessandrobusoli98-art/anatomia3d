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

// Selezione, visibilità e strati.
extension AppModel {
    // MARK: - Selezione

    public func structure(at meshIndex: Int) -> AnatomyStructure? {
        guard let pack, let db, meshIndex >= 0, meshIndex < pack.structureCount else { return nil }
        let cid = pack.conceptID(of: meshIndex)
        if var s = db.structure(conceptID: cid) {
            if s.meshIndex == nil { s.meshIndex = meshIndex }
            return s
        }
        // Ripiego sui dati del pack se il database non contiene il concetto.
        let rec = pack.structures[meshIndex]
        return AnatomyStructure(conceptID: cid, meshIndex: meshIndex, nameEN: pack.name(of: meshIndex),
                                system: AnatomySystem(rawValue: rec.system) ?? .unclassified,
                                region: BodyRegion(rawValue: rec.region) ?? .unknown,
                                laterality: Laterality(rawValue: rec.laterality) ?? .unpaired)
    }

    public func select(meshIndex: Int?, modifier: PointerModifier = .none) {
        guard let scene else { return }
        guard let index = meshIndex else {
            if modifier == .none { clearSelection() }
            return
        }
        switch modifier {
        case .none:
            selectedIndices = [index]
        case .additive:
            if !selectedIndices.contains(index) { selectedIndices.append(index) }
        case .subtractive:
            selectedIndices.removeAll { $0 == index }
        }
        scene.selected = selectedIndices
        refreshSelectionCards()
        redraw()
    }

    public func selectConcept(_ conceptID: String, exclusive: Bool = true) {
        guard let db, let scene else { return }
        var indices = db.meshIndices(ofConcept: conceptID)
        if indices.isEmpty, let s = db.structure(conceptID: conceptID), let mi = s.meshIndex {
            indices = [mi]
        }
        guard !indices.isEmpty else { return }
        selectedIndices = exclusive ? indices : Array(Set(selectedIndices + indices))
        scene.selected = selectedIndices
        refreshSelectionCards()
        // Rende visibile ciò che è stato scelto, anche se il suo sistema è spento.
        var turnedOn = false
        for i in indices {
            let sys = scene.system(of: i)
            if !visibleSystems.contains(sys) {
                visibleSystems.insert(sys)
                turnedOn = true
            }
            scene.hidden.remove(i)
        }
        scene.visibleSystems = visibleSystems
        // Accendere un sistema per mostrare la struttura scelta cambia la
        // scena: da quel momento nessuna delle viste preimpostate la descrive
        // più, e la barra non deve continuare a indicarne una.
        if turnedOn { activePreset = nil }
        redraw()
    }

    public func clearSelection() {
        selectedIndices = []
        selection = []
        scene?.selected = []
        redraw()
    }

    func refreshSelectionCards() {
        selection = selectedIndices.prefix(12).compactMap { structure(at: $0) }
        if let first = selection.first, let userData {
            noteDraft = userData.note(for: first.conceptID) ?? ""
        } else {
            noteDraft = ""
        }
    }

    public var primary: AnatomyStructure? { selection.first }

    // MARK: - Visibilità, strati, isolamento

    public func setVisible(_ visible: Bool, system: AnatomySystem) {
        activePreset = nil
        if visible { visibleSystems.insert(system) } else { visibleSystems.remove(system) }
        scene?.visibleSystems = visibleSystems
        redraw()
    }

    public func setOnly(system: AnatomySystem) {
        activePreset = nil
        visibleSystems = [system]
        scene?.visibleSystems = visibleSystems
        redraw()
    }

    public func showAllSystems() {
        activePreset = nil
        visibleSystems = Set(AnatomySystem.allCases.filter { (systemCounts[$0] ?? 0) > 0 })
        scene?.visibleSystems = visibleSystems
        redraw()
    }

    public func setOpacity(_ value: Float, system: AnatomySystem) {
        systemOpacity[system] = value
        scene?.systemOpacity[system] = value
        redraw()
    }

    public func setStructureOpacity(_ value: Float, index: Int) {
        scene?.setOpacity(value, for: index)
        redraw()
    }

    public func structureOpacity(_ index: Int) -> Float {
        scene?.opacity(index) ?? 1
    }

    public func setLayerDepthMin(_ value: Int) {
        layerDepthMin = value
        scene?.layerDepthMin = value
        redraw()
    }

    public func setGhostOthers(_ value: Bool) {
        ghostOthers = value
        scene?.ghostOthers = value
        Preferences.shared.ghostOthersOnSelect = value
        redraw()
    }

    public func setExplode(_ value: Float) {
        explode = value
        scene?.explode = value
        redraw()
    }

    public func setQuality(_ value: RenderQuality) {
        quality = value
        renderer?.quality = value
        Preferences.shared.renderQuality = value.rawValue
        redraw()
    }

    public func setBackgroundPalette(_ value: BackgroundPalette) {
        backgroundPalette = value
        renderer?.backgroundPalette = value
        Preferences.shared.backgroundPalette = value.rawValue
        if darkBackground {
            darkBackground = false
            renderer?.isDarkBackground = false
            Preferences.shared.darkBackground = false
        }
        redraw()
    }

    public func setLODBias(_ value: Float) {
        lodBias = value
        scene?.lodBias = value
        Preferences.shared.lodBias = value
        redraw()
    }

    public func setClip(enabled: Bool? = nil, axis: ClipPlane.Axis? = nil, offset: Float? = nil, flipped: Bool? = nil) {
        if let e = enabled { clipEnabled = e }
        if let a = axis { clipAxis = a }
        if let o = offset { clipOffset = o }
        if let f = flipped { clipFlipped = f }
        scene?.clip = clipEnabled ? ClipPlane(axis: clipAxis, offset: clipOffset, flipped: clipFlipped) : nil
        redraw()
    }

    // MARK: - Significato delle viste

    public func showViewHint(_ preset: OrbitCamera.Preset) {
        viewHintTask?.cancel()
        withAnimation(.spring(duration: 0.28)) { viewHint = preset }
    }

    public func hideViewHint(after seconds: Double) {
        viewHintTask?.cancel()
        viewHintTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.viewHint = nil }
        }
    }
}
