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

// Distretti corporei.
extension AppModel {
    // MARK: - Distretti


    func resolveDistricts(dataset id: String) {
        guard let db, let pack else { return }
        meshDistricts = Array(repeating: [], count: pack.structureCount)
        let full = FullDetailList.load(dataset: id)
        scene?.fullDetail = Set(db.allStructures().compactMap { full.contains($0.conceptID) ? $0.meshIndex : nil })
        #if os(iOS)
        var covered: [Int: [Int]] = [:]
        for (sheet, covers) in CoveredSheets.bodyparts3d {
            guard let si = db.structure(conceptID: sheet)?.meshIndex else { continue }
            let ci = covers.compactMap { db.structure(conceptID: $0)?.meshIndex }
            if ci.count == covers.count { covered[si] = ci }
        }
        scene?.coveredBy = covered
        scene?.coveredLOD = 1
        #endif
        if let map = JunctionMap.load(dataset: id) {
            scene?.loadJunctions(map, tendonOf: Self.tendonMuscleIndices(db))
        }
        guard let map = DistrictMap.load(dataset: id) else { hasDistricts = false; return }
        for s in db.allStructures() {
            guard let mi = s.meshIndex, mi < meshDistricts.count else { continue }
            meshDistricts[mi] = map.places(of: s.conceptID)
        }
        hasDistricts = true
    }

    /// Provenienza registrata dei campi di una struttura (vuota per gli
    /// atlanti che non la registrano).
    public func fieldSources(of concept: String) -> [String: FieldSource] {
        db?.fieldSources(of: concept) ?? [:]
    }

    /// Regione da mostrare nella scheda: il distretto calcolato dalla
    /// geometria, perché quella del nome sbaglia ("long head of biceps
    /// femoris" finiva nella testa).
    public func regionName(of s: AnatomyStructure) -> String {
        if let mi = s.meshIndex, mi < meshDistricts.count, let e = meshDistricts[mi].first {
            return e.district.italianName
        }
        return s.region.italianName
    }

    /// Indice di mesh del muscolo di ogni porzione tendinea.
    public static func tendonMuscleIndices(_ db: AnatomyDB) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for t in db.allStructures() where t.system == .tendon {
            guard let ti = t.meshIndex,
                  let m = db.related(to: t.conceptID).first(where: { $0.kind == .partOf && !$0.incoming }),
                  let mi = db.structure(conceptID: m.conceptID)?.meshIndex else { continue }
            out[ti] = mi
        }
        return out
    }

    /// Isola una parte del corpo con tutti i sistemi accesi e la inquadra di
    /// fronte, come una tavola. Con nil si torna al corpo intero.
    public func showDistrict(_ choice: DistrictChoice?) {
        guard let scene, let renderer else { return }
        district = choice
        scene.clearIsolation()
        isolationActive = false
        clearSelection()
        guard let choice else {
            scene.districtFilter = nil
            frameAll()
            return
        }
        let indices = meshDistricts.indices.filter { choice.contains(any: meshDistricts[$0]) }
        scene.districtFilter = Set(indices)
        // Si inquadra ciò che si vede con i sistemi accesi: lo scheletro di un
        // braccio, non anche i vasi spenti che arrivano più in là.
        let visible = indices.filter { scene.isVisible($0) }
        renderer.frame(visible.isEmpty ? indices : visible, from: .anterior, aspect: viewAspect,
                       obscuredBottom: obscuredBottom)
        redraw()
    }

    public func isolateSelection() {
        guard mode == .atlas, let scene, !selectedIndices.isEmpty else { return }
        // Il muscolo si isola con tendini e impronte; il tendine tiene il suo
        // muscolo come riferimento.
        var isolated = selectedIndices
        var extraContext: [Int] = []
        if let db, let pack {
            let companions = isolationCompanions(of: selectedIndices, db: db, pack: pack)
            isolated += companions.joined
            extraContext = companions.context
        }
        scene.extraContext = extraContext
        scene.isolate(isolated)
        isolationActive = true
        redraw()
    }

    public func clearIsolation() {
        guard mode == .atlas else { return }
        scene?.clearIsolation()
        isolationActive = false
        redraw()
    }

    public func hideSelection() {
        guard mode == .atlas else { return }
        guard let scene, !selectedIndices.isEmpty else { return }
        for i in selectedIndices { scene.hidden.insert(i) }
        hiddenCount = scene.hidden.count
        clearSelection()
    }

    public func showHidden() {
        scene?.hidden.removeAll()
        hiddenCount = 0
        redraw()
    }

    public func resetAll() {
        // In Biomeccanica l'atlante sotto la posa deve restare com'è.
        guard mode == .atlas else { resetMotionView(); return }
        guard let scene, let renderer, let pack else { return }
        let systems = AnatomySystem.defaultVisible.filter { (systemCounts[$0] ?? 0) > 0 }
        scene.reset(visibleSystems: systems)
        district = nil
        // Il ripristino azzera anche colori e trasparenze propri di denti,
        // occhi e gengive: senza riapplicarli i denti prendevano il colore
        // dell'apparato digerente, a cui appartengono nel dataset.
        resolveAlwaysVisible()
        visibleSystems = systems
        systemOpacity = [:]
        explode = 0; layerDepthMin = 0; clipEnabled = false; clipOffset = 0; clipFlipped = false
        isolationActive = false; hiddenCount = 0
        scene.ghostOthers = ghostOthers
        clearSelection()
        measurePoints = []
        renderer.camera.target = pack.center
        renderer.frameAll(aspect: viewAspect, animated: true)
        redraw()
    }
}
