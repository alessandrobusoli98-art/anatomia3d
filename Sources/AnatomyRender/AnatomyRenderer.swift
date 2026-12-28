import Foundation
import Metal
import MetalKit
import simd
import AnatomyCore

public enum RendererError: Error, LocalizedError {
    case noDevice
    case shaderSourceMissing
    case shaderCompilation(String)
    case pipeline(String)
    case buffer

    public var errorDescription: String? {
        switch self {
        case .noDevice:                 return "Nessun dispositivo Metal disponibile su questo Mac."
        case .shaderSourceMissing:      return "Shaders.metal non trovato nelle risorse dell'app."
        case .shaderCompilation(let m): return "Compilazione degli shader non riuscita: \(m)"
        case .pipeline(let m):          return "Creazione della pipeline grafica non riuscita: \(m)"
        case .buffer:                   return "Allocazione dei buffer GPU non riuscita."
        }
    }
}

public struct RenderStats: Sendable {
    public var frameTimeMS: Double = 0
    public var fps: Double = 0
    public var drawCalls = 0
    public var triangles = 0
    public var visibleStructures = 0
    public var culledStructures = 0
    public var gpuMemoryMB = 0
    public init() {}
}

/// Tonalità dello sfondo chiaro del visualizzatore.
public enum BackgroundPalette: Int, CaseIterable, Sendable {
    /// Bianco appena freddo: neutro, non tinge i tessuti.
    case neutro = 0
    /// Avorio caldo, come la carta di un atlante stampato.
    case avorio = 1
    /// Azzurro clinico, in accordo con il colore dell'app.
    case clinico = 2

    public var italianName: String {
        switch self {
        case .neutro:  return "Neutro"
        case .avorio:  return "Avorio"
        case .clinico: return "Clinico"
        }
    }

    /// Colore in alto e colore in basso del gradiente.
    var colors: [SIMD3<Float>] {
        switch self {
        case .neutro:  return [SIMD3(0.957, 0.963, 0.973), SIMD3(0.812, 0.831, 0.863)]
        case .avorio:  return [SIMD3(0.976, 0.969, 0.953), SIMD3(0.886, 0.865, 0.831)]
        case .clinico: return [SIMD3(0.941, 0.961, 0.984), SIMD3(0.765, 0.827, 0.910)]
        }
    }
}

/// Qualità del rendering: regola campionamento e passaggi di post-produzione.
public enum RenderQuality: Int, CaseIterable, Sendable {
    case standard = 0      // MSAA 4×, occlusione ambientale attiva
    case alta = 1          // MSAA 8× dove la GPU lo accetta, occlusione a risoluzione piena
    case prestazioni = 2   // MSAA 2×, niente occlusione, ombre né fibre

    public var italianName: String {
        switch self {
        case .standard:    return "Standard"
        case .alta:        return "Alta definizione"
        case .prestazioni: return "Prestazioni"
        }
    }
    var sampleCount: Int {
        switch self {
        case .standard: return 4
        case .alta: return 8
        case .prestazioni: return 2
        }
    }
    var ambientOcclusion: Bool { self != .prestazioni }
    /// Divisore della risoluzione dell'occlusione ambientale.
    var aoScale: Int { self == .alta ? 1 : 2 }
}

/// Renderer Metal del visualizzatore anatomico.
///
/// La scena si disegna in HDR con antialiasing, poi l'occlusione ambientale in
/// spazio schermo aggiunge l'ombreggiatura dei rilievi e delle interfaccie fra
/// strutture, infine la composizione applica il tone mapping sul drawable.
/// Geometria e indici restano nel file mappato in memoria: i buffer GPU sono
/// viste senza copia sulle stesse pagine.
public final class AnatomyRenderer: NSObject, MTKViewDelegate {

    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pack: MeshPack
    public let scene: AnatomyScene

    private var vertexBuffer: MTLBuffer!
    private var indexBuffer: MTLBuffer!
    private var propsBuffers: [MTLBuffer] = []
    private var uniformBuffers: [MTLBuffer] = []
    private var backgroundBuffer: MTLBuffer!
    private var blurDirectionBuffers: [MTLBuffer] = []
    private var frameIndex = 0
    private let maxInFlight = 3
    private let inFlight = DispatchSemaphore(value: 3)

