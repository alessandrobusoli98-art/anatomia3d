import Foundation
import simd
import AnatomyCore

extension AnatomyScene {

    /// Sceglie i riferimenti di contesto per una vista isolata.
    ///
    /// Restano in scena, come un velo, le ossa che stanno entro la distanza
    /// di dissolvenza dall'ingombro delle strutture isolate, più quelle
    /// indicate in `attached` (le ossa su cui un muscolo si attacca: vanno
    /// mostrate anche se l'inserzione è lontana dal ventre). La distanza di
    /// dissolvenza segue la taglia della struttura: un muscolo della mano
    /// porta con sé poche falangi, un femore mezzo bacino e mezza tibia.
    public func setContext(for indices: [Int], attached: [Int] = []) {
        guard let b = bounds(of: indices) else { clearContext(); return }
        let center = (b.min + b.max) / 2
        let half = (b.max - b.min) / 2
        let size = simd_length(half)
        contextFade = SIMD2(max(6, size * 0.10), min(max(size * 0.95, 55), 230))
        contextFocus = (center, half)

        let own = Set(indices)
        var refs = Set(attached).subtracting(own).subtracting(isolated)
        let s = pack.structures
        for i in 0..<structureCount where !own.contains(i) && !isolated.contains(i) && system(of: i) == .skeletal {
            // Distanza fra la sfera che racchiude l'osso e l'ingombro isolato.
            let q = simd_max(simd_abs(s[i].center - center) - half, .zero)
            if simd_length(q) - s[i].radius < contextFade.y { refs.insert(i) }
        }
        contextStructures = refs
    }

    /// Ricalcola i riferimenti quando cambia l'isolamento.
    func refreshContext() {
        if isolated.isEmpty {
            extraContext = []
            clearContext()
        } else {
            let indices = Array(isolated)
            // Le ossa di attacco si cercano nel database: solo per isolamenti piccoli.
            let attached = indices.count <= Self.detailedIsolationLimit ? (attachmentProvider?(indices) ?? []) : []
            setContext(for: indices, attached: attached + extraContext)
        }
    }

    public func clearContext() {
        contextStructures = []
        contextFocus = nil
    }
}

/// Ciò che accompagna una struttura quando la si isola.
///
/// Un muscolo senza i suoi tendini finisce nel vuoto, tagliato dove il dataset
/// separa ventre e tendine: lo si isola con i tendini e con le impronte di
/// origine e inserzione, che ne mostrano gli attacchi sulle ossa di contesto.
/// Un tendine, al contrario, porta il suo muscolo come riferimento velato.
public func isolationCompanions(of indices: [Int], db: AnatomyDB, pack: MeshPack) -> (joined: [Int], context: [Int]) {
    var joined = Set<Int>(), context = Set<Int>()
    for i in indices {
        let concept = pack.conceptID(of: i)
        guard let s = db.structure(conceptID: concept) else { continue }
        func mesh(_ c: String) -> Int? { db.structure(conceptID: c)?.meshIndex }
        switch s.system {
        case .muscular:
            for t in db.tendons(ofMuscle: concept) { if let m = mesh(t) { joined.insert(m) } }
            for f in db.footprints(ofMuscle: concept) { if let m = mesh(f.concept) { joined.insert(m) } }
        case .tendon:
            for r in db.related(to: concept) where r.kind == .partOf && !r.incoming {
                if let m = mesh(r.conceptID) { context.insert(m) }
            }
        default: break
        }
    }
    let own = Set(indices)
    return (Array(joined.subtracting(own)), Array(context.subtracting(own).subtracting(joined)))
}

/// Ossa su cui si attaccano le strutture date: dalle impronte di origine e
/// inserzione del muscolo (o del muscolo a cui appartiene un tendine).
public func contextBones(of indices: [Int], db: AnatomyDB, pack: MeshPack) -> [Int] {
    var out = Set<Int>()
    for i in indices {
        let concept = pack.conceptID(of: i)
        var muscles = [concept]
        // Un tendine porta le ossa del suo muscolo.
        muscles += db.related(to: concept).filter { $0.kind == .partOf && !$0.incoming }.map(\.conceptID)
        for m in muscles {
            for f in db.footprints(ofMuscle: m) {
                if let bone = f.bone, let mesh = db.structure(conceptID: bone)?.meshIndex { out.insert(mesh) }
            }
        }
    }
    return Array(out)
}
