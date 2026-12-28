import Foundation

/// Licenza della geometria di una struttura.
///
/// Z-Anatomy arriva con tre dichiarazioni diverse: CC BY 4.0 nella pagina
/// Zenodo, CC BY-SA 2.1 Japan nel `Licence.txt` dello zip, CC BY-SA 4.0 nel
/// repository GitHub. Tutto ciò che ne deriva si distribuisce sotto CC BY-SA
/// 4.0, che le rispetta tutte: l'articolo 5 della 2.1 Japan ammette per le
/// opere derivate una versione più recente con gli stessi elementi. Le ragioni
/// e il testo della licenza stanno in `Docs/DATASETS.md` e `Docs/licenze`.
public enum GeometryLicense {
    public static let shareAlikeName = "CC BY-SA 4.0"
    public static let shareAlikeURL = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!
    /// Pagina da cui chiunque scarica i modelli derivati, in glTF.
    public static let openModelsURL = URL(string: "https://anatomia3d.app/open-models")!

    public static let zenodoURL = "https://doi.org/10.5281/zenodo.4953712"

    /// Attribuzione dei modelli derivati. Z-Anatomy deriva a sua volta da
    /// BodyParts3D, e il suo `Licence.txt` chiede di citare entrambi.
    public static let shareAlikeCredit = "Z-Anatomy (Okubo K., Kervyn G.), doi:10.5281/zenodo.4953712, "
        + "da BodyParts3D, © The Database Center for Life Science; modificati per Anatomia 3D, CC BY-SA 4.0"

    /// Attribuzione completa per il campo `copyright` dei glTF esportati.
    public static let shareAlikeCopyright = "\"Open source atlas of human anatomy\" (Z-Anatomy), Okubo K. and Kervyn G., "
        + "https://doi.org/10.5281/zenodo.4953712, based on BodyParts3D, (c) The Database Center for Life Science. "
        + "Modified for Anatomia 3D (https://anatomia3d.app/open-models). "
        + "Licensed under CC BY-SA 4.0, https://creativecommons.org/licenses/by-sa/4.0/"

    /// Licenza riassuntiva di un atlante che contiene anche parti share-alike.
    public static let mixedLicense = "CC BY 4.0; CC BY-SA 4.0 per le parti derivate da Z-Anatomy"

    /// Dichiarazione usata fino alla r22, che dava CC BY 4.0 alle parti da Z-Anatomy.
    static let formerClaim = "Z-Anatomy (Okubo K., Kervyn G.), CC BY 4.0, doi:10.5281/zenodo.4953712"
    static let currentClaim = "Z-Anatomy (Okubo K., Kervyn G.), doi:10.5281/zenodo.4953712, modificati, "
        + "CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/), "
        + "in download libero su https://anatomia3d.app/open-models"

    /// Vero se la struttura prende forma, contorno o confini da Z-Anatomy.
    /// Le porzioni ritagliate da una di queste si aggiungono a parte, con le
    /// relazioni: vedi `AnatomyDB.shareAlikeConceptIDs()`.
    static func derivesFromZAnatomy(conceptID: String, datasetName: String, description: String?) -> Bool {
        datasetName == "z-anatomy"
            // ZA: impronte, muscoli, nervi, vasi e lamine. TD: tendini separati
            // lungo le impronte. TB: raccordi che finiscono sul loro contorno.
            || conceptID.hasPrefix("ZA") || conceptID.hasPrefix("TD") || conceptID.hasPrefix("TB")
            // Le ricostruzioni dichiarano nella descrizione le guide che usano.
            || description?.range(of: "Z-Anatomy", options: .caseInsensitive) != nil
    }
}

extension AnatomyDB {
    /// Strutture il cui modello deriva da Z-Anatomy e segue CC BY-SA 4.0:
    /// quelle prese o ricostruite da lì e tutte le porzioni ricavate da esse.
    public func shareAlikeConceptIDs() -> Set<String> {
        var ids = Set(allStructures().filter {
            GeometryLicense.derivesFromZAnatomy(conceptID: $0.conceptID, datasetName: $0.datasetName,
                                               description: $0.descriptionText)
        }.map(\.conceptID))
        var children: [String: [String]] = [:]
        for pair in relationPairs(kind: .carvedFrom) { children[pair.dst, default: []].append(pair.src) }
        var queue = Array(ids)
        while let parent = queue.popLast() {
            for child in children[parent] ?? [] where ids.insert(child).inserted { queue.append(child) }
        }
        return ids
    }
}

extension DatasetManifest {
    /// Manifest con la licenza corretta: gli atlanti preparati prima del
    /// 27 dicembre 2026 dichiaravano CC BY 4.0 anche per Z-Anatomy.
    public var withCurrentLicensing: DatasetManifest {
        var m = self
        m.attribution = attribution.replacingOccurrences(of: GeometryLicense.formerClaim, with: GeometryLicense.currentClaim)
        guard m.attribution.contains(GeometryLicense.currentClaim) else { return m }
        if license == "CC BY 4.0" {
            m.license = GeometryLicense.mixedLicense
        } else {
            m.license = license.replacingOccurrences(of: "CC BY 4.0 (BodyParts3D, Z-Anatomy, Human Reference Atlas)",
                                                     with: "CC BY 4.0 (BodyParts3D, Human Reference Atlas) · CC BY-SA 4.0 (parti derivate da Z-Anatomy)")
        }
        return m
    }
}
