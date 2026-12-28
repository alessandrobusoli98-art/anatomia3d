import XCTest
import simd
@testable import AnatomyCore
@testable import AnatomyImport

/// La separazione fra ventre e tendine decide che cosa l'atlante colora di
/// bianco: un errore qui non rompe niente, mostra semplicemente anatomia
/// sbagliata. Questi test tengono fermi i punti dove è già andata storta.
final class TendonSplitTests: XCTestCase {

    /// Cilindro lungo l'asse Y fra `from` e `to`, con raggio variabile.
    private func spindle(from: Float, to: Float, segments: Int = 40, sides: Int = 12,
                         radius: (Float) -> Float) -> TendonSplit.Mesh {
        var positions: [SIMD3<Float>] = []
        for i in 0...segments {
            let t = Float(i) / Float(segments)
            let y = from + (to - from) * t
            let r = radius(t)
            for k in 0..<sides {
                let a = Float(k) / Float(sides) * 2 * .pi
                positions.append(SIMD3(cos(a) * r, y, sin(a) * r))
            }
        }
        var indices: [UInt32] = []
        for i in 0..<segments {
            for k in 0..<sides {
                let a = UInt32(i * sides + k)
                let b = UInt32(i * sides + (k + 1) % sides)
                let c = UInt32((i + 1) * sides + k)
                let d = UInt32((i + 1) * sides + (k + 1) % sides)
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        return TendonSplit.Mesh(positions: positions, indices: indices)
    }

    func testPlaneSplitKeepsEveryTriangleOnOneSideOrTheOther() {
        let mesh = spindle(from: -100, to: 100) { _ in 10 }
        let (below, above) = TendonSplit.split(mesh, axis: SIMD3(0, 1, 0), offset: 7)
        XCTAssertGreaterThan(below.triangleCount, 0)
        XCTAssertGreaterThan(above.triangleCount, 0)
        // Tagliando si aggiungono triangoli, mai se ne perdono.
        XCTAssertGreaterThanOrEqual(below.triangleCount + above.triangleCount, mesh.triangleCount)

        for p in below.positions { XCTAssertLessThanOrEqual(p.y, 7.001) }
        for p in above.positions { XCTAssertGreaterThanOrEqual(p.y, 6.999) }
    }

    /// Ogni triangolo tagliato deve guardare dove guardava l'originale. La
    /// prima versione del taglio ne capovolgeva alcuni, e sul retto del
    /// femore la giunzione con il tendine compariva come una tacca scura.
    func testPlaneSplitKeepsTheWindingOfEveryTriangle() {
        // Cilindro con le facce rivolte all'esterno; un piano obliquo lo
        // taglia, e un secondo piano passa esattamente sui vertici di un anello.
        let mesh = spindle(from: -100, to: 100) { _ in 10 }
        for (axis, offset) in [(simd_normalize(SIMD3<Float>(0.3, 1, 0.1)), Float(3)),
                               (SIMD3<Float>(0, 1, 0), Float(-100 + 200.0 / 40 * 17))] {
            let (below, above) = TendonSplit.split(mesh, axis: axis, offset: offset)
            for part in [below, above] {
                var k = 0
                while k + 2 < part.indices.count {
                    let a = part.positions[Int(part.indices[k])]
                    let b = part.positions[Int(part.indices[k + 1])]
                    let c = part.positions[Int(part.indices[k + 2])]
                    k += 3
                    let n = simd_cross(b - a, c - a)
                    let area = simd_length(n) * 0.5
                    XCTAssertGreaterThan(area, 1e-4, "triangolo degenere dal taglio")
                    let centre = (a + b + c) / 3
                    let radial = SIMD3<Float>(centre.x, 0, centre.z)
                    XCTAssertGreaterThan(simd_dot(n, radial), 0, "triangolo capovolto dal taglio")
                }
            }
        }
    }

    func testPlaneSplitPreservesTotalArea() {
        func area(_ m: TendonSplit.Mesh) -> Float {
            var total: Float = 0
            for k in stride(from: 0, to: m.indices.count - 2, by: 3) {
                let a = m.positions[Int(m.indices[k])]
                let b = m.positions[Int(m.indices[k + 1])]
                let c = m.positions[Int(m.indices[k + 2])]
                total += simd_length(simd_cross(b - a, c - a)) * 0.5
            }
            return total
        }
        let mesh = spindle(from: -60, to: 60) { t in 6 + 10 * sin(t * .pi) }
        let (below, above) = TendonSplit.split(mesh, axis: simd_normalize(SIMD3<Float>(0.2, 1, 0)), offset: -13)
        XCTAssertEqual(area(below) + area(above), area(mesh), accuracy: area(mesh) * 0.002)
    }

    /// Il verso della componente principale è arbitrario. Se non lo si
    /// orienta, «prossimale» e «distale» finiscono scambiati a seconda di
    /// come converge l'iterazione: è già successo, e sul sito il tendine
    /// distale del retto del femore compariva all'anca.
    func testPrincipalAxisPointsAwayFromTheBodyCentre() {
        // Muscolo di un arto: vicino all'origine in alto, lontano in basso.
        let limb = spindle(from: -500, to: -100) { _ in 20 }
        let (centre, axis) = TendonSplit.principalAxis(limb.positions)
        let t = limb.positions.map { simd_dot($0 - centre, axis) }
        let near = centre + axis * t.min()!
        let far = centre + axis * t.max()!
        XCTAssertLessThan(simd_length(near), simd_length(far))

        // Lo stesso muscolo specchiato verso l'alto deve dare l'esito opposto
        // in coordinate, ma la stessa regola: la punta lontana è a t massimo.
        let mirrored = TendonSplit.Mesh(
            positions: limb.positions.map { SIMD3($0.x, -$0.y, $0.z) },
            indices: limb.indices)
        let (c2, a2) = TendonSplit.principalAxis(mirrored.positions)
        let t2 = mirrored.positions.map { simd_dot($0 - c2, a2) }
        XCTAssertLessThan(simd_length(c2 + a2 * t2.min()!),
                          simd_length(c2 + a2 * t2.max()!))
    }

    /// Il taglio cade sulla strozzatura quando questa è vicina all'impronta.
    func testCutRetreatsToTheWaistWhenItIsNearTheFootprint() {
        // Ventre al centro, strozzatura a y = 460, impronta sulla punta.
        let mesh = spindle(from: 100, to: 500) { t in t < 0.9 ? 8 + 22 * sin(t / 0.9 * .pi) : 4 }
        let cuts = TendonSplit.cuts(positions: mesh.positions, footprints: [(488, 500)])
        let cut = try! XCTUnwrap(cuts.first { $0.label == "distale" })
        XCTAssertGreaterThan(cut.offset, 420)
        XCTAssertLessThan(cut.offset, 482)
    }

    /// Quando la strozzatura è lontana il confine resta sull'impronta: è la
    /// regola che tiene corto il tendine del sartorio, invece di dichiarare
    /// tendinea tutta la parte assottigliata del muscolo.
    func testCutStaysOnTheFootprintWhenTheWaistIsFarAway() {
        // Strozzatura a y = 300, quasi 200 mm prima dell'impronta.
        let mesh = spindle(from: 100, to: 500) { t in t < 0.5 ? 8 + 22 * sin(t / 0.5 * .pi) : 4 }
        let cuts = TendonSplit.cuts(positions: mesh.positions, footprints: [(488, 500)])
        let cut = try! XCTUnwrap(cuts.first { $0.label == "distale" })
        XCTAssertEqual(cut.offset, 488, accuracy: 2)
    }

    /// Senza impronta a un'estremità non si taglia: la geometria da sola non
    /// basta a dire dove finisce il muscolo.
    func testNoCutWithoutAFootprintAtEitherEnd() {
        let mesh = spindle(from: 100, to: 500) { t in t < 0.9 ? 8 + 22 * sin(t / 0.9 * .pi) : 4 }
        XCTAssertTrue(TendonSplit.cuts(positions: mesh.positions, footprints: [(290, 310)]).isEmpty)
    }

    /// Su un ventre senza strozzatura non c'è tendine da separare: tagliare
    /// comunque vorrebbe dire colorare di bianco del muscolo.
    func testNoCutOnAMuscleThatNeverNarrows() {
        let mesh = spindle(from: 100, to: 400) { t in 20 + 6 * sin(t * .pi) }
        XCTAssertTrue(TendonSplit.cuts(positions: mesh.positions, footprints: [(388, 400)]).isEmpty)
    }

    func testAttachmentSystemHasItsOwnIdentity() {
        // Un raw value nuovo non deve sovrascrivere un sistema esistente.
        XCTAssertEqual(AnatomySystem(rawValue: 18), .attachment)
        XCTAssertEqual(AnatomySystem.attachment.italianName, "Inserzioni")
        XCTAssertNotEqual(AnatomySystem.attachment.baseColor.0, AnatomySystem.skeletal.baseColor.0)
        XCTAssertEqual(AnatomyRelation.Kind.attachmentOf.italianName(incoming: true), "Punto di attacco")
        XCTAssertEqual(AnatomyRelation.Kind.attachmentOf.italianName(incoming: false), "Inserzione di")
    }
}
