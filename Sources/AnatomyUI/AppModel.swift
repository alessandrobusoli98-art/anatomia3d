import Foundation
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import simd
import UniformTypeIdentifiers
import AnatomyCore
import AnatomyRender
import AnatomyImport

/// Stato dell'applicazione: dataset attivo, scena, selezione, ricerca,
/// strumenti. Fa da ponte fra l'interfaccia SwiftUI e il renderer, che lavora
/// su indici del pack.
@Observable
public final class AppModel {

    public enum Phase {
        case noDataset
        case importing(Double, String)
        case loading
        case ready
        case failed(String)
    }

    public var phase: Phase = .noDataset
    public var manifest: DatasetManifest?
    public var installedDatasets: [DatasetManifest] = []

    // MARK: Atlante scaricabile da anatomia3d.app

    /// Catalogo remoto dei dataset pronti all'uso.
    public var catalog: DatasetCatalog?
    public var catalogError: String?
    public var isLoadingCatalog = false
    /// Stato del download in corso, se c'è.
    public var downloadStage: DatasetDownload.Stage?
    @ObservationIgnored var download: DatasetDownload?
    /// Versione dell'app desktop più recente pubblicata, se più nuova di questa.
    public var availableUpdate: DatasetCatalog.AppRelease?
    /// Atlante più recente nel catalogo rispetto a quello installato.
    public var datasetUpdate: DatasetCatalog.Entry?
    public var datasetUpdateDismissed = false
    /// Avviso di nuova versione dell'app chiuso dall'utente in questa sessione.
    public var appUpdateDismissed = false

    @ObservationIgnored public internal(set) var db: AnatomyDB? {
        didSet { shareAlikeIDs = nil }
    }
    /// Strutture sotto CC BY-SA 4.0, calcolate alla prima richiesta.
    @ObservationIgnored private var shareAlikeIDs: Set<String>?

    /// Vero se il modello deriva da Z-Anatomy e segue CC BY-SA 4.0.
    func isShareAlike(_ conceptID: String) -> Bool {
        if shareAlikeIDs == nil { shareAlikeIDs = db?.shareAlikeConceptIDs() }
        return shareAlikeIDs?.contains(conceptID) ?? false
    }
    /// Archivio personale di segnalibri, note e viste, separato dall'atlante.
    @ObservationIgnored var userStore: AnatomyDB?
    /// Dove leggere e scrivere i dati dell'utente: l'archivio personale, o
    /// il database dell'atlante se l'archivio non si è potuto aprire.
    var userData: AnatomyDB? { userStore ?? db }
    @ObservationIgnored public internal(set) var pack: MeshPack?
    @ObservationIgnored public internal(set) var scene: AnatomyScene?
    @ObservationIgnored public internal(set) var renderer: AnatomyRenderer?
    @ObservationIgnored public weak var metalView: AnatomyMetalView?

    // MARK: Stato visivo rispecchiato per SwiftUI

    public internal(set) var visibleSystems: Set<AnatomySystem> = AnatomySystem.defaultVisible {
        // Occhi e gengive seguono i sistemi accesi: accendere i muscoli li fa
        // comparire, lasciare il solo scheletro li toglie. Senza questo, il
        // gruppo resterebbe fermo a com'era al caricamento.
        didSet { if oldValue != visibleSystems { applyAlwaysVisible() } }
    }
    public internal(set) var systemOpacity: [AnatomySystem: Float] = [:]
    public internal(set) var systemCounts: [AnatomySystem: Int] = [:]
    public internal(set) var explode: Float = 0
    public internal(set) var layerDepthMin: Int = 0
    public internal(set) var ghostOthers: Bool = Preferences.shared.ghostOthersOnSelect
    public internal(set) var clipEnabled = false
    public internal(set) var clipAxis: ClipPlane.Axis = .sagittal
    public internal(set) var clipOffset: Float = 0
    public internal(set) var clipFlipped = false
    public internal(set) var isolationActive = false
    public internal(set) var hiddenCount = 0
    public internal(set) var lodBias: Float = Preferences.shared.lodBias
    public internal(set) var quality: RenderQuality =
        RenderQuality(rawValue: Preferences.shared.renderQuality) ?? .standard
    public internal(set) var backgroundPalette: BackgroundPalette =
        BackgroundPalette(rawValue: Preferences.shared.backgroundPalette) ?? .neutro
    public var showStatistics = false
    public var showLabels = Preferences.shared.showLabels
    public var darkBackground = Preferences.shared.darkBackground

    // MARK: Selezione e ricerca

    public internal(set) var selection: [AnatomyStructure] = []
    public internal(set) var selectedIndices: [Int] = []
    public var hoveredLabel: String?
    /// Posizione del cursore in punti della vista: l'etichetta lo segue.
    public var hoveredPoint: CGPoint?
    public var searchText = "" {
        didSet { runSearch() }
    }
    public internal(set) var searchResults: [AnatomyDB.SearchHit] = []
    public internal(set) var bookmarks: [AnatomyDB.SearchHit] = []
    public internal(set) var savedViews: [AnatomyDB.SavedView] = []
    public var noteDraft = ""

    /// Combinazioni di sistemi di uso frequente: un clic per passare dallo
    /// strato superficiale a quello profondo o a un singolo apparato.
    /// Il preset acceso all'apertura. Coincide con `AnatomySystem.defaultVisible`:
    /// se i due divergessero, la barra indicherebbe una vista diversa da
    /// quella in scena.
    public internal(set) var activePreset: SystemPreset? = SystemPreset.opening

    public func apply(systemPreset preset: SystemPreset) {
        let config = preset.configuration
        let available = config.visible.filter { (systemCounts[$0] ?? 0) > 0 }
        visibleSystems = available.isEmpty ? config.visible : available
        systemOpacity = config.faded
        scene?.visibleSystems = visibleSystems
        scene?.systemOpacity = config.faded
        activePreset = preset
        redraw()
    }

