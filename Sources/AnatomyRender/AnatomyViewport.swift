import MetalKit
import SwiftUI
import simd
import AnatomyCore

#if os(macOS)
import AppKit
public typealias PlatformViewRepresentable = NSViewRepresentable
#else
import UIKit
public typealias PlatformViewRepresentable = UIViewRepresentable
#endif

/// Modificatore della selezione, indipendente dalla piattaforma.
public enum PointerModifier: Sendable {
    case none, additive, subtractive
}

/// Scorciatoie da tastiera riconosciute dal visualizzatore.
public struct KeyModifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let shift = KeyModifiers(rawValue: 1 << 1)
    public static let option = KeyModifiers(rawValue: 1 << 2)
    public static let control = KeyModifiers(rawValue: 1 << 3)
}

/// Vista Metal del visualizzatore anatomico.
///
/// `MTKView` esiste su macOS e su iOS: la classe è una sola e cambia solo il
/// modo di ricevere l'input — mouse, trackpad e tastiera sul Mac, gesti
/// multi-tocco su iPhone e iPad.
public final class AnatomyMetalView: MTKView {

    public var onSelect: ((SIMD2<Float>, PointerModifier) -> Void)?
    public var onDoubleClick: ((SIMD2<Float>) -> Void)?
    public var onHover: ((SIMD2<Float>?) -> Void)?
    public var onCameraChanged: (() -> Void)?
    public var onKey: ((String, KeyModifiers) -> Bool)?

    private weak var renderer: AnatomyRenderer?
    private var lastInteraction = CACurrentMediaTime()
    private let activeFPS = 120
    private let idleFPS = 12
    private var frameRateTimer: Timer?
    private var activityObservers: [NSObjectProtocol] = []

