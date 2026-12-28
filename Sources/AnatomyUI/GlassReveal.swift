import SwiftUI
import MetalKit
import simd
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// Rivelo in vetro del marchio all'avvio dell'applicazione.
//
// Stesso effetto della pagina iniziale del sito, stessa matematica: la molla
// che fa crescere la goccia, la goccia che si distende in tessera, il logo
// che esce dall'ingrandimento mentre il bordo lo piega in colore, e infine il
// vetro che lo lascia andare.
//
// Lo shader è in Resources/GlassReveal.metal e deriva da
// zanwei/glass-icon-reveal (MIT). Qui c'è tutto il resto: il campo di
// distanza del segno, la cronologia a molla e la vista che la disegna.

// MARK: - Uniform

/// Rispecchia campo per campo `GlassUniforms` in GlassReveal.metal.
/// Prima gli scalari, poi i vettori a due, poi quelli a quattro: così le due
/// dichiarazioni hanno lo stesso allineamento senza doverlo imporre a mano.
struct GlassUniforms {
    var tile: Float = 256
    var texSize: Float = Float(GlassLogoAsset.textureSize)
    var boxFrac: Float = GlassLogoAsset.boxFraction
    var plateScale: Float = 0
    var shapeN: Float = 2
    var cornerN: Float = 5
    var optics: Float = 1
    var plateAlpha: Float = 0
    var logoHalf: Float = 0.7
    var bold: Float = 0
    var blur: Float = 0
    var frost: Float = 0
    var dome: Float = 0
    var drop: Float = 1
    var pinch: Float = 0
    var tilt: Float = 0
    var rim: Float = 1
    var halo: Float = 0
    var shadow: Float = 0
    var ghost: Float = 0
    var ripR: Float = 1
    var ripA: Float = 0
    var bare: Float = 0
    var reach: Float = 0
    var cornerPull: Float = 1
    var streak: Float = 0
    var widen: Float = 0
    var slab: Float = 0
    var etaSpread: Float = 0.06
    var focus: Float = 0
    var focusK: Float = 1
    var focusSplit: Float = 0
    var rimLine: Float = 0.09
    var cornerOn: Float = 0
    var dissolve: Float = 0
    var glow: Float = 0
    var faceDisp: Float = 0
    var vivid: Float = 0.85
    var disp: Float = 1
    var doubleBevel: Float = 1
    var bevelW: Float = 0.2
    var spec: Float = 1
    var iconPlate: Float = 0
    var useColor: Float = 0
    var lightScene: Float = 0
    var lightGlass: Float = 0
    var keep: Float = 0
    var sheen: Float = 1
    var sweep: Float = 0
    var lightAng: Float = 0
    var center: SIMD2<Float> = .zero
    var logoOff: SIMD2<Float> = .zero
    var pad: SIMD2<Float> = .zero
    var bg: SIMD4<Float> = .zero
    var plateCol: SIMD4<Float> = .zero
    var logoCol: SIMD4<Float> = .one
}

// MARK: - Impostazioni

/// I numeri che danno al vetro il suo carattere. I valori sono quelli della
/// variante scura del sito, perché l'app apre su fondo scuro.
struct GlassRevealStyle {
    var opticalDepth: Float = 0.75
    var dispersion: Float = 0.9
    var colorBleed: Float = 0.45
    var doubleBevel: Float = 1
    var bevelWidth: Float = 0.22
    var corner: Float = 5
    var cornerPull: Float = 1.4
    var cornerWidth: Float = 1.2
    var cornerFocus: Float = 0.4
    var edgeSmear: Float = 1.2
    var stretch: Float = 0
    var tilt: Float = 0
    var bulge: Float = 1
    var specular: Float = 1
    var halo: Float = 1
    var shadow: Float = 0
    var ripple: Float = 0.5
    var bounce: Float = 0
    var response: Float = 0.42
    var startSize: Float = 0.2
    var startZoom: Float = 2.1
    var glide: Float = 2.3
    /// Secondi in cui il vetro tiene il logo prima di lasciarlo andare.
    var present: Float = 1.9
    var drift: Float = 0.05
    var swell: Float = 0.5
    var focus: Float = 1
    var sheen: Float = 1
    var lightTurn: Float = 0.9