    /// Albero di navigazione: PART-OF (anatomico) oppure IS-A (per tipo).
    public enum TreeKind: String, CaseIterable, Sendable {
        case partOf, isA
        public var italianName: String {
            switch self {
            case .partOf: return "Anatomico"
            case .isA:    return "Per tipo"
            }
        }
    }
    public var treeKind: TreeKind = .partOf
    public internal(set) var treeRoots: [TaxonomyNode] = []

    // MARK: Misurazione

    public var measureMode = false
    public internal(set) var measurePoints: [SIMD3<Float>] = []
    public var measureDistanceMM: Float? {
        guard measurePoints.count == 2 else { return nil }
        return simd_distance(measurePoints[0], measurePoints[1])
    }

    public internal(set) var stats = RenderStats()
    public internal(set) var lastMessage: String?

    /// Struttura da selezionare subito dopo il caricamento: usata dalla
    /// modalità di verifica dell'interfaccia.
    @ObservationIgnored public static var selectOnLaunch: String?
    /// Distretto su cui aprire, per le verifiche e le immagini delle tavole.
    @ObservationIgnored public static var districtOnLaunch: String?
    /// Riferimento all'ultimo modello creato: usato dalla verifica
    /// dell'interfaccia per leggere lo stato del renderer nella finestra reale.
    @ObservationIgnored public internal(set) static weak var current: AppModel?

    public init() {
        installedDatasets = DatasetManifest.installed()
        AppModel.current = self
    }

    // MARK: Telecamera e distretti (stato: le estensioni non possono averne)

    /// Frazione dello schermo coperta in basso da un pannello: su iPhone la
    /// scheda anatomica ne occupa metà. Centrare inquadra la parte scoperta,
    /// altrimenti la struttura finirebbe dietro il pannello.
    @ObservationIgnored public var obscuredBottom: Float = 0

    /// Distretti di ogni mesh, il principale per primo; vuoto se non ne ha.
    @ObservationIgnored var meshDistricts: [[DistrictMap.Entry]] = []
    /// Vero quando per il dataset esiste la mappa dei distretti.
    public internal(set) var hasDistricts = false
    /// Distretto isolato in questo momento; nil è il corpo intero.
    public internal(set) var district: DistrictChoice?

    // MARK: Stato usato dalle estensioni (AppModel+*.swift)

    public internal(set) var alwaysVisibleCount = 0

    public var showEyesAndTeeth = Preferences.shared.showEyesAndTeeth {
        didSet { applyAlwaysVisible() }
    }

    var dentitionIndices: [Int] = []

    var softTissueDetailIndices: [Int] = []

    var nasalCartilageIndices: [Int] = []

    /// Vero quando la telecamera è già stata posizionata deliberatamente —
    /// dall'ultima vista salvata o dalla struttura su cui si è aperta l'app.
    /// Serve al visualizzatore per non reinquadrare tutto sopra di essa.
    @ObservationIgnored var cameraIsPlaced = false

    /// Vista di cui mostrare il significato, mentre se ne tiene premuto il pulsante.
    public internal(set) var viewHint: OrbitCamera.Preset?

    @ObservationIgnored var viewHintTask: Task<Void, Never>?

    /// Immagine esportata in attesa di essere condivisa (iPhone e iPad).
    public var exportedImageURL: URL?

    // MARK: Riferimenti di contesto delle viste isolate

    /// Mostra, attorno a una struttura isolata, le ossa vicine come un velo
    /// che si dissolve con la distanza.
    public var contextReferences = !Preferences.shared.contextReferencesOff {
        didSet {
            Preferences.shared.contextReferencesOff = !contextReferences
            scene?.contextEnabled = contextReferences
            redraw()
        }
    }
    /// Opacità dei riferimenti accanto alla struttura (0.1…0.9).
    public var contextOpacity: Float = Preferences.shared.contextOpacity > 0 ? Preferences.shared.contextOpacity : 0.38 {
        didSet {
            Preferences.shared.contextOpacity = contextOpacity
            scene?.contextOpacity = contextOpacity
            redraw()
        }
    }

    // MARK: Biomeccanica

    public enum Mode: String, CaseIterable, Identifiable, Sendable {
        case atlas, biomechanics
        public var id: String { rawValue }
        public var italianName: String { self == .atlas ? "Atlante" : "Biomeccanica" }
    }
    /// Sezione attiva. Cambiarla passa da `setMode`.
    public internal(set) var mode: Mode = .atlas
    /// Movimento mostrato nella sezione Biomeccanica.
    public internal(set) var movement: Movement?
    /// Muscoli del movimento trovati nell'atlante, con ciò che il modello non rende.
    public internal(set) var movementDiagnostics: [String] = []
    public internal(set) var motionPlaying = false
    /// Velocità di riproduzione: 1, 0.5, 0.25.
    public internal(set) var motionRate: Double = 1
    public internal(set) var motionLoops = true
    /// Fase del ciclo (0…1) pubblicata per il cursore, a bassa frequenza.
    public internal(set) var motionPhase: Double = 0
    public var motionOptions = MotionPlayer.Options() {
        didSet { if motionOptions != oldValue { applyMotionOptions() } }
    }
    /// Movimenti ancora in preparazione (0 = tutti pronti).
    public internal(set) var movementsPending = 0
    @ObservationIgnored var motionPlayer: MotionPlayer?
    @ObservationIgnored var cameraBeforeBiomechanics: OrbitCamera?
    @ObservationIgnored var lastPhasePublish: Double = 0
    @ObservationIgnored var lastAppliedPhase: Double = -1
}