    private var library: MTLLibrary!
    private var opaquePipeline: MTLRenderPipelineState!
    private var transparentPipeline: MTLRenderPipelineState!
    private var overlayPipeline: MTLRenderPipelineState!
    private var overlayBuffers: [MTLBuffer] = []
    private static let overlayCapacity = 1024
    private var backgroundPipeline: MTLRenderPipelineState!
    private var pickPipeline: MTLRenderPipelineState!
    private var ssaoPipeline: MTLRenderPipelineState!
    private var shadowPipeline: MTLRenderPipelineState!
    private var shadowTexture: MTLTexture!
    /// Lato della mappa d'ombra: a 2048 un corpo intero ha un texel per
    /// millimetro, e il filtro la ammorbidisce. Cambiandolo la mappa si
    /// ricrea al fotogramma successivo.
    public var shadowMapSize = 2048 {
        didSet { if shadowMapSize != oldValue { shadowTexture = nil } }
    }
    private func makeShadowTextureIfNeeded() {
        guard shadowTexture == nil else { return }
        let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float,
                                                          width: shadowMapSize,
                                                          height: shadowMapSize, mipmapped: false)
        sd.usage = [.renderTarget, .shaderRead]
        sd.storageMode = .private
        shadowTexture = device.makeTexture(descriptor: sd)
        shadowTexture?.label = "Mappa d'ombra"
    }
    private var ssaoBlurPipeline: MTLRenderPipelineState!
    private var compositePipeline: MTLRenderPipelineState!
    private var depthWrite: MTLDepthStencilState!
    private var depthReadOnly: MTLDepthStencilState!
    private var depthAlways: MTLDepthStencilState!

    private var pickColorTexture: MTLTexture?
    private var pickDepthTexture: MTLTexture?
    private var pickReadback: MTLBuffer?
    private var pickProps: MTLBuffer!
    /// Un peso per vertice del pack, tutto a zero finché un movimento non ne
    /// scrive qualcuno: le pagine mai scritte non occupano memoria.
    private var weightsBuffer: MTLBuffer!
    private var loadedWeightsToken = 0

    public var camera = OrbitCamera()
    private var cameraAnimation: (from: OrbitCamera, to: OrbitCamera, start: CFTimeInterval, duration: CFTimeInterval)?
    public var isDarkBackground = true
    /// Tonalità dello sfondo chiaro.
    public var backgroundPalette: BackgroundPalette = .neutro
    public var quality: RenderQuality = .standard {
        didSet {
            guard quality != oldValue else { return }
            targets = nil
            rebuildScenePipelines()
        }
    }
    /// Intensità dell'occlusione ambientale (0 = spenta).
    public var ambientOcclusionIntensity: Float = 1.8
    /// Raggio dell'occlusione in frazione del raggio della scena.
    public var ambientOcclusionRadius: Float = 0.06
    public var exposure: Float = 1.04
    /// Ombre portate dalla luce principale: danno profondità ai piani dei
    /// muscoli come su un modello didattico sotto una lampada.
    public var shadows = true
    /// Grana delle fibre su muscoli e tendini, generata nello shader lungo
    /// l'asse lungo di ogni struttura.
    public var fiberDetail = true
    /// Vista di controllo: 0 normale, 1 sola occlusione ambientale.
    public var debugView: UInt32 = 0
    public var stats = RenderStats()
    public var onStats: ((RenderStats) -> Void)?
    public private(set) var framesRendered = 0
    public private(set) var lastPickStructureCount = 0
    public private(set) var lastPickTriangles = 0
    public private(set) var lastPickMilliseconds: Double = 0

    private var lastFrameTime = CACurrentMediaTime()
    private var smoothedFrameTime: Double = 1.0 / 60
    /// Tempo GPU per fotogramma, smorzato: decide se chiedere 120 o 60
    /// fotogrammi al secondo.
    public private(set) var smoothedGPUTimeMS: Double = 0

    private func noteGPUTime(_ ms: Double) {
        smoothedGPUTimeMS = smoothedGPUTimeMS == 0 ? ms : smoothedGPUTimeMS * 0.9 + ms * 0.1
        // Il regolatore lavora mentre qualcosa si muove (un gesto, la
        // telecamera): a scena ferma un fotogramma lento non si vede.
        if adaptiveQuality, isAnimating || motionClock != nil { governor.note(frameMS: smoothedGPUTimeMS) }
    }

    /// Abbassa da sola occlusione, ombre e grana quando i fotogrammi non
    /// stanno nei 60 al secondo, e le restituisce quando torna il margine.
    /// Nome del processore grafico, per i rapporti di misura.
    public var deviceName: String { device.name }
    public var adaptiveQuality = true
    public private(set) var governor = QualityGovernor()
    /// Livello corrente del regolatore (0 = qualità piena).
    public var adaptiveLevel: Int { adaptiveQuality ? governor.level : 0 }
    private var wantsAO: Bool { quality.ambientOcclusion && (!adaptiveQuality || governor.ambientOcclusion) }
    private var wantsShadowPass: Bool { shadows && quality != .prestazioni && (!adaptiveQuality || governor.shadows) }
    private var wantsFibers: Bool { fiberDetail && quality != .prestazioni && (!adaptiveQuality || governor.fiberDetail) }

    /// 120 fotogrammi al secondo solo con margine: chiederli senza riuscire
    /// a farli dà intervalli irregolari, che si vedono come scatti anche
    /// quando la media è buona. Altrimenti 60 regolari.
    public var recommendedFPS: Int { smoothedGPUTimeMS > 0 && smoothedGPUTimeMS < 7 ? 120 : 60 }

    private static let sceneColorFormat = MTLPixelFormat.rgba16Float
    private static let depthFormat = MTLPixelFormat.depth32Float
    private static let aoFormat = MTLPixelFormat.r16Float
    /// Normale morbida in spazio vista, scritta dalla scena accanto al colore:
    /// l'occlusione la usa al posto di quella ricostruita dalla profondità,
    /// che vede ogni triangolo piatto e sulla cute disegnava strisce.
    private static let normalFormat = MTLPixelFormat.rgba8Snorm   // basta all'occlusione, metà banda

    public init(device: MTLDevice? = nil, pack: MeshPack, scene: AnatomyScene) throws {
        guard let dev = device ?? MTLCreateSystemDefaultDevice() else { throw RendererError.noDevice }
        self.device = dev
        guard let q = dev.makeCommandQueue() else { throw RendererError.noDevice }
        self.queue = q
        self.pack = pack
        self.scene = scene
        super.init()

        library = try Self.makeLibrary(device: dev)
        try buildPipelines()
        try buildBuffers()

        camera.sceneRadius = max(pack.radius, 1)
        camera.target = pack.center
        camera.distance = camera.sceneRadius * 2.6
        // Apertura leggermente di tre quarti: dà volume senza allontanarsi
        // dalla posizione anatomica di riferimento.
        camera.yaw = -20 * .pi / 180
        camera.pitch = 6 * .pi / 180
    }

    /// Gli shader vengono compilati all'avvio dal sorgente incluso nel bundle:
    /// non serve il Metal Toolchain in fase di build e il sorgente resta
    /// leggibile e modificabile accanto all'app.
    static func makeLibrary(device: MTLDevice) throws -> MTLLibrary {
        guard let url = Bundle.module.url(forResource: "Shaders", withExtension: "metal"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw RendererError.shaderSourceMissing
        }
        let options = MTLCompileOptions()
        options.mathMode = .fast
        do {
            return try device.makeLibrary(source: source, options: options)
        } catch {
            throw RendererError.shaderCompilation(error.localizedDescription)
        }
    }

    private func vertexDescriptor() -> MTLVertexDescriptor {
        let d = MTLVertexDescriptor()
        d.attributes[0].format = .float3
        d.attributes[0].offset = 0
        d.attributes[0].bufferIndex = 0
        d.attributes[1].format = .float3
        d.attributes[1].offset = 12
        d.attributes[1].bufferIndex = 0
        d.attributes[2].format = .uint
        d.attributes[2].offset = 24
        d.attributes[2].bufferIndex = 0
        d.layouts[0].stride = PackFormat.vertexStride
        d.layouts[0].stepFunction = .perVertex
        // Peso di posa per vertice, in un buffer a parte: i vertici del pack
        // sono mappati dal file e non si toccano.
        d.attributes[3].format = .float
        d.attributes[3].offset = 0
        d.attributes[3].bufferIndex = 3
        d.layouts[3].stride = MemoryLayout<Float>.stride
        d.layouts[3].stepFunction = .perVertex
        return d
    }

    private func makePipeline(_ configure: (MTLRenderPipelineDescriptor) -> Void) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        configure(d)
        do { return try device.makeRenderPipelineState(descriptor: d) }
        catch { throw RendererError.pipeline(error.localizedDescription) }
    }

    private func buildPipelines() throws {
        guard let fullscreenVertex = library.makeFunction(name: "fullscreen_vertex"),
              let backgroundFragment = library.makeFunction(name: "background_fragment"),
              let pickVertex = library.makeFunction(name: "anatomy_vertex"),
              let pickFragment = library.makeFunction(name: "anatomy_pick_fragment"),
              let ssaoFragment = library.makeFunction(name: "ssao_fragment"),
              let blurFragment = library.makeFunction(name: "ssao_blur_fragment"),
              let compositeFragment = library.makeFunction(name: "composite_fragment") else {
            throw RendererError.pipeline("funzioni dello shader non trovate")
        }

        pickPipeline = try makePipeline { d in
            d.label = "Selezione"
            d.vertexFunction = pickVertex
            d.fragmentFunction = pickFragment
            d.vertexDescriptor = vertexDescriptor()
            d.colorAttachments[0].pixelFormat = .r32Uint
            d.depthAttachmentPixelFormat = Self.depthFormat
            d.rasterSampleCount = 1
        }
        ssaoPipeline = try makePipeline { d in
            d.label = "Occlusione ambientale"
            d.vertexFunction = fullscreenVertex
            d.fragmentFunction = ssaoFragment
            d.colorAttachments[0].pixelFormat = Self.aoFormat
        }
        ssaoBlurPipeline = try makePipeline { d in
            d.label = "Sfocatura occlusione"
            d.vertexFunction = fullscreenVertex
            d.fragmentFunction = blurFragment
            d.colorAttachments[0].pixelFormat = Self.aoFormat
        }
        compositePipeline = try makePipeline { d in
            d.label = "Composizione"
            d.vertexFunction = fullscreenVertex
            d.fragmentFunction = compositeFragment
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
        }
        _ = backgroundFragment
        try buildScenePipelines()

        let dw = MTLDepthStencilDescriptor()
        dw.depthCompareFunction = .less
        dw.isDepthWriteEnabled = true
        depthWrite = device.makeDepthStencilState(descriptor: dw)

        let dr = MTLDepthStencilDescriptor()
        dr.depthCompareFunction = .less
        dr.isDepthWriteEnabled = false
        depthReadOnly = device.makeDepthStencilState(descriptor: dr)

        let da = MTLDepthStencilDescriptor()
        da.depthCompareFunction = .always
        da.isDepthWriteEnabled = false
        depthAlways = device.makeDepthStencilState(descriptor: da)
    }

    /// Le pipeline che disegnano nella scena dipendono dal numero di campioni,
    /// quindi si ricostruiscono quando cambia la qualità.
    private func buildScenePipelines() throws {
        guard let vfn = library.makeFunction(name: "anatomy_vertex"),
              let ffn = library.makeFunction(name: "anatomy_fragment"),
              let bgV = library.makeFunction(name: "fullscreen_vertex"),
              let bgF = library.makeFunction(name: "background_fragment") else {
            throw RendererError.pipeline("funzioni dello shader non trovate")
        }
        let samples = sampleCount
        shadowPipeline = try makePipeline { d in
            d.label = "Mappa d'ombra"
            d.vertexFunction = library.makeFunction(name: "shadow_vertex")
            d.fragmentFunction = nil
            d.vertexDescriptor = vertexDescriptor()
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = 1
        }
        makeShadowTextureIfNeeded()
        opaquePipeline = try makePipeline { d in
            d.label = "Anatomia opaca"
            d.vertexFunction = vfn
            d.fragmentFunction = ffn
            d.vertexDescriptor = vertexDescriptor()
            d.colorAttachments[0].pixelFormat = Self.sceneColorFormat
            d.colorAttachments[1].pixelFormat = Self.normalFormat
            d.depthAttachmentPixelFormat = Self.depthFormat
            d.rasterSampleCount = samples
        }
        transparentPipeline = try makePipeline { d in
            d.label = "Anatomia trasparente"
            d.vertexFunction = vfn
            d.fragmentFunction = ffn
            d.vertexDescriptor = vertexDescriptor()
            d.colorAttachments[0].pixelFormat = Self.sceneColorFormat
            d.colorAttachments[0].isBlendingEnabled = true
            d.colorAttachments[0].rgbBlendOperation = .add
            d.colorAttachments[0].alphaBlendOperation = .add
            d.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            d.colorAttachments[0].sourceAlphaBlendFactor = .one
            d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            // Le superfici trasparenti non coprono la normale di ciò che sta
            // dietro: l'occlusione resta quella dell'opaco.
            d.colorAttachments[1].pixelFormat = Self.normalFormat
            d.colorAttachments[1].writeMask = []
            d.depthAttachmentPixelFormat = Self.depthFormat
            d.rasterSampleCount = samples
        }
        if let ov = library.makeFunction(name: "overlay_vertex"), let of = library.makeFunction(name: "overlay_fragment") {
            let layout = MTLVertexDescriptor()
            layout.attributes[0].format = .float3
            layout.attributes[0].offset = 0
            layout.attributes[0].bufferIndex = 0
            layout.attributes[1].format = .float4
            layout.attributes[1].offset = 16
            layout.attributes[1].bufferIndex = 0
            layout.layouts[0].stride = MemoryLayout<OverlayVertex>.stride
            overlayPipeline = try makePipeline { d in
                d.label = "Asse e piano del movimento"
                d.vertexFunction = ov
                d.fragmentFunction = of
                d.vertexDescriptor = layout
                d.colorAttachments[0].pixelFormat = Self.sceneColorFormat
                d.colorAttachments[0].isBlendingEnabled = true
                d.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
                d.colorAttachments[0].sourceAlphaBlendFactor = .one
                d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[1].pixelFormat = Self.normalFormat
                d.colorAttachments[1].writeMask = []
                d.depthAttachmentPixelFormat = Self.depthFormat
                d.rasterSampleCount = samples
            }
        }
        backgroundPipeline = try makePipeline { d in
            d.label = "Sfondo"
            d.vertexFunction = bgV
            d.fragmentFunction = bgF
            d.colorAttachments[0].pixelFormat = Self.sceneColorFormat
            d.colorAttachments[1].pixelFormat = Self.normalFormat
            d.colorAttachments[1].writeMask = []
            d.depthAttachmentPixelFormat = Self.depthFormat
            d.rasterSampleCount = samples
        }
    }

    private func rebuildScenePipelines() {
        try? buildScenePipelines()
    }

    private func buildBuffers() throws {
        let pageSize = PackFormat.sectionAlignment
        func aligned(_ n: Int) -> Int { (n + pageSize - 1) / pageSize * pageSize }

        vertexBuffer = device.makeBuffer(bytesNoCopy: pack.verticesPointer,
                                         length: aligned(pack.verticesByteCount),
                                         options: [.storageModeShared], deallocator: nil)
        indexBuffer = device.makeBuffer(bytesNoCopy: pack.indicesPointer,
                                        length: aligned(pack.indicesByteCount),
                                        options: [.storageModeShared], deallocator: nil)
        if vertexBuffer == nil || indexBuffer == nil {
            vertexBuffer = device.makeBuffer(bytes: pack.verticesPointer, length: pack.verticesByteCount,
                                             options: [.storageModeShared])
            indexBuffer = device.makeBuffer(bytes: pack.indicesPointer, length: pack.indicesByteCount,
                                            options: [.storageModeShared])
        }
        guard vertexBuffer != nil, indexBuffer != nil else { throw RendererError.buffer }
        vertexBuffer.label = "Vertici anatomici"
        guard let weights = device.makeBuffer(length: max(pack.vertexCount, 1) * MemoryLayout<Float>.stride,
                                              options: [.storageModeShared]) else { throw RendererError.buffer }
        weights.label = "Pesi di posa"
        weightsBuffer = weights
        indexBuffer.label = "Indici anatomici"

        let propsSize = max(1, pack.structureCount) * MemoryLayout<StructureProps>.stride
        for i in 0..<maxInFlight {
            guard let p = device.makeBuffer(length: propsSize, options: [.storageModeShared]),
                  let u = device.makeBuffer(length: RenderUniforms.bufferLength, options: [.storageModeShared])
            else { throw RendererError.buffer }
            p.label = "Proprietà strutture \(i)"
            u.label = "Uniform \(i)"
            propsBuffers.append(p)
            uniformBuffers.append(u)
        }
        guard let pickBuf = device.makeBuffer(length: propsSize, options: [.storageModeShared]),
              let bg = device.makeBuffer(length: MemoryLayout<SIMD4<Float>>.stride * 2, options: [.storageModeShared])
        else { throw RendererError.buffer }
        pickProps = pickBuf
        backgroundBuffer = bg

        for direction in [SIMD2<Float>(1, 0), SIMD2<Float>(0, 1)] {
            guard let b = device.makeBuffer(length: MemoryLayout<SIMD2<Float>>.stride,
                                            options: [.storageModeShared]) else { throw RendererError.buffer }
            var d = direction
            b.contents().copyMemory(from: &d, byteCount: MemoryLayout<SIMD2<Float>>.stride)
            blurDirectionBuffers.append(b)
        }

        stats.gpuMemoryMB = (pack.verticesByteCount + pack.indicesByteCount + propsSize * (maxInFlight + 1)) / 1_048_576
    }

    // MARK: - Target di rendering

    private struct Targets {
        var width: Int
        var height: Int
        var samples: Int
        var sceneColorMSAA: MTLTexture?
        var sceneColor: MTLTexture
        var depthMSAA: MTLTexture?
        var depth: MTLTexture
        var normalMSAA: MTLTexture?
        var normal: MTLTexture
        var ao: MTLTexture
        var aoBlur: MTLTexture
    }
    private var targets: Targets?

    /// Campioni MSAA della qualità scelta, ridotti a quelli che la GPU accetta:
    /// gli iPhone, gli iPad e il simulatore arrivano a 4, e chiederne 8 fa
    /// abortire Metal alla creazione delle texture.
    private var sampleCount: Int {
        var n = quality.sampleCount
        while n > 1 && !device.supportsTextureSampleCount(n) { n /= 2 }
        return n
    }

    private func ensureTargets(width: Int, height: Int) -> Targets? {
        if let t = targets, t.width == width, t.height == height, t.samples == sampleCount {
            return t
        }
        let samples = sampleCount
        func make(_ format: MTLPixelFormat, _ w: Int, _ h: Int, msaa: Bool, usage: MTLTextureUsage,
                  storage: MTLStorageMode = .private) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(w, 1),
                                                             height: max(h, 1), mipmapped: false)
            d.textureType = msaa ? .type2DMultisample : .type2D
            d.sampleCount = msaa ? samples : 1
            d.usage = usage
            d.storageMode = storage
            return device.makeTexture(descriptor: d)
        }
        let aoScale = quality.aoScale
        guard let sceneColor = make(Self.sceneColorFormat, width, height, msaa: false,
                                    usage: [.renderTarget, .shaderRead]),
              let depth = make(Self.depthFormat, width, height, msaa: false,
                               usage: [.renderTarget, .shaderRead]),
              let normal = make(Self.normalFormat, width, height, msaa: false,
                                usage: [.renderTarget, .shaderRead]),
              let ao = make(Self.aoFormat, width / aoScale, height / aoScale, msaa: false,
                            usage: [.renderTarget, .shaderRead]),
              let aoBlur = make(Self.aoFormat, width / aoScale, height / aoScale, msaa: false,
                                usage: [.renderTarget, .shaderRead]) else { return nil }
        var colorMSAA: MTLTexture?
        var depthMSAA: MTLTexture?
        var normalMSAA: MTLTexture?
        if samples > 1 {
            // I campioni dell'antialiasing servono solo dentro il passaggio,
            // che li risolve prima di uscire: sulle GPU Apple restano nella
            // memoria del tile. Con .private occupavano ~250 MB su un iPhone
            // e la banda per riempirli.
            let tileOnly: MTLStorageMode = device.supportsFamily(.apple2) ? .memoryless : .private
            colorMSAA = make(Self.sceneColorFormat, width, height, msaa: true, usage: [.renderTarget], storage: tileOnly)
            depthMSAA = make(Self.depthFormat, width, height, msaa: true, usage: [.renderTarget], storage: tileOnly)
            normalMSAA = make(Self.normalFormat, width, height, msaa: true, usage: [.renderTarget], storage: tileOnly)
            guard colorMSAA != nil, depthMSAA != nil, normalMSAA != nil else { return nil }
        }
        sceneColor.label = "Scena HDR"
        depth.label = "Profondità"
        ao.label = "Occlusione ambientale"
        let t = Targets(width: width, height: height, samples: samples, sceneColorMSAA: colorMSAA,
                        sceneColor: sceneColor, depthMSAA: depthMSAA, depth: depth,
                        normalMSAA: normalMSAA, normal: normal, ao: ao, aoBlur: aoBlur)
        targets = t
        return t
    }

    // MARK: - Telecamera animata

    public func animate(to target: OrbitCamera, duration: CFTimeInterval = 0.42) {
        cameraAnimation = (camera, target, CACurrentMediaTime(), duration)
    }

    public func frameStructures(_ indices: [Int], aspect: Float, animated: Bool = true,
                                obscuredBottom: Float = 0) {
        guard let b = scene.bounds(of: indices) else { return }
        var target = camera
        var lo = b.min, hi = b.max
        if scene.explode > 0, let first = indices.first {
            let off = scene.explodeOffset(of: first)
            lo += off; hi += off
        }
        target.frame(boundsMin: lo, boundsMax: hi, aspect: aspect, padding: 1.45,
                     obscuredBottom: obscuredBottom)
        if animated { animate(to: target) } else { camera = target }
    }

    /// Inquadra un insieme di strutture da un orientamento dato: un distretto
    /// si guarda come nelle tavole, di fronte e per intero.
    public func frame(_ indices: [Int], from preset: OrbitCamera.Preset, aspect: Float,
                      obscuredBottom: Float = 0, animated: Bool = true) {
        guard let b = scene.bounds(of: indices) else { return }
        var target = camera
        target.apply(preset)
        target.frame(boundsMin: b.min, boundsMax: b.max, aspect: aspect, padding: 1.08,
                     obscuredBottom: obscuredBottom)
        if animated { animate(to: target) } else { camera = target }
    }

    public func frameAll(aspect: Float, animated: Bool = false, from preset: OrbitCamera.Preset? = nil,
                         obscuredBottom: Float = 0) {
        var target = camera
        if let preset { target.apply(preset) }
        target.frame(boundsMin: pack.boundsMin, boundsMax: pack.boundsMax, aspect: aspect,
                     padding: 1.04,
                     obscuredBottom: obscuredBottom)
        if animated { animate(to: target) } else { camera = target }
    }

    public func apply(preset: OrbitCamera.Preset, animated: Bool = true) {
        var target = camera
        target.apply(preset)
        if animated { animate(to: target) } else { camera = target }
    }

    private func advanceAnimation() {
        guard let a = cameraAnimation else { return }
        let t = (CACurrentMediaTime() - a.start) / a.duration
        if t >= 1 {
            camera = a.to
            cameraAnimation = nil
        } else {
            camera = OrbitCamera.interpolate(a.from, a.to, t: Float(max(0, t)))
        }
    }

    public var isAnimating: Bool { cameraAnimation != nil || motionClock?.isPlaying == true }

    /// Orologio di un movimento: fa avanzare la fase con il tempo reale, non
    /// con i fotogrammi (la vista passa da 120 a 60 a 12 al secondo).
    public struct MotionClock {
        /// Durata di un ciclo completo a velocità 1, in secondi.
        public var period: Double = 4.2
        public var rate: Double = 1
        public var loops = true
        public var isPlaying = false
        public var phase: Double = 0
        var lastTick: Double?

        public init() {}

        mutating func advance(now: Double) {
            defer { lastTick = now }
            guard isPlaying, let last = lastTick else { return }
            phase += (now - last) * rate / max(period, 0.1)
            if phase >= 1 {
                if loops { phase -= floor(phase) } else { phase = 0.9999; isPlaying = false }
            }
        }
    }
    public var motionClock: MotionClock?
    /// Chiamata a ogni fotogramma con la fase corrente: chi anima aggiorna
    /// qui le matrici dei segmenti.
    public var onMotionTick: ((Double) -> Void)?

    private func advanceMotion() {
        guard motionClock != nil else { return }
        motionClock?.advance(now: CACurrentMediaTime())
        if let phase = motionClock?.phase { onMotionTick?(phase) }
    }

    // MARK: - Uniform

    private func fillUniforms(_ buffer: MTLBuffer, viewSize: SIMD2<Float>) {
        var u = RenderUniforms()
        let aspect = viewSize.x / max(viewSize.y, 1)
        let projection = camera.projectionMatrix(aspect: aspect)
        u.view = camera.viewMatrix
        u.projection = projection
        u.inverseProjection = projection.inverse
        u.viewProjection = simd_mul(projection, u.view)
        u.cameraPosition = SIMD4(camera.position, 1)
        u.bodyCenter = SIMD4(pack.center, 1)
        // Esplosione e piano di taglio sono dell'atlante: in posa non valgono.
        u.params.x = scene.motion == nil ? scene.explode : 0
        u.params.y = scene.ghostAlpha
        u.screen = SIMD4(viewSize.x, viewSize.y, 1 / max(viewSize.x, 1), 1 / max(viewSize.y, 1))
        // Il raggio dell'occlusione è in millimetri del modello: resta coerente
        // sia sul corpo intero sia in un primo piano.
        let aoRadius = max(pack.radius * ambientOcclusionRadius, 6)
        u.depthParams = SIMD4(camera.near, camera.far, aoRadius,
                              wantsAO ? ambientOcclusionIntensity : 0)
        u.exposure = exposure
        u.flags = debugView
        // Ambiente e bordo derivati dallo sfondo: il modello appartiene alla scena.
        if isDarkBackground {
            u.ambientSky = SIMD4(0.33, 0.34, 0.37, 0.26)
            u.ambientGround = SIMD4(0.17, 0.18, 0.21, 0)
        } else {
            let top = backgroundPalette.colors[0]
            let bottom = backgroundPalette.colors[1]
            u.ambientSky = SIMD4(top * 0.56, 0.10)
            u.ambientGround = SIMD4(bottom * 0.44, 0)
        }
        u.time = Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 1000))
        if let c = scene.clip, scene.motion == nil {
            u.clipPlane0 = c.packed
            u.clipCount = 1
        }
        // Luci agganciate alla telecamera: le strutture restano leggibili da ogni angolo.
        let v = camera.viewMatrix
        let right = SIMD3(v.columns.0.x, v.columns.1.x, v.columns.2.x)
        let up = SIMD3(v.columns.0.y, v.columns.1.y, v.columns.2.y)
        let forward = -SIMD3(v.columns.0.z, v.columns.1.z, v.columns.2.z)
        // La chiave viene dall'alto e da sinistra, non da dietro la telecamera:
        // così le ombre portate cadono in vista, sotto le strutture che
        // sporgono, invece di nascondersi dietro di esse.
        u.keyLightDirection = SIMD4(simd_normalize(-forward * 0.62 + right * 0.55 + up * 0.78), 0.84)
        u.fillLightDirection = SIMD4(simd_normalize(-forward - right * 0.65 - up * 0.12), 0.30)
        u.rimLightDirection = SIMD4(simd_normalize(forward + up * 0.35), 0.30)
        let mc = AnatomySystem.muscular.baseColor, tc = AnatomySystem.tendon.baseColor
        u.muscleColor = SIMD4(mc.0, mc.1, mc.2, 1)
        u.tendonColor = SIMD4(tc.0, tc.1, tc.2, 1)
        u.muscleMaterial = AnatomySystem.muscular.surfaceMaterial
        u.tendonMaterial = AnatomySystem.tendon.surfaceMaterial

        // Mappa d'ombra: proiezione ortogonale dalla luce principale sul
        // volume di ciò che si vede, così la risoluzione segue l'inquadratura
        // (un arto isolato ha ombre fini quanto il corpo intero).
        let wantShadows = wantsShadowPass
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        if wantShadows, let m = scene.motion {
            // In movimento l'ingombro è quello dell'intero gesto: la mappa
            // d'ombra non cambia risoluzione a ogni fotogramma.
            lo = m.boundsMin; hi = m.boundsMax
        } else if wantShadows {
            let s = pack.structures
            for i in 0..<pack.structureCount where scene.isVisible(i) && scene.opacity(i) > 0.5 {
                let off = scene.explodeOffset(of: i)
                lo = simd_min(lo, s[i].boundsMin + off); hi = simd_max(hi, s[i].boundsMax + off)
            }
        }
        if wantShadows, lo.x <= hi.x {
            let center = (lo + hi) * 0.5
            let radius = max(simd_length(hi - lo) * 0.5, 10)
            let toLight = SIMD3(u.keyLightDirection.x, u.keyLightDirection.y, u.keyLightDirection.z)
            let eye = center + toLight * (radius * 2.5)
            let lightView = OrbitCamera.lookAt(eye: eye, center: center,
                                               up: abs(toLight.y) > 0.95 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0))
            let lightProj = OrbitCamera.orthographic(half: radius * 1.04, near: radius * 0.5, far: radius * 4.5)
            u.lightViewProjection = simd_mul(lightProj, lightView)
            u.shadowParams = SIMD4(radius * 2.08 / Float(shadowMapSize), 0.0006, 0.78,
                                   wantsFibers ? 1 : 0)
        } else {
            u.shadowParams = SIMD4(1, 0.0006, 0, wantsFibers ? 1 : 0)
        }
        if let f = scene.contextFocus, scene.motion == nil, scene.contextEnabled {
            u.focusCenter = SIMD4(f.center, 1)
            u.focusExtent = SIMD4(f.halfExtent, 0)
        }
        u.contextParams = SIMD4(scene.contextFade.x, max(scene.contextFade.y, scene.contextFade.x + 1),
                                scene.sectionCaps ? 1 : 0, 0)
        buffer.contents().copyMemory(from: &u, byteCount: MemoryLayout<RenderUniforms>.stride)
        // Pesi per vertice dei fogli muscolari: si scrivono una volta per movimento.
        if let motion = scene.motion, motion.weightsToken != loadedWeightsToken {
            loadedWeightsToken = motion.weightsToken
            let all = weightsBuffer.contents().bindMemory(to: Float.self, capacity: pack.vertexCount)
            for (mesh, weights) in motion.vertexWeights where mesh >= 0 && mesh < pack.structureCount {
                let r = pack.structures[mesh]
                let start = Int(r.vertexStart), count = min(Int(r.vertexCount), weights.count)
                guard start + count <= pack.vertexCount else { continue }
                weights.withUnsafeBufferPointer { src in
                    (all + start).update(from: src.baseAddress!, count: count)
                }
            }
        }
        // Le matrici di posa seguono la struttura: identità fuori dalla Biomeccanica.
        let poses = buffer.contents().advanced(by: MemoryLayout<RenderUniforms>.stride)
            .bindMemory(to: simd_float4x4.self, capacity: RenderUniforms.segmentCount)
        let segments = scene.motion?.segments ?? []
        for i in 0..<RenderUniforms.segmentCount {
            poses[i] = i < segments.count ? segments[i] : matrix_identity_float4x4
        }
    }

    /// Inverte la compressione delle alte luci e l'esposizione, così lo sfondo
    /// arriva a schermo esattamente del colore scelto: senza questa correzione
    /// un fondo chiaro verrebbe schiacciato verso il grigio.
    private func backgroundValue(_ target: Float) -> Float {
        let white: Float = 2.6
        func tonemap(_ l: Float) -> Float { l * (1 + l / (white * white)) / (1 + l) }
        var x = target
        for _ in 0..<24 {
            let mapped = tonemap(x * exposure)
            let error = mapped - target
            if abs(error) < 0.0005 { break }
            // derivata approssimata: una corsa di Newton è sufficiente
            let delta = max(x * 0.01, 0.0005)
            let slope = (tonemap((x + delta) * exposure) - mapped) / delta
            guard abs(slope) > 1e-5 else { break }
            x -= error / slope
            x = max(x, 0)
        }
        return x
    }

    private func fillBackground() {
        let pair: [SIMD3<Float>] = isDarkBackground
            ? [SIMD3(0.088, 0.096, 0.112), SIMD3(0.028, 0.032, 0.040)]
            : backgroundPalette.colors
        var colors = pair.map { c in
            SIMD4(backgroundValue(c.x), backgroundValue(c.y), backgroundValue(c.z), 1)
        }
        colors.withUnsafeBytes { src in
            backgroundBuffer.contents().copyMemory(from: src.baseAddress!, byteCount: src.count)
        }
    }

    // MARK: - Passaggi

    /// Profondità della scena vista dalla luce principale: solo l'opaco, i
    /// fantasmi e le trasparenze non fanno ombra.
    private func encodeShadow(_ commandBuffer: MTLCommandBuffer, propsBuffer: MTLBuffer,
                              uniformBuffer: MTLBuffer, plan: AnatomyScene.DrawPlan) {
        makeShadowTextureIfNeeded()
        guard wantsShadowPass, let shadowTexture else { return }
        let rpd = MTLRenderPassDescriptor()
        rpd.depthAttachment.texture = shadowTexture
        rpd.depthAttachment.loadAction = .clear
        rpd.depthAttachment.storeAction = .store
        rpd.depthAttachment.clearDepth = 1
        guard let e = commandBuffer.makeRenderCommandEncoder(descriptor: rpd) else { return }
        e.label = "Mappa d'ombra"
        e.setRenderPipelineState(shadowPipeline)
        e.setDepthStencilState(depthWrite)
        e.setCullMode(.none)
        e.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        e.setVertexBuffer(uniformBuffer, offset: 0, index: 1)
        e.setVertexBuffer(propsBuffer, offset: 0, index: 2)
        e.setVertexBuffer(weightsBuffer, offset: 0, index: 3)
        for r in plan.shadow {
            e.drawIndexedPrimitives(type: .triangle, indexCount: r.indexCount, indexType: .uint32,
                                    indexBuffer: indexBuffer, indexBufferOffset: r.indexStart * 4)
        }
        e.endEncoding()
    }

    @discardableResult
    private func encodeScene(_ commandBuffer: MTLCommandBuffer, targets t: Targets,
                             propsBuffer: MTLBuffer, uniformBuffer: MTLBuffer,
                             plan: AnatomyScene.DrawPlan) -> Int {
        let rpd = MTLRenderPassDescriptor()
        if let msaa = t.sceneColorMSAA {
            rpd.colorAttachments[0].texture = msaa
            rpd.colorAttachments[0].resolveTexture = t.sceneColor
            rpd.colorAttachments[0].storeAction = .multisampleResolve
        } else {
            rpd.colorAttachments[0].texture = t.sceneColor
            rpd.colorAttachments[0].storeAction = .store
        }
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        if let normalMSAA = t.normalMSAA {
            rpd.colorAttachments[1].texture = normalMSAA
            rpd.colorAttachments[1].resolveTexture = t.normal
            rpd.colorAttachments[1].storeAction = .multisampleResolve
        } else {
            rpd.colorAttachments[1].texture = t.normal
            rpd.colorAttachments[1].storeAction = .store
        }
        rpd.colorAttachments[1].loadAction = .clear
        rpd.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        if let depthMSAA = t.depthMSAA {
            rpd.depthAttachment.texture = depthMSAA
            rpd.depthAttachment.resolveTexture = t.depth
            rpd.depthAttachment.storeAction = .multisampleResolve
            rpd.depthAttachment.depthResolveFilter = .sample0
        } else {
            rpd.depthAttachment.texture = t.depth
            rpd.depthAttachment.storeAction = .store
        }
        rpd.depthAttachment.loadAction = .clear
        rpd.depthAttachment.clearDepth = 1

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: rpd) else { return 0 }
        encoder.label = "Scena anatomica"
        encoder.setRenderPipelineState(backgroundPipeline)
        encoder.setDepthStencilState(depthAlways)
        encoder.setFragmentBuffer(backgroundBuffer, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

        var drawCalls = 1
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.setVertexBuffer(propsBuffer, offset: 0, index: 2)
        encoder.setVertexBuffer(weightsBuffer, offset: 0, index: 3)
        encoder.setFragmentBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.setFragmentTexture(shadowTexture, index: 2)
        encoder.setCullMode(.none)          // mesh anatomiche con superfici aperte

        encoder.setRenderPipelineState(opaquePipeline)
        encoder.setDepthStencilState(depthWrite)
        for r in plan.opaque {
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: r.indexCount,
                                          indexType: .uint32, indexBuffer: indexBuffer,
                                          indexBufferOffset: r.indexStart * 4)
            drawCalls += 1
        }
        if !plan.transparent.isEmpty {
            encoder.setRenderPipelineState(transparentPipeline)
            encoder.setDepthStencilState(depthReadOnly)
            for r in plan.transparent {
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: r.indexCount,
                                              indexType: .uint32, indexBuffer: indexBuffer,
                                              indexBufferOffset: r.indexStart * 4)
                drawCalls += 1
            }
        }
        if let axis = scene.motion?.axis, overlayPipeline != nil {
            drawCalls += encodeAxisOverlay(encoder, axis: axis, uniformBuffer: uniformBuffer, viewHeight: Float(t.height))
        }
        encoder.endEncoding()
        return drawCalls
    }

    struct OverlayVertex {
        var position: SIMD3<Float>      // 16 byte con l'allineamento
        var color: SIMD4<Float>
    }

    /// Asse articolare (linea gialla con il centro), piano del movimento
    /// (disco velato con il bordo tratteggiato). Nastri rivolti alla
    /// telecamera, larghi un numero fisso di pixel, sopra le strutture:
    /// l'asse passa dentro l'articolazione e deve vedersi comunque.
    private func encodeAxisOverlay(_ encoder: MTLRenderCommandEncoder,
                                   axis: (pivot: SIMD3<Float>, direction: SIMD3<Float>, radius: Float),
                                   uniformBuffer: MTLBuffer, viewHeight: Float) -> Int {
        while overlayBuffers.count < maxInFlight {
            guard let b = device.makeBuffer(length: Self.overlayCapacity * MemoryLayout<OverlayVertex>.stride,
                                            options: [.storageModeShared]) else { return 0 }
            b.label = "Asse e piano"
            overlayBuffers.append(b)
        }
        let buffer = overlayBuffers[frameIndex % maxInFlight]
        var vertices: [OverlayVertex] = []
        vertices.reserveCapacity(Self.overlayCapacity)

        let p = axis.pivot, a = simd_normalize(axis.direction), radius = axis.radius
        let eye = camera.position
        // Millimetri del modello per pixel alla distanza dell'articolazione.
        let mmPerPixel = simd_distance(eye, p) * tan(camera.fovY / 2) * 2 / max(viewHeight, 1)
        func ribbon(_ from: SIMD3<Float>, _ to: SIMD3<Float>, pixels: Float, _ color: SIMD4<Float>) {
            let along = to - from
            var side = simd_cross(along, (from + to) / 2 - eye)
            let l = simd_length(side)
            guard l > 1e-6 else { return }
            side = side / l * (pixels * mmPerPixel / 2)
            let q = [from - side, from + side, to + side, from - side, to + side, to - side]
            for v in q { vertices.append(OverlayVertex(position: v, color: color)) }
        }
        let helper: SIMD3<Float> = abs(a.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
        let u = simd_normalize(simd_cross(a, helper)), v = simd_cross(a, u)
        let ringRadius = radius * 1.15
        let segments = 64
        func onRing(_ k: Int) -> SIMD3<Float> {
            let t = Float(k) / Float(segments) * 2 * .pi
            return p + (u * cos(t) + v * sin(t)) * ringRadius
        }
        // Disco del piano, appena visibile.
        let veil = SIMD4<Float>(1, 1, 1, 0.055)
        for k in 0..<segments {
            vertices.append(OverlayVertex(position: p, color: veil))
            vertices.append(OverlayVertex(position: onRing(k), color: veil))
            vertices.append(OverlayVertex(position: onRing(k + 1), color: veil))
        }
        // Bordo tratteggiato.
        let edge = SIMD4<Float>(1, 1, 1, 0.42)
        for k in stride(from: 0, to: segments, by: 2) { ribbon(onRing(k), onRing(k + 1), pixels: 2.4, edge) }
        // Asse e centro: gialli, oltre la gamma dello schermo per restare
        // pieni dopo la compressione delle alte luci.
        let yellow = SIMD4<Float>(1.9, 1.5, 0.12, 0.96)
        ribbon(p - a * radius, p + a * radius, pixels: 5, yellow)
        let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), p - eye)), up = simd_normalize(simd_cross(p - eye, right))
        let dot = 9 * mmPerPixel / 2
        for k in 0..<12 {
            let t0 = Float(k) / 12 * 2 * .pi, t1 = Float(k + 1) / 12 * 2 * .pi
            vertices.append(OverlayVertex(position: p, color: yellow))
            vertices.append(OverlayVertex(position: p + (right * cos(t0) + up * sin(t0)) * dot, color: yellow))
            vertices.append(OverlayVertex(position: p + (right * cos(t1) + up * sin(t1)) * dot, color: yellow))
        }
        let count = min(vertices.count, Self.overlayCapacity)
        guard count > 0 else { return 0 }
        vertices.withUnsafeBytes { raw in
            buffer.contents().copyMemory(from: raw.baseAddress!, byteCount: count * MemoryLayout<OverlayVertex>.stride)
        }
        encoder.setRenderPipelineState(overlayPipeline)
        encoder.setDepthStencilState(depthAlways)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setVertexBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
        return 1
    }

    private func encodeAmbientOcclusion(_ commandBuffer: MTLCommandBuffer, targets t: Targets,
                                        uniformBuffer: MTLBuffer) {
        guard wantsAO else { return }

        func pass(_ texture: MTLTexture, label: String, _ body: (MTLRenderCommandEncoder) -> Void) {
            let rpd = MTLRenderPassDescriptor()
            rpd.colorAttachments[0].texture = texture
            rpd.colorAttachments[0].loadAction = .dontCare
            rpd.colorAttachments[0].storeAction = .store
            guard let e = commandBuffer.makeRenderCommandEncoder(descriptor: rpd) else { return }
            e.label = label
            body(e)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            e.endEncoding()
        }

        pass(t.ao, label: "Occlusione ambientale") { e in
            e.setRenderPipelineState(ssaoPipeline)
            e.setFragmentBuffer(uniformBuffer, offset: 0, index: 1)
            e.setFragmentTexture(t.depth, index: 0)
            e.setFragmentTexture(t.normal, index: 1)
        }
        pass(t.aoBlur, label: "Sfocatura occlusione (orizzontale)") { e in
            e.setRenderPipelineState(ssaoBlurPipeline)
            e.setFragmentBuffer(uniformBuffer, offset: 0, index: 1)
            e.setFragmentBuffer(blurDirectionBuffers[0], offset: 0, index: 2)
            e.setFragmentTexture(t.ao, index: 0)
            e.setFragmentTexture(t.depth, index: 1)
        }
        pass(t.ao, label: "Sfocatura occlusione (verticale)") { e in
            e.setRenderPipelineState(ssaoBlurPipeline)
            e.setFragmentBuffer(uniformBuffer, offset: 0, index: 1)
            e.setFragmentBuffer(blurDirectionBuffers[1], offset: 0, index: 2)
            e.setFragmentTexture(t.aoBlur, index: 0)
            e.setFragmentTexture(t.depth, index: 1)
        }
    }

    private func encodeComposite(_ commandBuffer: MTLCommandBuffer, descriptor: MTLRenderPassDescriptor,
                                 targets t: Targets, uniformBuffer: MTLBuffer) {
        guard let e = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        e.label = "Composizione"
        e.setRenderPipelineState(compositePipeline)
        e.setFragmentBuffer(uniformBuffer, offset: 0, index: 1)
        e.setFragmentTexture(t.sceneColor, index: 0)
        e.setFragmentTexture(wantsAO ? t.ao : t.sceneColor, index: 1)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        e.endEncoding()
    }

    // MARK: - MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        targets = nil
    }

    public func draw(in view: MTKView) {
        guard let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable else { return }
        let size = view.drawableSize
        let width = Int(size.width), height = Int(size.height)
        guard width > 1, height > 1, let t = ensureTargets(width: width, height: height) else { return }

        inFlight.wait()
        advanceAnimation()
        advanceMotion()

        let slot = frameIndex % maxInFlight
        frameIndex += 1
        let viewSize = SIMD2<Float>(Float(width), Float(height))
        let propsBuffer = propsBuffers[slot]
        let uniformBuffer = uniformBuffers[slot]

        let cpuStart = CACurrentMediaTime()
        let plan = propsBuffer.contents().withMemoryRebound(to: StructureProps.self, capacity: pack.structureCount) { ptr in
            scene.buildFrame(camera: camera, viewSize: viewSize, props: ptr)
        }
        fillUniforms(uniformBuffer, viewSize: viewSize)
        fillBackground()
        _ = cpuStart

        guard let commandBuffer = queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        commandBuffer.label = "Frame anatomico"
        encodeShadow(commandBuffer, propsBuffer: propsBuffer, uniformBuffer: uniformBuffer, plan: plan)
        let drawCalls = encodeScene(commandBuffer, targets: t, propsBuffer: propsBuffer,
                                    uniformBuffer: uniformBuffer, plan: plan)
        encodeAmbientOcclusion(commandBuffer, targets: t, uniformBuffer: uniformBuffer)
        encodeComposite(commandBuffer, descriptor: descriptor, targets: t, uniformBuffer: uniformBuffer)
        commandBuffer.present(drawable)

        let now = CACurrentMediaTime()
        let dt = now - lastFrameTime
        lastFrameTime = now
        smoothedFrameTime = smoothedFrameTime * 0.9 + dt * 0.1
        stats.frameTimeMS = smoothedFrameTime * 1000
        stats.fps = smoothedFrameTime > 0 ? 1 / smoothedFrameTime : 0
        stats.drawCalls = drawCalls
        stats.triangles = plan.triangles
        stats.visibleStructures = plan.visibleStructures
        stats.culledStructures = plan.culled
        let snapshot = stats
        commandBuffer.addCompletedHandler { [weak self] cb in
            if cb.gpuEndTime > cb.gpuStartTime {
                let ms = (cb.gpuEndTime - cb.gpuStartTime) * 1000
                DispatchQueue.main.async { self?.noteGPUTime(ms) }
            }
            self?.inFlight.signal()
        }
        commandBuffer.commit()
        framesRendered += 1
        onStats?(snapshot)
    }

    // MARK: - Selezione per picking GPU

    private func ensurePickTextures(width: Int, height: Int) {
        if let t = pickColorTexture, t.width == width, t.height == height { return }
        let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Uint, width: width,
                                                          height: height, mipmapped: false)
        cd.usage = [.renderTarget]
        cd.storageMode = .private
        pickColorTexture = device.makeTexture(descriptor: cd)
        pickColorTexture?.label = "Buffer identificativi"

        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.depthFormat, width: width,
                                                          height: height, mipmapped: false)
        dd.usage = [.renderTarget]
        dd.storageMode = .private
        pickDepthTexture = device.makeTexture(descriptor: dd)
    }

    /// Identifica la struttura sotto il cursore disegnando gli identificativi
    /// in una finestra di pochi pixel attorno al punto indicato.
    ///
    /// Se nella finestra stretta non cade nulla, riprova con una finestra più
    /// ampia: vasi e lamine muscolari possono occupare meno di un pixel, e
    /// l'utente che ci clicca sopra si aspetta comunque di prenderli.
    public func pick(atPixel point: SIMD2<Float>, drawableSize: SIMD2<Float>, tolerance: Int = 7) -> Int? {
        if let hit = pickOnce(atPixel: point, drawableSize: drawableSize, tolerance: tolerance) {
            return hit
        }
        guard tolerance < 15 else { return nil }
        return pickOnce(atPixel: point, drawableSize: drawableSize, tolerance: 16)
    }

    private func pickOnce(atPixel point: SIMD2<Float>, drawableSize: SIMD2<Float>, tolerance: Int) -> Int? {
        let width = Int(drawableSize.x), height = Int(drawableSize.y)
        guard width > 1, height > 1 else { return nil }
        ensurePickTextures(width: width, height: height)
        guard let color = pickColorTexture, let depth = pickDepthTexture else { return nil }

        let window = tolerance * 2 + 1
        let x0 = max(0, min(width - window, Int(point.x) - tolerance))
        let y0 = max(0, min(height - window, Int(point.y) - tolerance))

        let plan = pickProps.contents().withMemoryRebound(to: StructureProps.self, capacity: pack.structureCount) { ptr in
            scene.buildPickFrame(camera: camera, viewSize: drawableSize, cursor: point,
                                 tolerance: Float(tolerance) + 2, props: ptr)
        }
        lastPickStructureCount = plan.visibleStructures
        lastPickTriangles = plan.triangles

        let uniformBuffer = uniformBuffers[frameIndex % maxInFlight]
        fillUniforms(uniformBuffer, viewSize: drawableSize)

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = color
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].storeAction = .store
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        rpd.depthAttachment.texture = depth
        rpd.depthAttachment.loadAction = .clear
        rpd.depthAttachment.clearDepth = 1
        rpd.depthAttachment.storeAction = .dontCare

        let bytesPerRow = window * 4
        if pickReadback == nil || pickReadback!.length < bytesPerRow * window {
            pickReadback = device.makeBuffer(length: bytesPerRow * window, options: [.storageModeShared])
        }
        guard let readback = pickReadback,
              let cb = queue.makeCommandBuffer(),
              let encoder = cb.makeRenderCommandEncoder(descriptor: rpd) else { return nil }
        encoder.label = "Passo di selezione"
        encoder.setRenderPipelineState(pickPipeline)
        encoder.setDepthStencilState(depthWrite)
        encoder.setCullMode(.none)
        encoder.setScissorRect(MTLScissorRect(x: x0, y: y0, width: window, height: window))
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBuffer(uniformBuffer, offset: 0, index: 1)
        encoder.setVertexBuffer(pickProps, offset: 0, index: 2)
        encoder.setVertexBuffer(weightsBuffer, offset: 0, index: 3)
        encoder.setFragmentBuffer(uniformBuffer, offset: 0, index: 1)
        for r in plan.opaque {
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: r.indexCount,
                                          indexType: .uint32, indexBuffer: indexBuffer,
                                          indexBufferOffset: r.indexStart * 4)
        }
        encoder.endEncoding()

        guard let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: color, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: x0, y: y0, z: 0),
                  sourceSize: MTLSize(width: window, height: window, depth: 1),
                  to: readback, destinationOffset: 0,
                  destinationBytesPerRow: bytesPerRow, destinationBytesPerImage: bytesPerRow * window)
        blit.endEncoding()
        let t0 = CACurrentMediaTime()
        cb.commit()
        cb.waitUntilCompleted()
        lastPickMilliseconds = (CACurrentMediaTime() - t0) * 1000

        // Ricerca a spirale dal centro: vince la struttura più vicina al cursore.
        let ids = readback.contents().bindMemory(to: UInt32.self, capacity: window * window)
        let center = tolerance
        for radius in 0...tolerance {
            for dy in -radius...radius {
                for dx in -radius...radius where max(abs(dx), abs(dy)) == radius {
                    let x = center + dx, y = center + dy
                    guard x >= 0, x < window, y >= 0, y < window else { continue }
                    let v = ids[y * window + x]
                    if v > 0 { return Int(v) - 1 }
                }
            }
        }
        return nil
    }

    // MARK: - Esportazione e misure

    public struct BenchmarkResult: Sendable {
        public var frames = 0
        public var medianMS: Double = 0
        public var p95MS: Double = 0
        public var worstMS: Double = 0
        public var cpuMedianMS: Double = 0
        public var drawCalls = 0
        public var triangles = 0
        public var structures = 0
    }

    /// Disegna un frame completo fuori schermo e restituisce la texture finale.
    private func renderOffscreen(width: Int, height: Int, into output: MTLTexture) -> (plan: AnatomyScene.DrawPlan, cpuMS: Double, gpuMS: Double)? {
        guard let t = ensureTargets(width: width, height: height),
              let propsBuffer = device.makeBuffer(length: max(1, pack.structureCount) * MemoryLayout<StructureProps>.stride,
                                                  options: [.storageModeShared]),
              let uniformBuffer = device.makeBuffer(length: RenderUniforms.bufferLength,
                                                    options: [.storageModeShared]) else { return nil }
        let viewSize = SIMD2<Float>(Float(width), Float(height))
        let cpu0 = CACurrentMediaTime()
        let plan = propsBuffer.contents().withMemoryRebound(to: StructureProps.self, capacity: pack.structureCount) { ptr in
            scene.buildFrame(camera: camera, viewSize: viewSize, props: ptr)
        }
        fillUniforms(uniformBuffer, viewSize: viewSize)
        fillBackground()
        let cpuMS = (CACurrentMediaTime() - cpu0) * 1000

        let gpu0 = CACurrentMediaTime()
        guard let cb = queue.makeCommandBuffer() else { return nil }
        encodeShadow(cb, propsBuffer: propsBuffer, uniformBuffer: uniformBuffer, plan: plan)
        encodeScene(cb, targets: t, propsBuffer: propsBuffer, uniformBuffer: uniformBuffer, plan: plan)
        encodeAmbientOcclusion(cb, targets: t, uniformBuffer: uniformBuffer)
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = output
        rpd.colorAttachments[0].loadAction = .dontCare
        rpd.colorAttachments[0].storeAction = .store
        encodeComposite(cb, descriptor: rpd, targets: t, uniformBuffer: uniformBuffer)
        cb.commit()
        cb.waitUntilCompleted()
        return (plan, cpuMS, (CACurrentMediaTime() - gpu0) * 1000)
    }

    public func benchmark(width: Int, height: Int, frames: Int) -> BenchmarkResult {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                         height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let output = device.makeTexture(descriptor: d) else { return BenchmarkResult() }
        var gpu: [Double] = []
        var cpu: [Double] = []
        var result = BenchmarkResult()
        for i in 0...frames {
            camera.orbit(deltaX: 7, deltaY: 1.7)
            guard let r = renderOffscreen(width: width, height: height, into: output) else { break }
            if i == 0 { continue }
            gpu.append(r.gpuMS); cpu.append(r.cpuMS)
            result.drawCalls = r.plan.opaque.count + r.plan.transparent.count + 1
            result.triangles = r.plan.triangles
            result.structures = r.plan.visibleStructures
        }
        let sg = gpu.sorted(), sc = cpu.sorted()
        result.frames = gpu.count
        result.medianMS = sg.isEmpty ? 0 : sg[sg.count / 2]
        result.p95MS = sg.isEmpty ? 0 : sg[min(sg.count - 1, Int(Double(sg.count) * 0.95))]
        result.worstMS = sg.last ?? 0
        result.cpuMedianMS = sc.isEmpty ? 0 : sc[sc.count / 2]
        return result
    }

    public func benchmarkPick(atPixel point: SIMD2<Float>, drawableSize: SIMD2<Float>, repetitions: Int = 20)
        -> (medianMS: Double, structures: Int, triangles: Int, hit: Int?) {
        var times: [Double] = []
        var hit: Int?
        for _ in 0..<repetitions {
            let t0 = CACurrentMediaTime()
            hit = pick(atPixel: point, drawableSize: drawableSize)
            times.append((CACurrentMediaTime() - t0) * 1000)
        }
        let s = times.sorted()
        return (s.isEmpty ? 0 : s[s.count / 2], lastPickStructureCount, lastPickTriangles, hit)
    }

    /// Rende la scena corrente fuori schermo alla risoluzione richiesta.
    public func renderImage(width: Int, height: Int) -> CGImage? {
        guard width > 1, height > 1 else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                         height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let output = device.makeTexture(descriptor: d),
              renderOffscreen(width: width, height: height, into: output) != nil else { return nil }

        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * height)
        output.getBytes(&data, bytesPerRow: bytesPerRow,
                        from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue
                                                | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
