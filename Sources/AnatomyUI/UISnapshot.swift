#if os(macOS)
import AppKit
import SwiftUI
import AnatomyCore

/// Verifica visiva dell'interfaccia: apre la finestra, la impagina alle
/// dimensioni richieste e ne salva un'immagine.
///
///   Anatomy3DPro --ui-snapshot out.png --size 1080x680 [--select FMA24474]
///                [--inspector-off] [--delay 3]
public enum UISnapshot {

    public static func runFromCommandLine() {
        var out = URL(fileURLWithPath: "ui-snapshot.png")
        var width = 1440, height = 900
        var delay: TimeInterval = 3.0
        var select: String?
        var appearance: String = "dark"

        let args = CommandLine.arguments
        for (i, a) in args.enumerated() {
            switch a {
            case "--ui-snapshot":
                if i + 1 < args.count, !args[i + 1].hasPrefix("--") {
                    out = URL(fileURLWithPath: args[i + 1])
                }
            case "--size":
                if i + 1 < args.count {
                    let parts = args[i + 1].lowercased().components(separatedBy: "x")
                    if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) {
                        width = w; height = h
                    }
                }
            case "--select":
                if i + 1 < args.count { select = args[i + 1] }
            case "--appearance":
                if i + 1 < args.count { appearance = args[i + 1] }
            case "--delay":
                if i + 1 < args.count, let d = Double(args[i + 1]) { delay = d }
            default: break
            }
        }
        AppModel.selectOnLaunch = select
        run(size: CGSize(width: width, height: height), delay: delay, output: out, appearance: appearance)
    }

    static func run(size: CGSize, delay: TimeInterval, output: URL, appearance: String = "dark") {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: appearance == "light" ? .aqua : .darkAqua)

        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Anatomy 3D Pro"
        let hosting = NSHostingView(rootView: ContentView())
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.setContentSize(size)
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()

        RunLoop.main.run(until: Date().addingTimeInterval(delay))
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))

        // Stato del renderer nella finestra reale: conferma che il percorso
        // Metal in finestra ha davvero disegnato dei frame.
        if let model = AppModel.current {
            let st = model.stats
            let frames = model.renderer?.framesRendered ?? 0
            print(String(format: "  renderer in finestra: %d frame disegnati, %.0f FPS, %.2f ms/frame, %d draw call, %d triangoli, %d strutture visibili",
                         frames, st.fps, st.frameTimeMS, st.drawCalls, st.triangles, st.visibleStructures))
            if frames == 0 {
                FileHandle.standardError.write("  ATTENZIONE: nessun frame disegnato in finestra\n".data(using: .utf8)!)
            }
            if let s = model.primary {
                print("  selezione: \(s.displayName) [\(s.conceptID)]")
            }
        }

        guard let view = window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            FileHandle.standardError.write("Cattura non riuscita\n".data(using: .utf8)!)
            exit(1)
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
        do {
            try data.write(to: output)
            print("Snapshot: \(output.path) (\(Int(size.width))×\(Int(size.height)))")
            // Elenca le viste che escono dai bordi della finestra: controllo
            // automatico dei contenuti che sbordano.
            let overflow = overflowingViews(in: view)
            if overflow.isEmpty {
                print("  nessun contenuto fuori dai bordi")
            } else {
                print("  contenuti fuori dai bordi: \(overflow.count)")
                for o in overflow.prefix(12) { print("    \(o)") }
            }
        } catch {
            FileHandle.standardError.write("Scrittura non riuscita: \(error)\n".data(using: .utf8)!)
            exit(1)
        }
        exit(0)
    }

    /// Cerca ricorsivamente viste il cui frame esce dai limiti della finestra.
    static func overflowingViews(in root: NSView) -> [String] {
        var out: [String] = []
        let bounds = root.bounds.insetBy(dx: -1, dy: -1)
        func walk(_ v: NSView, depth: Int) {
            guard depth < 40 else { return }
            for sub in v.subviews {
                let f = sub.convert(sub.bounds, to: root)
                if !f.isEmpty, f.width > 4, f.height > 4, !bounds.contains(f) {
                    let kind = String(describing: type(of: sub))
                    // Le viste con scorrimento gestiscono da sole il contenuto eccedente.
                    let scrollable = sequence(first: sub, next: { $0.superview })
                        .contains { $0 is NSScrollView }
                    if !scrollable {
                        out.append("\(kind) \(f.integral) fuori da \(root.bounds.integral)")
                    }
                }
                walk(sub, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return out
    }
}

#endif
