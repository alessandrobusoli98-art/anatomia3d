import Foundation

/// Strutture da disegnare sempre al dettaglio pieno: i fogli che i livelli
/// ridotti bucano (parete addominale, muscoli del dorso, mesenteri, cute).
/// La lista la scrive `a3dtool full-detail`; viaggia con l'atlante e con
/// l'app, e vale quella dell'atlante quando c'è.
public enum FullDetailList {
    public static func load(dataset id: String) -> Set<String> {
        for data in DatasetResource.candidates("fulldetail", dataset: id) {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               obj["dataset"] as? String == id,
               let ids = obj["ids"] as? [String] {
                return Set(ids)
            }
        }
        return []
    }
}

/// Fogli che, a corpo intero, restano interamente sotto altri muscoli. Finché
/// tutte le strutture che li coprono sono visibili e opache, nei telefoni si
/// disegnano al livello ridotto: i buchi che quel livello apre nei fogli
/// sottili non si possono vedere. Appena se ne toglie anche uno (strati,
/// trasparenza, sezione, esploso, selezione) tornano al dettaglio pieno.
/// Chiave: il foglio coperto; valore: tutte le strutture che lo coprono.
public enum CoveredSheets {
    public static let bodyparts3d: [String: [String]] = [
        // intercostali interni: sotto gli esterni e, davanti fra le
        // cartilagini, sotto il grande pettorale
        "FMA9757": ["FMA9756", "FMA79979", "FMA79980"],
        // intercostali intimi: sotto gli interni
        "FMA9758": ["FMA9757"],
        // diaframma: dentro la gabbia toracica e la parete addominale
        "FMA13295": ["FMA9756", "FMA13336", "FMA13337"],
        // tenie del colon: dentro la parete addominale
        "FMA15042": ["FMA13336", "FMA13337"],
        "FMA15043": ["FMA13336", "FMA13337"],
        "FMA15044": ["FMA13336", "FMA13337"],
        // trasverso dell'addome (Z-Anatomy): sotto l'obliquo esterno del suo
        // lato. L'obliquo interno no: affiora nel triangolo lombare.
        "ZA423879": ["FMA13336"], "ZAADF4B4": ["FMA13337"],
    ]
}

/// File di dati derivati di un atlante: prima quello installato accanto
/// all'atlante, poi quello nel bundle dell'app.
public enum DatasetResource {
    public static func candidates(_ name: String, dataset id: String) -> [Data] {
        let local = AppPaths.datasetDirectory(id).appendingPathComponent("\(name).json")
        return [local, Bundle.module.url(forResource: name, withExtension: "json")]
            .compactMap { $0 }
            .compactMap { try? Data(contentsOf: $0) }
    }
}
