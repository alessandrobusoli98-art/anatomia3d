import XCTest
import simd
import Metal
@testable import AnatomyRender
@testable import AnatomyCore

/// Le strutture condivise con gli shader hanno la disposizione scritta a mano
/// in due linguaggi: questi numeri sono gli stessi degli `static_assert` in
/// Shaders.metal. Se cambiano qui devono cambiare là.
final class RenderLayoutTests: XCTestCase {
    func testSharedLayoutsMatchTheShaders() {
        XCTAssertEqual(MemoryLayout<StructureProps>.stride, 176)
        XCTAssertEqual(MemoryLayout<RenderUniforms>.stride, 672)
        XCTAssertEqual(RenderUniforms.segmentCount, Segment.count)
        XCTAssertEqual(RenderUniforms.bufferLength, 672 + 36 * 64)
    }

    /// Gli shader si compilano all'avvio dell'app: qui si compilano nel test,
    /// con i loro `static_assert` sulle dimensioni condivise con Swift.
    func testShadersCompile() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("nessun dispositivo Metal") }
        let library = try AnatomyRenderer.makeLibrary(device: device)
        for name in ["anatomy_vertex", "shadow_vertex", "anatomy_fragment", "anatomy_pick_fragment"] {
            XCTAssertNotNil(library.makeFunction(name: name), "funzione \(name) assente")
        }
    }

    /// Il regolatore scende dopo un terzo di secondo di fotogrammi lenti,
    /// risale solo dopo tre secondi di margine, e non oscilla nel mezzo.
    func testQualityGovernor() {
        var g = QualityGovernor()
        for _ in 0..<19 { g.note(frameMS: 22) }
        XCTAssertEqual(g.level, 0)
        g.note(frameMS: 22)
        XCTAssertEqual(g.level, 1)
        XCTAssertFalse(g.ambientOcclusion); XCTAssertTrue(g.shadows)
        for _ in 0..<400 { g.note(frameMS: 12) }          // né lento né veloce: resta dov'è
        XCTAssertEqual(g.level, 1)
        for _ in 0..<60 { g.note(frameMS: 30) }
        XCTAssertEqual(g.level, QualityGovernor.maxLevel)
        XCTAssertFalse(g.shadows); XCTAssertFalse(g.fiberDetail)
        for _ in 0..<179 { g.note(frameMS: 5) }
        XCTAssertEqual(g.level, QualityGovernor.maxLevel)
        g.note(frameMS: 5)
        XCTAssertEqual(g.level, QualityGovernor.maxLevel - 1)
        for _ in 0..<1000 { g.note(frameMS: 5) }
        XCTAssertEqual(g.level, 0)
    }
}