    var tileSize: CGFloat = 256
    var logoScale: Float = 0.62
    var finalScale: Float = 1
    var logoOffset: SIMD2<Float> = .zero
    var iconPlate = true
    /// Finire sulla tessera piatta — l'icona — invece che sul solo segno.
    var keepPlate = true
    var background = SIMD3<Float>(0.043, 0.051, 0.063)
    var plateColor = SIMD3<Float>(0.186, 0.492, 0.825)
    var logoColor = SIMD3<Float>(1, 1, 1)

    /// Dal momento in cui il vetro lascia il logo a tutto fermo.
    static let tail: Float = 1.1
    var duration: Float { present + Self.tail }
}

// MARK: - Cronologia a molla

private func clamp01(_ x: Float) -> Float { min(1, max(0, x)) }
private func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
private func smoothStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}
private func smootherStep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clamp01((x - a) / (b - a))
    return t * t * t * (t * (t * 6 - 15) + 10)
}
private func luminance(_ c: SIMD3<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }

/// Risposta al gradino di una molla rilasciata a t = 0, da 0 verso 1.
/// `damping` 1 significa nessun rimbalzo; `response` è il periodo in secondi.
private func spring(_ t: Float, _ response: Float, _ damping: Float) -> Float {
    guard t > 0 else { return 0 }
    let w = 2 * Float.pi / response
    if damping >= 1 { return 1 - exp(-w * t) * (1 + w * t) }
    let wd = w * (1 - damping * damping).squareRoot()
    return 1 - exp(-damping * w * t) * (cos(wd * t) + (damping * w) / wd * sin(wd * t))
}

/// Quando la molla raggiunge un dato livello, per bisezione.
private func timeToReach(_ level: Float, _ response: Float, _ damping: Float) -> Float {
    var lo: Float = 0, hi: Float = 3
    for _ in 0..<40 {
        let mid = (lo + hi) / 2
        if spring(mid, response, damping) < level { lo = mid } else { hi = mid }
    }
    return hi
}

