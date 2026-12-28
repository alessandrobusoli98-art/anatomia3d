import AppKit
import CoreGraphics

// Costruisce Resources/AppIcon.icns dall'artwork di origine.
//
// L'immagine fornita contiene il quadrato arrotondato su uno sfondo chiaro:
// qui si individua il riquadro colorato, lo si ritaglia e lo si ricompone su
// tela trasparente nelle proporzioni delle icone macOS (artwork all'80,5%
// della tela), così nel Dock l'icona ha i margini giusti e nessun bordo bianco.

let arguments = CommandLine.arguments
let root = arguments.count > 1 ? arguments[1] : FileManager.default.currentDirectoryPath
let sourceURL = URL(fileURLWithPath: root).appendingPathComponent("Resources/AppIcon-source.png")
let outputURL = URL(fileURLWithPath: root).appendingPathComponent("Resources/AppIcon.icns")

guard let data = try? Data(contentsOf: sourceURL),
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    FileHandle.standardError.write("Artwork non leggibile: \(sourceURL.path)\n".data(using: .utf8)!)
    exit(1)
}

let width = image.width, height = image.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

// Riquadro dei pixel "colorati": lo sfondo è quasi bianco e desaturato.
var minX = width, minY = height, maxX = 0, maxY = 0
for y in 0..<height {
    for x in 0..<width {
        let i = (y * width + x) * 4
        let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2]), a = Int(pixels[i + 3])
        guard a > 16 else { continue }
        // Il quadrato è blu pieno, lo sfondo è un azzurro chiarissimo quasi
        // bianco: si richiede un blu nettamente dominante e non luminoso.
        let blueDominance = b - r
        if blueDominance > 70 && r < 190 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}
guard minX < maxX, minY < maxY else {
    FileHandle.standardError.write("Nessun riquadro colorato individuato\n".data(using: .utf8)!)
    exit(1)
}
// Il ritaglio si porta a quadrato attorno al centro del riquadro rilevato:
// l'artwork non viene deformato e l'icona resta nelle proporzioni di sistema.
// Piccolo ritaglio verso l'interno: elimina la riga chiara dello sfondo che
// resta attaccata agli angoli arrotondati.
let inset = max(2, (maxX - minX) / 150)
let side = max(maxX - minX, maxY - minY) + 1 - inset * 2
let centerX = (minX + maxX) / 2, centerY = (minY + maxY) / 2
let originX = max(0, min(width - side, centerX - side / 2))
let originY = max(0, min(height - side, centerY - side / 2))
let cropRect = CGRect(x: originX, y: originY, width: min(side, width), height: min(side, height))
guard let cropped = image.cropping(to: cropRect) else { exit(1) }
print("artwork \(width)×\(height) → riquadro \(Int(cropRect.width))×\(Int(cropRect.height))")

func render(size: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
    ctx.interpolationQuality = .high
    let content = CGFloat(size) * 0.805
    let origin = (CGFloat(size) - content) / 2
    ctx.draw(cropped, in: CGRect(x: origin, y: origin, width: content, height: content))
    return ctx.makeImage()
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("Anatomy3DPro-\(UUID().uuidString).iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(name: String, size: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for v in variants {
    guard let rendered = render(size: v.size) else { continue }
    let url = iconset.appendingPathComponent("\(v.name).png")
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
    else { continue }
    CGImageDestinationAddImage(dest, rendered, nil)
    CGImageDestinationFinalize(dest)
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", outputURL.path]
try task.run()
task.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
if task.terminationStatus == 0 {
    let bytes = (try? Data(contentsOf: outputURL).count) ?? 0
    print("✓ \(outputURL.path) (\(bytes / 1024) KB)")
} else {
    FileHandle.standardError.write("iconutil non riuscito\n".data(using: .utf8)!)
    exit(1)
}
