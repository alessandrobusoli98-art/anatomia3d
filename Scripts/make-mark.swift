import AppKit
import CoreGraphics

// Estrae il teschio dall'artwork dell'icona come immagine con canale alfa.
//
// Serve al rivelo in vetro della pagina iniziale, che lavora sulla forma e
// non sui colori: dandogli l'icona intera rivelerebbe un quadrato.
//
// Il quadrato blu si individua dai pixel di blu saturo e si ricostruisce come
// superellisse sul loro riquadro: così gli angoli arrotondati restano fuori
// senza portarsi dentro lo sfondo chiaro della tavola. Dentro quel contorno
// il teschio si separa per luminosità — è bianco e azzurro chiaro su un blu
// nettamente più scuro — con una rampa morbida, perché un taglio netto
// darebbe bordi a scalini e il vetro li ingrandisce.

let root = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
let sourceURL = URL(fileURLWithPath: root).appendingPathComponent("Resources/AppIcon-source.png")
let outputURL = URL(fileURLWithPath: root).appendingPathComponent("web/public/logo-mark.png")

guard let data = try? Data(contentsOf: sourceURL),
      let src = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    FileHandle.standardError.write("Artwork non leggibile\n".data(using: .utf8)!); exit(1)
}

let w = image.width, h = image.height
var px = [UInt8](repeating: 0, count: w * h * 4)
guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8,
                          bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

@inline(__always) func luminance(_ i: Int) -> Double {
    (0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])) / 255.0
}
@inline(__always) func isSaturatedBlue(_ i: Int) -> Bool {
    let r = Int(px[i]), b = Int(px[i + 2])
    return b - r > 70 && r < 190
}

var minX = w, minY = h, maxX = -1, maxY = -1
for y in 0..<h {
    for x in 0..<w where isSaturatedBlue((y * w + x) * 4) {
        minX = min(minX, x); maxX = max(maxX, x)
        minY = min(minY, y); maxY = max(maxY, y)
    }
}
guard minX < maxX else { FileHandle.standardError.write("Quadrato non trovato\n".data(using: .utf8)!); exit(1) }

let cx = Double(minX + maxX) / 2, cy = Double(minY + maxY) / 2
// Mezzo lato, rientrato: il bordo sfumato del quadrato ha luminosità
// intermedia e, lasciato dentro, disegnerebbe un filo chiaro attorno al segno.
let half = Double(max(maxX - minX, maxY - minY)) / 2 * 0.90
let exponent = 5.0   // esponente della superellisse: l'arrotondamento Apple

var out = [UInt8](repeating: 0, count: w * h * 4)
var marked = 0
for y in max(0, minY)...min(h - 1, maxY) {
    for x in max(0, minX)...min(w - 1, maxX) {
        let u = abs(Double(x) - cx) / half, v = abs(Double(y) - cy) / half
        guard pow(u, exponent) + pow(v, exponent) <= 1 else { continue }
        let i = (y * w + x) * 4
        // Il blu di fondo sta sotto 0,65 di luminosità, il segno sopra 0,74.
        let t = min(1, max(0, (luminance(i) - 0.655) / 0.085))
        guard t > 0 else { continue }
        let a = UInt8(t * 255)
        out[i] = a; out[i + 1] = a; out[i + 2] = a; out[i + 3] = a
        if t > 0.5 { marked += 1 }
    }
}
guard marked > 1000 else { FileHandle.standardError.write("Segno vuoto\n".data(using: .utf8)!); exit(1) }

guard let outCtx = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8,
                             bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let result = outCtx.makeImage() else { exit(1) }
try? FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, "public.png" as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, result, nil)
guard CGImageDestinationFinalize(dest) else { exit(1) }
print("✓ \(outputURL.path) — \(marked) pixel di segno, quadrato \(Int(half * 2)) px")