extension GlassUniforms {
    /// Tutto il movimento vive qui; lo shader vede solo i numeri che ne escono.
    static func frame(at T: Float, style P: GlassRevealStyle) -> GlassUniforms {
        var u = GlassUniforms()
        let tx = P.present
        let keep: Float = P.keepPlate ? 1 : 0
        let damping = 1 - P.bounce
        let grow = spring(T + 0.01, P.response, damping)
        let tl = timeToReach(0.85, P.response, damping) - 0.01   // la goccia tocca: parte l'onda
        let tm = timeToReach(0.92, P.response, damping) - 0.01   // e si distende in tessera
        let morph = spring(T - tm, 0.4, 1)
        let drop = 1 - smoothStep(0.05, 1, morph)
        let appear = smoothStep(0, 0.08, T)
        let drift = P.drift * spring(T - 0.3, 2.2, 1)
        // Un quarto dell'ingrandimento se ne va con la goccia che atterra, il
        // resto scorre piano: il logo resta grande contro il bordo, dove il
        // vetro lo piega di più.
        let zoomIn = 0.25 * spring(T, 0.7, 1) + 0.75 * smootherStep(0, P.glide, T)
        let settle = spring(T - 0.5, 2.4, 1)
        let exit = spring(T - tx, 0.95, 1)
        let release = spring(T - tx - 0.05, 0.65, 1)
        let dome = 0.15 * P.bulge * (1 - smoothStep(0.4, 0.95, grow))
        let view = (1 + (P.startZoom - 1) * (1 - zoomIn)) * (1 - 0.045 * settle) * mixf(1, P.finalScale, exit)
        let bandW = mixf(P.bevelWidth, max(P.bevelWidth, 0.4), drop)
        let plateScale = mixf(P.startSize, 1, grow) * (1 + drift)
            * (1 + 0.14 * release * (1 - keep)) * (1 - keep * 0.03 * release)

        u.plateScale = plateScale
        u.shapeN = mixf(2, P.corner, morph)
        u.cornerN = P.corner
        u.optics = 1 - smoothStep(0.55, 1, release)
        u.plateAlpha = keep > 0 ? appear : appear * (1 - smoothStep(0.45, 1, release))
        u.logoHalf = P.logoScale * view
        u.logoOff = P.logoOffset * view
        u.keep = keep
        u.sheen = P.sheen
        u.sweep = mixf(-1.6, 1.6, smootherStep(0.9, tx - 0.1, T))
        u.lightAng = P.lightTurn * smootherStep(0.4, tx + 0.4, T)
        u.bold = P.swell * 0.03 * (1 - zoomIn)
        u.blur = P.focus * 0.05 * (1 - smoothStep(0.3, 0.95, grow))
        u.frost = P.focus * (1 - smoothStep(0.5, 0.95, grow))
        u.pinch = 0.38 * P.stretch * smoothStep(0.1, 0.9, morph) * smoothStep(0.75, 0.97, zoomIn)
        u.tilt = P.tilt
        u.dome = dome
        u.drop = drop
        u.rim = 1 + 0.8 * drop
        u.halo = P.halo * (0.5 + 0.5 * drop) * (1 - keep * release)
        u.shadow = max(P.shadow * smoothStep(0.45, 0.8, grow) * (1 - smoothStep(0, 0.6, morph)),
                       0.8 * P.shadow * keep * release)
        u.ghost = smoothStep(0, 0.03, T) * (1 - smoothStep(0.04, 0.08, T))
        u.ripR = 1 + 0.9 * max(0, T - tl)
        u.ripA = P.ripple * smoothStep(tl, tl + 0.06, T) * exp(-max(0, T - tl) / 0.6)
        u.bare = (1 - keep) * smoothStep(tx - 0.25, tx, T)
        u.reach = bandW * plateScale
        u.cornerPull = P.cornerPull
        u.streak = P.edgeSmear
        u.widen = P.cornerWidth
        u.slab = 0.3 * P.opticalDepth
        u.etaSpread = 0.06
        u.focus = P.cornerFocus
        u.focusK = 1
        u.focusSplit = 0.056 * P.colorBleed
        u.rimLine = 0.09
        u.cornerOn = smoothStep(0.35, 1, morph)
        u.glow = 0.012 * P.colorBleed
        u.faceDisp = 0.012 * P.dispersion
        u.vivid = 0.85
        u.dissolve = release
        u.disp = P.dispersion
        u.doubleBevel = P.doubleBevel
        u.bevelW = bandW * (1 - release)
        u.spec = P.specular
        u.iconPlate = P.iconPlate ? 1 : 0
        u.useColor = 0
        u.lightScene = luminance(P.background) > 0.5 ? 1 : 0
        u.lightGlass = luminance(P.iconPlate ? P.plateColor : P.background) > 0.5 ? 1 : 0
        u.bg = SIMD4(P.background, 1)
        u.plateCol = SIMD4(P.plateColor, 1)
        u.logoCol = SIMD4(P.logoColor, 1)
        return u
    }
}

// MARK: - Il segno e il suo campo di distanza

/// Il marchio preparato per lo shader: una texture con il colore e una con la
/// distanza con segno dal contorno.
///
/// Costruire il campo costa qualche decina di millisecondi, quindi si fa una
/// volta sola e si tiene: riaprire una finestra non deve rifarlo.
final class GlassLogoAsset {
    static let textureSize = 1024
    static let boxFraction: Float = 0.75

