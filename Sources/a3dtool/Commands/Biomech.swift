#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Sezione Biomeccanica: verifica di articolazioni, attacchi muscolari e direzioni.

/// `a3dtool biomech-check [--movement <id>]`
///
/// Stampa, per ogni movimento animato, centro e asse dell'articolazione, i
/// muscoli trovati nell'atlante con il tratto in cui si piegano, quanto
/// cambia la loro lunghezza a fine corsa e ciò che il modello non permette
/// di rendere bene. Serve a controllare i dati prima di guardare le immagini.
func runBiomechCheck() throws {
    guard let id = resolveDatasetID(args) else { throw Fail("Nessun dataset installato.") }
    let pack = try MeshPack(url: AppPaths.packURL(dataset: id))
    let db = try AnatomyDB(url: AppPaths.databaseURL(dataset: id))
    let solver = MotionSolver(pack: pack, db: db)
    func f(_ v: SIMD3<Float>) -> String { String(format: "(%.0f, %.0f, %.0f)", v.x, v.y, v.z) }
    func a(_ v: SIMD3<Float>) -> String { String(format: "(%.2f, %.2f, %.2f)", v.x, v.y, v.z) }

    if args.bools.contains("joints") {
        for side in MotionSide.allCases {
            for j in [SkeletonRig.Joint.glenohumeral, .scapulothoracic, .elbow, .radioulnar, .wrist, .hip, .knee, .ankle] {
                let fr = solver.rig.frame(j, side)
                print("\(side.rawValue) \(j.rawValue): centro \(f(fr.pivot)) flessione \(a(fr.flexion)) rotazione \(a(fr.rotation))")
            }
        }
        for k in [SegmentKind.l5, .l3, .l1, .thorax, .c7, .c4, .c1, .skull] {
            print("colonna \(k): centro \(f(solver.rig.spinalFrame(k).pivot))")
        }
        let segments = Dictionary(grouping: solver.rig.boneSegment.values, by: { $0 }).mapValues(\.count)
        print("ossa per segmento: " + Segment.all.map { "\($0.kind)\($0.side.map { "-" + $0.rawValue.prefix(1) } ?? "")=\(segments[$0] ?? 0)" }.joined(separator: " "))
    }

    if args.bools.contains("matrix") {
        // Matrice di copertura in Markdown, per la documentazione.
        print("| Distretto | Movimento | Stato | Muscoli animati | Corda / avvolgenti | Limiti del modello |")
        print("|---|---|---|---|---|---|")
        for m in MovementCatalog.movements {
            guard m.status == .complete else {
                print("| \(m.district.italianName) | \(m.name) | da sviluppare | – | – | – |")
                continue
            }
            let p = solver.prepare(m)
            let wraps = p.units.filter { u in u.muscles.first.flatMap { p.bindings[$0] }?.wraps == true }.count
            let limits = p.diagnostics.isEmpty ? "–" : p.diagnostics.joined(separator: "; ")
            print("| \(m.district.italianName) | \(m.name) | animato | \(p.units.count) su \(m.units.count * (m.side == nil && m.units.allSatisfy { $0.side == nil } ? 2 : 1)) | \(p.units.count - wraps) / \(wraps) | \(limits) |")
        }
        return
    }

    let wanted = args.flags["movement"]
    var problems = 0
    for m in MovementCatalog.complete where wanted == nil || wanted == m.id {
        let p = solver.prepare(m)
        let rest = solver.segments(for: p, excursion: 0), end = solver.segments(for: p, excursion: 1)
        print("\n\(m.id) — \(m.name)")
        print("  asse \(a(p.axisDirection)) per \(f(p.axisPivot)); \(p.units.count) unità, \(p.skeleton.count) strutture dello scheletro")
        // Spostamento di alcune ossa di riferimento da inizio a fine corsa:
        // dice da che parte va il movimento (x+ sinistra, y+ alto, z+ avanti).
        for probe in ["right first metacarpal bone", "right capitate", "right first metatarsal bone", "right patella",
                      "body of sternum", "mandible", "right nasal bone", "left first rib"] {
            guard let mesh = db.allStructures().first(where: { $0.nameEN == probe })?.meshIndex,
                  let b = p.bindings[mesh] else { continue }
            let c = pack.structures[mesh].center
            let d = MotionSolver.posed(c, binding: b, segments: end) - MotionSolver.posed(c, binding: b, segments: rest)
            if simd_length(d) > 4 { print("  sposta \(probe): \(f(d))") }
        }
        for u in p.units {
            guard let first = u.muscles.first, let b = p.bindings[first] else { continue }
            // Lunghezza del percorso origine→inserzione nella posa: per i
            // muscoli avvolgenti è un arco, non una retta.
            func length(_ s: [simd_float4x4], _ e: Float) -> Float {
                let current = solver.bindings(for: p, excursion: e)[first] ?? b
                if !current.wraps {
                    // A corda: conta la distanza fra i due attacchi.
                    return simd_distance(MotionSolver.posed(b.origin, binding: PoseBinding.rigid(b.segmentA), segments: s),
                                         MotionSolver.posed(b.insertion, binding: PoseBinding.rigid(b.segmentB), segments: s))
                }
                var total: Float = 0
                var previous: SIMD3<Float>?
                for k in 0...24 {
                    let q = MotionSolver.posed(simd_mix(b.origin, b.insertion, SIMD3(repeating: Float(k) / 24)),
                                               binding: current, segments: s)
                    if let previous { total += simd_distance(previous, q) }
                    previous = q
                }
                return total
            }
            let l0 = length(rest, 0), l1 = length(end, 1)
            let change = (l1 / max(l0, 0.001) - 1) * 100
            // Un agonista si accorcia, un antagonista si allunga: se non è
            // così, origine e inserzione o il verso dell'asse sono sbagliati.
            var flag = b.wraps ? "  avvolgente" : "  corda"
            // Fogli muscolari a fibre oblique (obliqui dell'addome): una corda
            // sola non ne misura la lunghezza, e non si giudicano.
            // Si giudicano i muscoli a corda. Per gli avvolgenti la misura
            // lungo la corda non vale (un tendine che fa gancio dietro un
            // malleolo, un rotatore arrotolato sull'osso): si verificano a vista.
            if u.unit.bulge >= 0.25 && !b.wraps {
                if u.unit.role == .agonist && change > 2 { flag += "  ✗ agonista che si allunga"; problems += 1 }
                if u.unit.role == .antagonist && change < -2 { flag += "  ✗ antagonista che si accorcia"; problems += 1 }
            }
            let side = u.side == .right ? "dx" : "sx"
            print(String(format: "  %-11@ %-46@ %@ %3d+%d  %4.0f→%4.0f mm (%+3.0f%%)  tratto %.2f–%.2f%@",
                         u.unit.role.rawValue as NSString, u.unit.label.prefix(46) as NSString, side as NSString,
                         u.muscles.count, u.tendons.count, l0, l1, change, b.window.x, b.window.y, flag as NSString))
        }
        for d in p.diagnostics { print("  ⚠︎ \(d)") }
    }
    print(problems == 0 ? "\n✓ fra i muscoli a corda ogni agonista si accorcia e ogni antagonista si allunga"
                        : "\n✗ \(problems) muscoli con variazione di lunghezza opposta al ruolo")
}

#endif
