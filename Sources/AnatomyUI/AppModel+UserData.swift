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

// Ricerca, segnalibri, note e viste salvate.
extension AppModel {
    // MARK: - Ricerca, segnalibri, viste

    func runSearch() {
        guard let db else { searchResults = []; return }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        searchResults = q.count >= 2 ? db.search(q, limit: 80) : []
    }

    public func children(of node: String) -> [TaxonomyNode] {
        db?.children(of: node, kind: treeKind.rawValue) ?? []
    }

    public func setTreeKind(_ kind: TreeKind) {
        treeKind = kind
        treeRoots = db?.roots(kind: kind.rawValue) ?? []
    }

    public func structures(ofConcept id: String) -> [AnatomyDB.SearchHit] {
        db?.structures(ofConcept: id) ?? []
    }

    public func related(to conceptID: String) -> [AnatomyDB.RelatedStructure] {
        db?.related(to: conceptID) ?? []
    }

    public func ancestry(of conceptID: String) -> [TaxonomyNode] {
        db?.ancestry(of: conceptID, kind: "partOf") ?? []
    }

    public func toggleBookmark() {
        guard let userData, let s = primary else { return }
        _ = userData.toggleBookmark(s.conceptID)
        refreshBookmarks()
    }

    public var primaryIsBookmarked: Bool {
        guard let s = primary else { return false }
        return bookmarks.contains { $0.conceptID == s.conceptID }
    }

    func refreshBookmarks() {
        guard let db, let userData else { return }
        bookmarks = userData.bookmarks().compactMap { cid in
            guard let s = db.structure(conceptID: cid) else { return nil }
            return AnatomyDB.SearchHit(conceptID: s.conceptID, nameEN: s.nameEN, nameIT: s.nameIT,
                                       system: s.system, meshIndex: s.meshIndex)
        }
    }

    public func saveNote() {
        guard let userData, let s = primary else { return }
        userData.setNote(noteDraft, for: s.conceptID)
        lastMessage = "Annotazione salvata."
    }

    public func currentViewState() -> AnatomyViewState? {
        guard let renderer, let scene, let pack else { return nil }
        // In Biomeccanica la vista da ricordare è quella dell'atlante sotto
        // la posa, non l'inquadratura del gesto.
        let c = mode == .biomechanics ? (cameraBeforeBiomechanics ?? renderer.camera) : renderer.camera
        return AnatomyViewState(
            cameraTarget: [c.target.x, c.target.y, c.target.z],
            cameraDistance: c.distance, cameraYaw: c.yaw, cameraPitch: c.pitch,
            visibleSystems: visibleSystems.map(\.rawValue),
            systemOpacity: Dictionary(uniqueKeysWithValues: systemOpacity.map { (String($0.key.rawValue), $0.value) }),
            hiddenStructures: scene.hidden.map { pack.conceptID(of: $0) },
            isolatedStructures: scene.isolated.map { pack.conceptID(of: $0) },
            selected: selection.map(\.conceptID),
            clipEnabled: clipEnabled, clipAxis: clipAxis.rawValue, clipOffset: clipOffset,
            clipFlipped: clipFlipped, explode: explode, ghostOthers: ghostOthers)
    }

    public func apply(viewState v: AnatomyViewState) {
        guard let renderer, let scene, let pack else { return }
        var c = renderer.camera
        if v.cameraTarget.count == 3 { c.target = SIMD3(v.cameraTarget[0], v.cameraTarget[1], v.cameraTarget[2]) }
        c.distance = v.cameraDistance; c.yaw = v.cameraYaw; c.pitch = v.cameraPitch
        renderer.camera = c
        visibleSystems = Set(v.visibleSystems.compactMap { AnatomySystem(rawValue: $0) })
        scene.visibleSystems = visibleSystems
        systemOpacity = Dictionary(uniqueKeysWithValues: v.systemOpacity.compactMap { k, value in
            UInt32(k).flatMap { AnatomySystem(rawValue: $0) }.map { ($0, value) }
        })
        scene.systemOpacity = systemOpacity
        let indexOf = pack.indexByConceptID
        scene.hidden = Set(v.hiddenStructures.compactMap { indexOf[$0] })
        scene.isolated = Set(v.isolatedStructures.compactMap { indexOf[$0] })
        isolationActive = !scene.isolated.isEmpty
        hiddenCount = scene.hidden.count
        selectedIndices = v.selected.compactMap { indexOf[$0] }
        scene.selected = selectedIndices
        refreshSelectionCards()
        explode = v.explode; scene.explode = v.explode
        clipEnabled = v.clipEnabled
        clipAxis = ClipPlane.Axis(rawValue: v.clipAxis) ?? .sagittal
        clipOffset = v.clipOffset; clipFlipped = v.clipFlipped
        scene.clip = clipEnabled ? ClipPlane(axis: clipAxis, offset: clipOffset, flipped: clipFlipped) : nil
        ghostOthers = v.ghostOthers; scene.ghostOthers = v.ghostOthers
        redraw()
    }

    /// Vero quando c'è una sessione precedente da poter riprendere.
    public var hasPreviousSession: Bool { Preferences.shared.lastViewState != nil }

    /// Riporta la scena a com'era alla chiusura precedente. L'app non lo fa
    /// da sola all'avvio: si apre sempre sullo scheletro intero, e tornare
    /// all'ultimo lavoro è una scelta esplicita.
    public func restorePreviousSession() {
        guard let saved = Preferences.shared.lastViewState else { return }
        apply(viewState: saved)
    }

    /// Conservata fra una sessione e l'altra per `restorePreviousSession()`.
    public func persistViewState() {
        Preferences.shared.lastViewState = currentViewState()
        Preferences.shared.showLabels = showLabels
    }

    func refreshSavedViews() {
        savedViews = userData?.savedViews() ?? []
    }

    public func saveCurrentView(name: String) {
        guard let userData, let state = currentViewState() else { return }
        userData.saveView(name: name.isEmpty ? "Vista \(savedViews.count + 1)" : name, payload: state.encodedString())
        refreshSavedViews()
        lastMessage = "Vista salvata."
    }

    public func restore(view: AnatomyDB.SavedView) {
        guard let state = AnatomyViewState.decode(view.payload) else { return }
        apply(viewState: state)
    }

    public func delete(view: AnatomyDB.SavedView) {
        userData?.deleteView(id: view.id)
        refreshSavedViews()
    }
}