    let sdf: MTLTexture
    let color: MTLTexture

    private static var cached: GlassLogoAsset?

    static func shared(device: MTLDevice) -> GlassLogoAsset? {
        if let cached { return cached }
        guard let asset = GlassLogoAsset(device: device) else { return nil }
        cached = asset
        return asset
    }

    private init?(device: MTLDevice) {
        let n = Self.textureSize
        guard let url = Bundle.module.url(forResource: "LogoMark", withExtension: "png"),
              let image = Platform.cgImage(contentsOf: url) else { return nil }

        // Il segno si ritaglia sui pixel visibili e si inscrive nel riquadro
        // del logo, lasciando attorno lo spazio che il campo di distanza usa.
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let probe = CGContext(data: &pixels, width: n, height: n, bitsPerComponent: 8,
                                    bytesPerRow: n * 4, space: space, bitmapInfo: info) else { return nil }
        let sw = CGFloat(image.width), sh = CGFloat(image.height)
        let s0 = min(CGFloat(n) / sw, CGFloat(n) / sh)
        let dx0 = (CGFloat(n) - sw * s0) / 2, dy0 = (CGFloat(n) - sh * s0) / 2
        probe.draw(image, in: CGRect(x: dx0, y: dy0, width: sw * s0, height: sh * s0))

        var x0 = n, y0 = n, x1 = -1, y1 = -1
        for y in 0..<n {
            for x in 0..<n where pixels[(y * n + x) * 4 + 3] > 8 {
                x0 = min(x0, x); x1 = max(x1, x)
                y0 = min(y0, y); y1 = max(y1, y)
            }
        }
        guard x1 >= x0 else { return nil }
        let bw = CGFloat(x1 - x0 + 1), bh = CGFloat(y1 - y0 + 1)
        let s = CGFloat(Float(n) * Self.boxFraction) / max(bw, bh)

        var fitted = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &fitted, width: n, height: n, bitsPerComponent: 8,
                                  bytesPerRow: n * 4, space: space, bitmapInfo: info) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: CGFloat(n) / 2 - (CGFloat(x0) + bw / 2 - dx0) * s,
                                   y: CGFloat(n) / 2 - (CGFloat(y0) + bh / 2 - dy0) * s,
                                   width: sw * s0 * s, height: sh * s0 * s))

        let field = Self.signedDistance(alphaOf: fitted, size: n)

        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true)
        colorDesc.usage = [.shaderRead]
        guard let colorTex = device.makeTexture(descriptor: colorDesc) else { return nil }
        fitted.withUnsafeBytes { raw in
            colorTex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0,
                             withBytes: raw.baseAddress!, bytesPerRow: n * 4)
        }

        let sdfDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Float, width: n, height: n, mipmapped: false)
        sdfDesc.usage = [.shaderRead]
        guard let sdfTex = device.makeTexture(descriptor: sdfDesc) else { return nil }
        field.withUnsafeBytes { raw in
            sdfTex.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0,
                           withBytes: raw.baseAddress!, bytesPerRow: n * 4)
        }

        // I livelli ridotti della texture di colore servono solo quando si
        // mostrano i colori originali del logo; qui si generano comunque,
        // perché lo shader li campiona in ogni caso.
        if let queue = device.makeCommandQueue(),
           let buffer = queue.makeCommandBuffer(),
           let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: colorTex)
            blit.endEncoding()
            buffer.commit()
            buffer.waitUntilCompleted()
        }

        self.color = colorTex
        self.sdf = sdfTex
    }

    /// Campo di distanza con segno dal canale alfa, metodo TinySDF: positivo
    /// fuori dal segno, negativo dentro, in unità di texture.
    private static func signedDistance(alphaOf pixels: [UInt8], size n: Int) -> [Float] {
        let count = n * n
        let inf: Double = 1e20
        var outer = [Double](repeating: 0, count: count)
        var inner = [Double](repeating: 0, count: count)
        for i in 0..<count {
            let a = Double(pixels[i * 4 + 3]) / 255
            if a >= 1 { outer[i] = 0; inner[i] = inf }
            else if a <= 0 { outer[i] = inf; inner[i] = 0 }
            else {
                let d = 0.5 - a
                outer[i] = d > 0 ? d * d : 0
                inner[i] = d < 0 ? d * d : 0
            }
        }
        var f = [Double](repeating: 0, count: n)
        var z = [Double](repeating: 0, count: n + 1)
        var v = [Int](repeating: 0, count: n)
        euclidean(&outer, n, &f, &v, &z, inf)
        euclidean(&inner, n, &f, &v, &z, inf)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count {
            out[i] = Float((outer[i].squareRoot() - inner[i].squareRoot()) / Double(n))
        }
        return out
    }

    private static func euclidean(_ grid: inout [Double], _ n: Int,
                                  _ f: inout [Double], _ v: inout [Int],
                                  _ z: inout [Double], _ inf: Double) {
        for x in 0..<n { pass(&grid, offset: x, stride: n, n: n, &f, &v, &z, inf) }
        for y in 0..<n { pass(&grid, offset: y * n, stride: 1, n: n, &f, &v, &z, inf) }
    }

    /// Trasformata di distanza esatta su una riga (Felzenszwalb & Huttenlocher).
    private static func pass(_ grid: inout [Double], offset: Int, stride: Int, n: Int,
                             _ f: inout [Double], _ v: inout [Int],
                             _ z: inout [Double], _ inf: Double) {
        v[0] = 0
        z[0] = -inf
        z[1] = inf
        f[0] = grid[offset]
        var k = 0
        for q in 1..<n {
            f[q] = grid[offset + q * stride]
            let q2 = Double(q * q)
            var s: Double = 0
            repeat {
                let r = v[k]
                s = (f[q] - f[r] + q2 - Double(r * r)) / Double(q - r) / 2
                if s <= z[k] { k -= 1 } else { break }
            } while k > -1
            k += 1
            v[k] = q
            z[k] = s
            z[k + 1] = inf
        }
        k = 0
        for q in 0..<n {
            while z[k + 1] < Double(q) { k += 1 }
            let r = v[k]
            let qr = Double(q - r)
            grid[offset + q * stride] = f[r] + qr * qr
        }
    }
}

