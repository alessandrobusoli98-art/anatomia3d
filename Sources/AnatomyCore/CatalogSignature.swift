import CryptoKit
import Foundation

/// Firma del catalogo dei dataset.
///
/// L'impronta SHA-256 di ogni archivio arriva dentro il catalogo, dallo
/// stesso server dell'archivio: protegge da un download rovinato, ma chi
/// controllasse il sito potrebbe pubblicare archivio e impronta nuovi
/// insieme. La firma Ed25519 chiude il cerchio: il catalogo vale solo se è
/// firmato con la chiave privata di chi pubblica l'atlante, che non sta sul
/// server, e l'app conosce la chiave pubblica fin dalla compilazione.
public enum CatalogSignature {
    /// Chiave pubblica con cui l'app verifica `catalog.json.sig`.
    public static let publicKeyBase64 = "G+Ze01qIA5sQoJoX6feUODZGwnvC+psYAzkNuzBMp34="

    /// Nome del file di firma, accanto al catalogo.
    public static let fileSuffix = ".sig"

    public enum Failure: LocalizedError {
        case missing
        case invalid
        case badKey

        public var errorDescription: String? {
            switch self {
            case .missing: return "Il catalogo dei dataset non è firmato: l'aggiornamento non è sicuro e non verrà proposto."
            case .invalid: return "La firma del catalogo dei dataset non è valida: l'aggiornamento non verrà proposto."
            case .badKey: return "Chiave di firma non valida."
            }
        }
    }

    /// Vero se `signature` (Base64) è la firma di `data` con la chiave pubblica indicata.
    public static func isValid(_ signature: String, for data: Data,
                               publicKeyBase64: String = CatalogSignature.publicKeyBase64) -> Bool {
        guard let keyData = Data(base64Encoded: publicKeyBase64),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        return key.isValidSignature(sig, for: data)
    }

    /// Firma `data` con la chiave privata (32 byte in Base64). Restituisce la firma in Base64.
    public static func sign(_ data: Data, privateKeyBase64: String) throws -> String {
        guard let raw = Data(base64Encoded: privateKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        else { throw Failure.badKey }
        return try key.signature(for: data).base64EncodedString()
    }

    /// Una coppia di chiavi nuova: (privata, pubblica), in Base64.
    public static func makeKeyPair() -> (privateKey: String, publicKey: String) {
        let key = Curve25519.Signing.PrivateKey()
        return (key.rawRepresentation.base64EncodedString(), key.publicKey.rawRepresentation.base64EncodedString())
    }

    /// Chiave pubblica corrispondente a una privata.
    public static func publicKey(forPrivate privateKeyBase64: String) throws -> String {
        guard let raw = Data(base64Encoded: privateKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        else { throw Failure.badKey }
        return key.publicKey.rawRepresentation.base64EncodedString()
    }

    /// Firma un file di catalogo e scrive la firma accanto (`catalog.json.sig`).
    /// La firma copre i byte esatti del file: va rifatta dopo ogni modifica.
    @discardableResult
    public static func signFile(_ catalog: URL, privateKeyURL: URL) throws -> URL {
        let key = try String(contentsOf: privateKeyURL, encoding: .utf8)
        let signature = try sign(try Data(contentsOf: catalog), privateKeyBase64: key)
        let out = URL(fileURLWithPath: catalog.path + fileSuffix)
        try (signature + "\n").write(to: out, atomically: true, encoding: .utf8)
        return out
    }

    #if os(macOS)
    /// Dove `a3dtool` cerca la chiave privata se non ne riceve un'altra:
    /// fuori dal progetto, perché non finisca mai nel repository né sul server.
    public static var defaultPrivateKeyURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/anatomy3d/catalog-signing.key")
    }
    #endif
}