    public init(renderer: AnatomyRenderer) {
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = .bgra8Unorm
        depthStencilPixelFormat = .invalid
        sampleCount = 1
        clearColor = MTLClearColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)
        delegate = renderer
        // Disegno continuo: è l'unico modo affidabile per avere movimento fluido
        // sotto il dito dell'utente. Il consumo si controlla sospendendo la vista
        // quando non è visibile e abbassando la frequenza a scena ferma.
        isPaused = false
        enableSetNeedsDisplay = false
        preferredFramesPerSecond = activeFPS
        autoResizeDrawable = true
        observeActivity()
        frameRateTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.updateFrameRate()
        }
        #if os(iOS)
        installGestures()
        isMultipleTouchEnabled = true
        #endif
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("non supportato") }

    deinit {
        frameRateTimer?.invalidate()
        for o in activityObservers { NotificationCenter.default.removeObserver(o) }
    }

    /// Forza un disegno anche quando la vista è sospesa.
    public func requestRedraw() {
        noteInteraction()
        if isPaused { draw() }
        #if os(macOS)
        needsDisplay = true
        #else
        setNeedsDisplay()
        #endif
    }

    private func noteInteraction() {
        lastInteraction = CACurrentMediaTime()
        let fps = renderer?.recommendedFPS ?? activeFPS
        if preferredFramesPerSecond != fps { preferredFramesPerSecond = fps }
    }

    private func updateFrameRate() {
        guard let r = renderer else { return }
        let idle = CACurrentMediaTime() - lastInteraction > 2.0 && !r.isAnimating
        let wanted = idle ? idleFPS : min(activeFPS, r.recommendedFPS)
        if preferredFramesPerSecond != wanted { preferredFramesPerSecond = wanted }
    }

    /// Coordinate in pixel del drawable, origine in alto a sinistra.
    /// Posizione nella vista in coordinate normalizzate, y verso l'alto.
    private func normalizedPoint(_ location: CGPoint) -> SIMD2<Float> {
        let w = Float(max(bounds.width, 1)), h = Float(max(bounds.height, 1))
        let x = Float(location.x) / w * 2 - 1
        #if os(macOS)
        let y = Float(location.y) / h * 2 - 1
        #else
        let y = 1 - Float(location.y) / h * 2
        #endif
        return SIMD2(x, y)
    }

    private var viewAspect: Float { Float(bounds.width / max(bounds.height, 1)) }

    private func pixelPoint(_ location: CGPoint) -> SIMD2<Float> {
        #if os(macOS)
        let scale = Float(window?.backingScaleFactor ?? 2)
        return SIMD2(Float(location.x) * scale, Float(bounds.height - location.y) * scale)
        #else
        let scale = Float(contentScaleFactor)
        return SIMD2(Float(location.x) * scale, Float(location.y) * scale)
        #endif
    }

    // MARK: - Attività della finestra

    private func observeActivity() {
        let center = NotificationCenter.default
        #if os(macOS)
        let names: [NSNotification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification,
        ]
        #else
        let names: [NSNotification.Name] = [
            UIApplication.didBecomeActiveNotification,
            UIApplication.didEnterBackgroundNotification,
            UIApplication.willEnterForegroundNotification,
        ]
        #endif
        for name in names {
            activityObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateActivity()
            })
        }
    }

    private func updateActivity() {
        #if os(macOS)
        guard let window else { isPaused = true; return }
        let visible = window.isVisible && !window.isMiniaturized
            && window.occlusionState.contains(.visible)
        isPaused = !visible
        #else
        isPaused = UIApplication.shared.applicationState == .background || window == nil
        #endif
    }

    #if os(macOS)

    // MARK: - Input su Mac

    private var dragged = false
    private var lastHover = CACurrentMediaTime()
    private var trackingAreaRef: NSTrackingArea?

    public override var acceptsFirstResponder: Bool { true }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateActivity()
        noteInteraction()
        needsDisplay = true
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingAreaRef { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds,
                               options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(t)
        trackingAreaRef = t
    }

    private func modifier(_ event: NSEvent) -> PointerModifier {
        if event.modifierFlags.contains(.command) { return .subtractive }
        if event.modifierFlags.contains(.shift) { return .additive }
        return .none
    }

    private func local(_ event: NSEvent) -> SIMD2<Float> {
        pixelPoint(convert(event.locationInWindow, from: nil))
    }

    public override func mouseDown(with event: NSEvent) {
        noteInteraction()
        dragged = false
        if event.clickCount == 2 { onDoubleClick?(local(event)) }
    }

    public override func mouseDragged(with event: NSEvent) {
        noteInteraction()
        dragged = true
        guard let r = renderer else { return }
        let dx = Float(event.deltaX), dy = Float(event.deltaY)
        if event.modifierFlags.contains(.option) || event.modifierFlags.contains(.control) {
            r.camera.pan(deltaX: dx, deltaY: dy, viewportHeight: Float(bounds.height))
        } else {
            r.camera.orbit(deltaX: dx, deltaY: dy)
        }
        onCameraChanged?()
        needsDisplay = true
    }

    public override func mouseUp(with event: NSEvent) {
        noteInteraction()
        guard !dragged, event.clickCount == 1 else { return }
        onSelect?(local(event), modifier(event))
    }

    public override func rightMouseDragged(with event: NSEvent) {
        noteInteraction()
        guard let r = renderer else { return }
        r.camera.pan(deltaX: Float(event.deltaX), deltaY: Float(event.deltaY),
                     viewportHeight: Float(bounds.height))
        onCameraChanged?()
        needsDisplay = true
    }

    public override func otherMouseDragged(with event: NSEvent) { rightMouseDragged(with: event) }

    public override func scrollWheel(with event: NSEvent) {
        noteInteraction()
        guard let r = renderer else { return }
        if event.modifierFlags.contains(.shift) {
            r.camera.pan(deltaX: Float(event.scrollingDeltaX), deltaY: Float(event.scrollingDeltaY),
                         viewportHeight: Float(bounds.height))
        } else {
            let delta = Float(event.scrollingDeltaY)
            let unit: Float = event.hasPreciseScrollingDeltas ? 0.0035 : 0.06
            r.camera.zoom(factor: exp(-delta * unit),
                          toward: normalizedPoint(convert(event.locationInWindow, from: nil)),
                          aspect: viewAspect)
        }
        onCameraChanged?()
        needsDisplay = true
    }

    public override func magnify(with event: NSEvent) {
        noteInteraction()
        guard let r = renderer else { return }
        r.camera.zoom(factor: Float(1 - event.magnification),
                      toward: normalizedPoint(convert(event.locationInWindow, from: nil)),
                      aspect: viewAspect)
        onCameraChanged?()
        needsDisplay = true
    }

    public override func mouseMoved(with event: NSEvent) {
        noteInteraction()
        let now = CACurrentMediaTime()
        guard now - lastHover > 0.055 else { return }      // ~18 Hz
        lastHover = now
        onHover?(local(event))
    }

    public override func mouseExited(with event: NSEvent) { onHover?(nil) }

    public override func keyDown(with event: NSEvent) {
        noteInteraction()
        var mods: KeyModifiers = []
        if event.modifierFlags.contains(.command) { mods.insert(.command) }
        if event.modifierFlags.contains(.shift) { mods.insert(.shift) }
        if event.modifierFlags.contains(.option) { mods.insert(.option) }
        if event.modifierFlags.contains(.control) { mods.insert(.control) }
        if let chars = event.charactersIgnoringModifiers,
           onKey?(chars.lowercased(), mods) == true {
            needsDisplay = true
            return
        }
        super.keyDown(with: event)
    }

    #else

    // MARK: - Input multi-tocco su iPhone e iPad

    private var panPrevious: CGPoint = .zero

    private func installGestures() {
        let orbit = UIPanGestureRecognizer(target: self, action: #selector(handleOrbit(_:)))
        orbit.maximumNumberOfTouches = 1
        addGestureRecognizer(orbit)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        addGestureRecognizer(pan)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)
        pan.delegate = self

        // Trackpad (iPad con tastiera, e il Mac quando prova l'app nel
        // simulatore): lo scorrimento a due dita sposta il corpo come il
        // trascinamento a due dita sullo schermo, e il pizzico fa lo zoom
        // tramite il riconoscitore qui sopra. Nessun tocco: solo scorrimento.
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        scroll.allowedScrollTypesMask = .all
        scroll.maximumNumberOfTouches = 0
        scroll.delegate = self
        addGestureRecognizer(scroll)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.require(toFail: doubleTap)
        addGestureRecognizer(tap)

        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        press.minimumPressDuration = 0.35
        addGestureRecognizer(press)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        // Sugli schermi 3× si disegna a 2×: con l'antialiasing 4× la
        // differenza non si vede, e i pixel da riempire sono il 44% in meno.
        if let screen = window?.windowScene?.screen { contentScaleFactor = min(screen.nativeScale, 2) }
        updateActivity()
        noteInteraction()
        setNeedsDisplay()
    }

    @objc private func handleOrbit(_ g: UIPanGestureRecognizer) {
        noteInteraction()
        guard let r = renderer else { return }
        switch g.state {
        case .began: panPrevious = .zero
        case .changed:
            let t = g.translation(in: self)
            r.camera.orbit(deltaX: Float(t.x - panPrevious.x), deltaY: Float(t.y - panPrevious.y))
            panPrevious = t
            onCameraChanged?()
        default: panPrevious = .zero
        }
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        noteInteraction()
        guard let r = renderer else { return }
        switch g.state {
        case .began: panPrevious = .zero
        case .changed:
            let t = g.translation(in: self)
            r.camera.pan(deltaX: Float(t.x - panPrevious.x), deltaY: Float(t.y - panPrevious.y),
                         viewportHeight: Float(bounds.height))
            panPrevious = t
            onCameraChanged?()
        default: panPrevious = .zero
        }
    }

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        noteInteraction()
        guard let r = renderer, g.state == .changed else { return }
        r.camera.zoom(factor: Float(1 / max(g.scale, 0.01)),
                      toward: normalizedPoint(g.location(in: self)), aspect: viewAspect)
        g.scale = 1
        onCameraChanged?()
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        noteInteraction()
        onSelect?(pixelPoint(g.location(in: self)), .none)
    }

    @objc private func handleDoubleTap(_ g: UITapGestureRecognizer) {
        noteInteraction()
        onDoubleClick?(pixelPoint(g.location(in: self)))
    }

    /// Tocco prolungato: aggiunge alla selezione, l'equivalente di ⇧-clic.
    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        noteInteraction()
        guard g.state == .began else { return }
        let point = pixelPoint(g.location(in: self))
        onSelect?(point, .additive)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    #endif
}

