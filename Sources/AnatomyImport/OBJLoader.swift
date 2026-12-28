import Foundation
import simd

/// Lettore Wavefront OBJ orientato alla velocità: scansione a byte, nessuna
/// costruzione di String per riga. Gestisce v / vn / f (anche poligoni e indici
/// negativi) e i gruppi g / o.
public enum OBJLoader {

    public struct Group {
        public var name: String
        public var indices: [UInt32]
    }

    public struct Result {
        public var positions: [SIMD3<Float>]
        public var normals: [SIMD3<Float>]
        public var groups: [Group]
        /// Tutti i triangoli, indipendentemente dal gruppo.
        public var allIndices: [UInt32] { groups.flatMap(\.indices) }
    }

    public enum Failure: Error, LocalizedError {
        case unreadable(String)
        public var errorDescription: String? {
            switch self { case .unreadable(let p): return "File OBJ non leggibile: \(p)" }
        }
    }

    public static func load(url: URL) throws -> Result {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            throw Failure.unreadable(url.path)
        }
        return data.withUnsafeBytes { raw -> Result in
            parse(raw.bindMemory(to: UInt8.self))
        }
    }

    public static func parse(_ buf: UnsafeBufferPointer<UInt8>) -> Result {
        var positions: [SIMD3<Float>] = []
        var normalsIn: [SIMD3<Float>] = []
        var normalsOut: [SIMD3<Float>] = []
        var groups: [Group] = []
        var currentName = ""
        var currentIndices: [UInt32] = []
        // Nei dataset anatomici le normali sono spesso indicizzate 1:1 con i
        // vertici (f v//v): in quel caso si riusano invece di ricalcolarle.
        var normalsAligned = true

        let n = buf.count
        var i = 0

        @inline(__always) func skipSpaces() {
            while i < n, buf[i] == 32 || buf[i] == 9 { i += 1 }
        }
        @inline(__always) func atLineEnd() -> Bool {
            i >= n || buf[i] == 10 || buf[i] == 13
        }
        @inline(__always) func skipLine() {
            while i < n, buf[i] != 10 { i += 1 }
            if i < n { i += 1 }
        }
        // Parser decimale dedicato: evita una allocazione per ogni numero letto
        // (il dataset completo contiene milioni di coordinate).
        @inline(__always) func readFloat() -> Float? {
            skipSpaces()
            guard i < n else { return nil }
            var sign: Double = 1
            if buf[i] == 43 { i += 1 } else if buf[i] == 45 { sign = -1; i += 1 }
            var mantissa: Double = 0
            var digits = 0
            while i < n, buf[i] >= 48, buf[i] <= 57 {
                mantissa = mantissa * 10 + Double(buf[i] - 48); i += 1; digits += 1
            }
            if i < n, buf[i] == 46 {
                i += 1
                var scale: Double = 0.1
                while i < n, buf[i] >= 48, buf[i] <= 57 {
                    mantissa += Double(buf[i] - 48) * scale
                    scale *= 0.1; i += 1; digits += 1
                }
            }
            guard digits > 0 else { return nil }
            if i < n, buf[i] == 101 || buf[i] == 69 {               // e / E
                i += 1
                var esign = 1
                if i < n, buf[i] == 43 { i += 1 } else if i < n, buf[i] == 45 { esign = -1; i += 1 }
                var exp = 0
                while i < n, buf[i] >= 48, buf[i] <= 57 { exp = exp * 10 + Int(buf[i] - 48); i += 1 }
                mantissa *= pow(10.0, Double(esign * exp))
            }
            return Float(sign * mantissa)
        }
        /// Legge un riferimento di faccia "v", "v/t", "v//n", "v/t/n".
        @inline(__always) func readFaceRef() -> (v: Int, nIdx: Int)? {
            skipSpaces()
            guard !atLineEnd() else { return nil }
            var sign = 1
            if buf[i] == 45 { sign = -1; i += 1 }
            var v = 0, digits = 0
            while i < n, buf[i] >= 48, buf[i] <= 57 { v = v * 10 + Int(buf[i] - 48); i += 1; digits += 1 }
            guard digits > 0 else { skipLine(); return nil }
            var normalIndex = 0
            if i < n, buf[i] == 47 {
                i += 1
                // componente texture (ignorata)
                while i < n, buf[i] >= 48, buf[i] <= 57 { i += 1 }
                if i < n, buf[i] == 47 {
                    i += 1
                    var nsign = 1
                    if i < n, buf[i] == 45 { nsign = -1; i += 1 }
                    var nv = 0, nd = 0
                    while i < n, buf[i] >= 48, buf[i] <= 57 { nv = nv * 10 + Int(buf[i] - 48); i += 1; nd += 1 }
                    if nd > 0 { normalIndex = nsign * nv }
                }
            }
            return (sign * v, normalIndex)
        }
        @inline(__always) func readToken() -> String {
            skipSpaces()
            let start = i
            while i < n, buf[i] != 10, buf[i] != 13 { i += 1 }
            guard i > start else { return "" }
            return String(decoding: UnsafeBufferPointer(rebasing: buf[start..<i]), as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
        }
        func flushGroup() {
            if !currentIndices.isEmpty {
                groups.append(Group(name: currentName, indices: currentIndices))
                currentIndices = []
            }
        }

        while i < n {
            skipSpaces()
            if i >= n { break }
            let c = buf[i]
            if c == 35 { skipLine(); continue }                      // '#'
            if c == 118 {                                            // 'v'
                let next = i + 1 < n ? buf[i + 1] : 0
                if next == 32 || next == 9 {
                    i += 1
                    let x = readFloat() ?? 0, y = readFloat() ?? 0, z = readFloat() ?? 0
                    positions.append(SIMD3(x, y, z))
                    skipLine(); continue
                } else if next == 110 {                               // 'vn'
                    i += 2
                    let x = readFloat() ?? 0, y = readFloat() ?? 0, z = readFloat() ?? 0
                    normalsIn.append(SIMD3(x, y, z))
                    skipLine(); continue
                } else { skipLine(); continue }                        // vt, vp
            }
            if c == 102 {                                            // 'f'
                i += 1
                var refs: [(v: Int, nIdx: Int)] = []
                while !atLineEnd() {
                    guard let r = readFaceRef() else { break }
                    refs.append(r)
                    skipSpaces()
                }
                if refs.count >= 3 {
                    func resolve(_ v: Int) -> UInt32 {
                        v > 0 ? UInt32(v - 1) : UInt32(max(0, positions.count + v))
                    }
                    // Triangolazione a ventaglio: le mesh anatomiche sono convesse
                    // a livello di singola faccia nei dataset usati.
                    for k in 1..<(refs.count - 1) {
                        currentIndices.append(resolve(refs[0].v))
                        currentIndices.append(resolve(refs[k].v))
                        currentIndices.append(resolve(refs[k + 1].v))
                    }
                    for r in refs where r.nIdx != 0 && r.nIdx != r.v { normalsAligned = false }
                }
                skipLine(); continue
            }
            if c == 103 || c == 111 {                                 // 'g' / 'o'
                i += 1
                let name = readToken()
                flushGroup()
                currentName = name
                skipLine(); continue
            }
            skipLine()
        }
        flushGroup()

        // Le normali OBJ sono indicizzate separatamente: quando il numero coincide
        // con i vertici le riusiamo, altrimenti vengono ricalcolate a valle.
        if !normalsIn.isEmpty && normalsIn.count == positions.count && normalsAligned {
            normalsOut = normalsIn
        }
        return Result(positions: positions, normals: normalsOut, groups: groups)
    }
}
