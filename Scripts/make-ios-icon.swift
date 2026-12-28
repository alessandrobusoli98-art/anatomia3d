import AppKit
import CoreGraphics

// Costruisce l'icona dell'app per iPhone e iPad dall'artwork di origine.
//
// Su iOS la maschera dell'icona la applica il sistema: l'immagine deve
// riempire tutto il quadrato, senza angoli chiari. L'artwork invece contiene
// il quadrato arrotondato su fondo chiaro, quindi qui si ritaglia il riquadro
// colorato e lo si ingrandisce quanto basta perché i suoi angoli arrotondati
// finiscano fuori dalla tela: restano solo pixel pieni.

let arguments = CommandLine.arguments
let root = arguments.count > 1 ? arguments[1] : FileManager.default.currentDirectoryPath
let sourceURL = URL(fileURLWithPath: root).appendingPathComponent("Resources/AppIcon-source.png")
let outputURL = URL(fileURLWithPath: root)
    .appendingPathComponent("iOS/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png")

guard let data = try? Data(contentsOf: sourceURL),
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    FileHandle.standardError.write("Artwork non leggibile: \(sourceURL.path)\n".data(using: .utf8)!)
    exit(1)
}

func samples(of img: CGImage) -> (pixels: [UInt8], width: Int, height: Int) {
    let w = img.width, h = img.height
    var buffer = [UInt8](repeating: 0, count: w * h * 4)
    buffer.withUnsafeMutableBytes { raw in
        let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return (buffer, w, h)
}

let full = samples(of: image)
// Riquadro dei pixel blu pieni: stessa soglia usata per l'icona del Mac.
var minX = full.width, minY = full.height, maxX = 0, maxY = 0
for y in 0..<full.height {
    for x in 0..<full.width {
        let i = (y * full.width + x) * 4
        let r = Int(full.pixels[i]), b = Int(full.pixels[i + 2]), a = Int(full.pixels[i + 3])
        guard a > 16, b - r > 70, r < 190 else { continue }
        minX = min(minX, x); maxX = max(maxX, x)
        minY = min(minY, y); maxY = max(maxY, y)
    }
}
guard minX < maxX, minY < maxY else {
    FileHandle.standardError.write("Nessun riquadro colorato individuato\n".data(using: .utf8)!)
    exit(1)
}
let side = max(maxX - minX, maxY - minY) + 1
let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
let crop = CGRect(x: max(0, min(full.width - side, cx - side / 2)),
                  y: max(0, min(full.height - side, cy - side / 2)),
                  width: side, height: side)
guard let squircle = image.cropping(to: crop) else { exit(1) }
print("artwork \(full.width)×\(full.height) → quadrato \(side)×\(side)")

let canvas = 1024

/// Disegna il quadrato ingrandito di `scale` e centrato, su tela opaca.
func render(scale: CGFloat) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: canvas, height: canvas, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    ctx.interpolationQuality = .high
    let size = CGFloat(canvas) * scale
    let origin = (CGFloat(canvas) - size) / 2
    ctx.draw(squircle, in: CGRect(x: origin, y: origin, width: size, height: size))
    return ctx.makeImage()
}

/// Gli angoli devono essere blu pieno: finché sono chiari, il quadrato
/// arrotondato non copre ancora la tela.
func cornersAreSolid(_ img: CGImage) -> Bool {
    let s = samples(of: img)
    // Si controlla tutto il bordo, un pixel per volta: basta una scheggia
    // chiara in un angolo perché l'icona stoni sulla schermata Home.
    let last = s.width - 1
    var points: [(Int, Int)] = []
    for i in 0...last {
        points.append((i, 0)); points.append((i, last))
        points.append((0, i)); points.append((last, i))
    }
    for (x, y) in points {
        let i = (y * s.width + x) * 4
        let r = Int(s.pixels[i]), b = Int(s.pixels[i + 2])
        if !(b - r > 60 && r < 200) { return false }
    }
    return true
}

var chosen: (scale: CGFloat, image: CGImage)?
var scale: CGFloat = 1.00
while scale <= 1.45 {
    if let candidate = render(scale: scale), cornersAreSolid(candidate) {
        chosen = (scale, candidate)
        break
    }
    scale += 0.01
}
guard let result = chosen else {
    FileHandle.standardError.write("Nessun ingrandimento riempie gli angoli\n".data(using: .utf8)!)
    exit(1)
}
print(String(format: "ingrandimento %.0f%% per riempire gli angoli", result.scale * 100))

try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(),
                                         withIntermediateDirectories: true)
guard let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.png" as CFString, 1, nil)
else { exit(1) }
CGImageDestinationAddImage(dest, result.image, nil)
guard CGImageDestinationFinalize(dest) else { exit(1) }
let bytes = (try? Data(contentsOf: outputURL).count) ?? 0
print("✓ \(outputURL.path) — 1024×1024, \(bytes / 1024) KB, senza canale alfa")
