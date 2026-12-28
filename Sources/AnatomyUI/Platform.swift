import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics
import AnatomyRender

typealias AnatomyMetalViewRef = AnatomyMetalView

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Piccolo strato di compatibilità fra macOS e iOS.
/// Tutto ciò che differisce fra le due piattaforme passa da qui, così le viste
/// restano uniche.
enum Platform {

    /// Codifica PNG senza passare da AppKit o UIKit.
    static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// Immagine SwiftUI da un file su disco.
    /// Immagine in forma di bitmap Core Graphics, per chi deve leggerne i
    /// pixel invece che mostrarla.
    static func cgImage(contentsOf url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func image(contentsOf url: URL) -> Image? {
        #if os(macOS)
        guard let ns = NSImage(contentsOf: url) else { return nil }
        return Image(nsImage: ns)
        #else
        guard let data = try? Data(contentsOf: url), let ui = UIImage(data: data) else { return nil }
        return Image(uiImage: ui)
        #endif
    }

    /// Fondo pieno dei pannelli di testo, adatto alla piattaforma.
    static var panelBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .secondarySystemBackground)
        #endif
    }

    /// Cartella dove salvare le immagini esportate.
    static var exportDirectory: URL {
        #if os(macOS)
        let base = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Anatomy 3D Pro", isDirectory: true)
        #else
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Immagini", isDirectory: true)
        #endif
    }

    /// Su iPhone e iPad il contenuto va condiviso, non salvato con un pannello.
    static var usesShareSheet: Bool {
        #if os(macOS) 
        false
        #else
        true
        #endif
    }

    /// Rapporto fra pixel del drawable e punti della vista.
    static func scaleFactor(of view: AnatomyMetalViewRef?) -> CGFloat {
        #if os(macOS)
        return view?.window?.backingScaleFactor ?? 2
        #else
        return view?.contentScaleFactor ?? 2
        #endif
    }

    static func feedbackSelection() {
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
}