#if os(iOS)
extension AnatomyMetalView: UIGestureRecognizerDelegate {
    /// Pizzicare e spostare con due dita devono poter avvenire insieme.
    public func gestureRecognizer(_ g: UIGestureRecognizer,
                                  shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        g is UIPinchGestureRecognizer || other is UIPinchGestureRecognizer
    }
}
#endif

/// Ponte SwiftUI verso la vista Metal, su entrambe le piattaforme.
public struct AnatomyViewportView: PlatformViewRepresentable {
    public let renderer: AnatomyRenderer
    public var onSelect: (SIMD2<Float>, PointerModifier) -> Void
    public var onDoubleClick: (SIMD2<Float>) -> Void
    public var onHover: (SIMD2<Float>?) -> Void
    public var onCameraChanged: () -> Void
    public var onKey: (String, KeyModifiers) -> Bool
    public var onViewReady: (AnatomyMetalView) -> Void

    public init(renderer: AnatomyRenderer,
                onSelect: @escaping (SIMD2<Float>, PointerModifier) -> Void,
                onDoubleClick: @escaping (SIMD2<Float>) -> Void,
                onHover: @escaping (SIMD2<Float>?) -> Void,
                onCameraChanged: @escaping () -> Void,
                onKey: @escaping (String, KeyModifiers) -> Bool,
                onViewReady: @escaping (AnatomyMetalView) -> Void) {
        self.renderer = renderer
        self.onSelect = onSelect
        self.onDoubleClick = onDoubleClick
        self.onHover = onHover
        self.onCameraChanged = onCameraChanged
        self.onKey = onKey
        self.onViewReady = onViewReady
    }

    private func makeView() -> AnatomyMetalView {
        let view = AnatomyMetalView(renderer: renderer)
        apply(to: view)
        DispatchQueue.main.async {
            #if os(macOS)
            view.window?.acceptsMouseMovedEvents = true
            view.window?.makeFirstResponder(view)
            #endif
            onViewReady(view)
        }
        return view
    }

    private func apply(to view: AnatomyMetalView) {
        view.onSelect = onSelect
        view.onDoubleClick = onDoubleClick
        view.onHover = onHover
        view.onCameraChanged = onCameraChanged
        view.onKey = onKey
    }

    #if os(macOS)
    public func makeNSView(context: Context) -> AnatomyMetalView { makeView() }
    public func updateNSView(_ view: AnatomyMetalView, context: Context) {
        apply(to: view)
        view.needsDisplay = true
    }
    #else
    public func makeUIView(context: Context) -> AnatomyMetalView { makeView() }
    public func updateUIView(_ view: AnatomyMetalView, context: Context) {
        apply(to: view)
        view.setNeedsDisplay()
    }
    #endif
}
