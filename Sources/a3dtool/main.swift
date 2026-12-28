#if os(macOS)
import Foundation
import AnatomyCore
import AnatomyImport
import AnatomyRender
import simd
import AppKit

// Strumento a riga di comando per costruire e ispezionare i dataset anatomici.
// L'app usa lo stesso codice di importazione: questa CLI serve per lavorare in
// batch, verificare la copertura e riprodurre l'importazione in modo tracciabile.

// I comandi stanno in Commands/, uno per funzione; gli strumenti comuni in Support.swift.

let argv = Array(CommandLine.arguments.dropFirst())
guard let command = argv.first else { usage() }
let args = Args(Array(argv.dropFirst()))
AppPaths.ensureDirectories()

do {
    switch command {

    case "import-bodyparts3d": try runImportBodyparts3D()
    case "import": try runImport()
    case "list": try runList()
    case "info": try runInfo()
    case "search": try runSearch()
    case "structure": try runStructure()
    case "verify": try runVerify()
    case "render": try runRender()
    case "audit": try runAudit()
    case "bench": try runBench()
    case "pick-test": try runPickTest()
    case "export-gltf": try runExportGltf()
    case "export-web": try runExportWeb()
    case "export-open-models": try runExportOpenModels()
    case "pack-dataset": try runPackDataset()
    case "fetch-dataset": try runFetchDataset()
    case "import-attachments": try runImportAttachments()
    case "replace-geometry": try runReplaceGeometry()
    case "import-structures": try runImportStructures()
    case "dump-mesh": try runDumpMesh()
    case "dump-points": try runDumpPoints()
    case "smooth-normals": try runSmoothNormals()
    case "split-tendons": try runSplitTendons()
    case "refresh-manifest": try runRefreshManifest()
    case "districts": try runDistricts()
    case "full-detail": try runFullDetail()
    case "junctions": try runJunctions()
    case "bridge-tendons": try runBridgeTendons()
    case "prune-duplicates": try runPruneDuplicates()
    case "sheet-wrap": try runSheetWrap()
    case "reindex-search": try runReindexSearch()
    case "previews": try runPreviews()
    case "lod-table": try runLodTable()
    case "lod-explain": try runLodExplain()
    case "relod": try runRelod()
    case "catalog-keygen": try runCatalogKeygen()
    case "sign-catalog": try runSignCatalog()
    case "biomech-check": try runBiomechCheck()
    case "audit-views": try runAuditViews()

    default:
        usage()
    }
} catch {
    FileHandle.standardError.write("\nErrore: \(error.localizedDescription)\n".data(using: .utf8)!)
    exit(1)
}

#else
print("a3dtool è disponibile solo su macOS")
#endif
