import XCTest
import simd
@testable import AnatomyRender

/// Lo zoom deve portare dove si indica: prima andava sempre verso il centro
/// del corpo, e una volta vicini non c'era modo di raggiungere una mano.
final class CameraTests: XCTestCase {

    /// Punto del mondo, sul piano del bersaglio, che cade in `ndc` sullo schermo.
    private func project(_ world: SIMD3<Float>, _ c: OrbitCamera, aspect: Float) -> SIMD2<Float> {
        let clip = c.viewProjection(aspect: aspect) * SIMD4(world, 1)
        return SIMD2(clip.x, clip.y) / clip.w
    }

    func testZoomTowardAPointKeepsThatPointStill() {
        var c = OrbitCamera()
        c.yaw = 0.6; c.pitch = 0.2
        let aspect: Float = 0.5
        let ndc = SIMD2<Float>(0.55, -0.4)
        // Il punto del mondo sotto le dita, sul piano focale.
        let halfH = c.distance * tan(c.fovY / 2)
        let v = c.viewMatrix
        let right = SIMD3(v.columns.0.x, v.columns.1.x, v.columns.2.x)
        let up = SIMD3(v.columns.0.y, v.columns.1.y, v.columns.2.y)
        let world = c.target + right * (ndc.x * halfH * aspect) + up * (ndc.y * halfH)
        XCTAssertEqual(project(world, c, aspect: aspect).x, ndc.x, accuracy: 1e-3)

        c.zoom(factor: 0.3, toward: ndc, aspect: aspect)
        let after = project(world, c, aspect: aspect)
        XCTAssertEqual(after.x, ndc.x, accuracy: 1e-3)
        XCTAssertEqual(after.y, ndc.y, accuracy: 1e-3)
        XCTAssertEqual(c.distance, 600, accuracy: 0.5)
    }

    func testZoomAtTheCentreLeavesTheTargetWhereItWas() {
        var c = OrbitCamera()
        c.target = SIMD3(10, 900, -4)
        c.zoom(factor: 0.5, toward: .zero, aspect: 1.6)
        XCTAssertEqual(simd_length(c.target - SIMD3(10, 900, -4)), 0, accuracy: 1e-3)
    }
}