// MARK: - Vista Metal

/// Disegna il rivelo e avvisa quando ha finito.
final class GlassRevealMetalView: MTKView {
    var style = GlassRevealStyle()
    var onFinished: (() -> Void)?

    private var pipeline: MTLRenderPipelineState?
    private var sampler: MTLSamplerState?
    private var asset: GlassLogoAsset?
    private var queue: MTLCommandQueue?
    private var start: CFTimeInterval = 0
    private var announced = false
    private let reduceMotion: Bool

    init(style: GlassRevealStyle, onFinished: (() -> Void)?) {
        self.style = style
        self.onFinished = onFinished
        #if os(macOS)
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        reduceMotion = UIAccessibility.isReduceMotionEnabled
        #endif
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        setup()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("non supportato") }

    private func setup() {
        guard let device else { return }
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        isPaused = false
        enableSetNeedsDisplay = false
        #if os(macOS)
        layer?.isOpaque = true
        #else
        isOpaque = true
        #endif
        clearColor = MTLClearColor(red: Double(style.background.x), green: Double(style.background.y),
                                   blue: Double(style.background.z), alpha: 1)
        queue = device.makeCommandQueue()
        asset = GlassLogoAsset.shared(device: device)

        guard let url = Bundle.module.url(forResource: "GlassReveal", withExtension: "metal"),
              let source = try? String(contentsOf: url, encoding: .utf8) else { return }
        let options = MTLCompileOptions()
        options.mathMode = .fast
        guard let library = try? device.makeLibrary(source: source, options: options) else { return }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "glass_vertex")
        desc.fragmentFunction = library.makeFunction(name: "glass_fragment")
        desc.colorAttachments[0].pixelFormat = colorPixelFormat
        pipeline = try? device.makeRenderPipelineState(descriptor: desc)

        let sd = MTLSamplerDescriptor()
        sd.minFilter = .linear
        sd.magFilter = .linear
        sd.mipFilter = .linear
        sd.sAddressMode = .clampToEdge
        sd.tAddressMode = .clampToEdge
        sampler = device.makeSamplerState(descriptor: sd)

        start = CACurrentMediaTime()
        // Chi preferisce meno movimento vede un fotogramma fermo e la vista
        // si chiude subito: l'introduzione non deve mai essere un ostacolo.
        if reduceMotion {
            announced = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.onFinished?() }
        }
    }

    /// Vero quando il rivelo non può essere disegnato: chi lo ospita lo chiude.
    var isUnavailable: Bool { pipeline == nil || asset == nil }

    override func draw(_ rect: CGRect) {
        guard let pipeline, let asset, let sampler, let queue,
              let descriptor = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }

        let elapsed = reduceMotion ? 1.4 : Float(CACurrentMediaTime() - start)
        let time = min(elapsed, style.duration)
        var uniforms = GlassUniforms.frame(at: time, style: style)

        let size = drawableSize
        uniforms.center = SIMD2(Float(size.width) / 2, Float(size.height) / 2)
        let scale = Float(size.width) / Float(max(bounds.width, 1))
        let tile = min(style.tileSize, min(bounds.width, bounds.height) / 1.75)
        uniforms.tile = Float(tile) * scale

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<GlassUniforms>.stride, index: 0)
        encoder.setFragmentTexture(asset.sdf, index: 0)
        encoder.setFragmentTexture(asset.color, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()

        if !announced, elapsed >= style.duration {
            announced = true
            isPaused = true
            onFinished?()
        }
    }
}

// MARK: - Involucro SwiftUI

#if os(macOS)
private struct GlassRevealRepresentable: NSViewRepresentable {
    let style: GlassRevealStyle
    let onFinished: () -> Void
    func makeNSView(context: Context) -> GlassRevealMetalView { makeView(style, onFinished) }
    func updateNSView(_ view: GlassRevealMetalView, context: Context) {}
}
#else
private struct GlassRevealRepresentable: UIViewRepresentable {
    let style: GlassRevealStyle
    let onFinished: () -> Void
    func makeUIView(context: Context) -> GlassRevealMetalView { makeView(style, onFinished) }
    func updateUIView(_ view: GlassRevealMetalView, context: Context) {}
}
#endif

private func makeView(_ style: GlassRevealStyle, _ onFinished: @escaping () -> Void) -> GlassRevealMetalView {
    let view = GlassRevealMetalView(style: style, onFinished: onFinished)
    if view.isUnavailable {
        // Niente Metal o niente marchio: si passa oltre senza mostrare nulla.
        DispatchQueue.main.async(execute: onFinished)
    }
    return view
}

/// Schermata di apertura: il marchio che si rivela attraverso il vetro, poi
/// sfuma e lascia il posto all'atlante.
public struct GlassRevealScreen: View {
    private let onFinished: () -> Void
    @State private var style = GlassRevealStyle()

    public init(onFinished: @escaping () -> Void) {
        self.onFinished = onFinished
    }

    public var body: some View {
        ZStack {
            Color(red: Double(style.background.x), green: Double(style.background.y),
                  blue: Double(style.background.z))
                .ignoresSafeArea()
            GlassRevealRepresentable(style: style, onFinished: onFinished)
                .ignoresSafeArea()
            VStack {
                Spacer()
                Text("ANATOMIA 3D")
                    .font(.system(size: 11, weight: .medium, design: .default))
                    .tracking(4.5)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 34)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Anatomia 3D")
    }
}
