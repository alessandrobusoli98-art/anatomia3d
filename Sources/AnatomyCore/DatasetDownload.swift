import Foundation

/// Scarica e installa un dataset dal catalogo.
///
/// Il download è ripristinabile: se la connessione cade, l'avanzamento già
/// ottenuto viene conservato e il tentativo successivo riprende da lì invece di
/// ricominciare 80 MB da capo.
public final class DatasetDownload: NSObject, @unchecked Sendable {
    public enum Stage: Sendable, Equatable {
        case preparing
        case downloading(received: Int64, total: Int64)
        case verifying
        case installing
        case done
        case failed(String)

        public var fraction: Double {
            switch self {
            case .preparing: return 0
            // Il download è la parte lunga: occupa il 90% della barra, il resto
            // resta per verifica e installazione.
            case .downloading(let received, let total):
                guard total > 0 else { return 0 }
                return min(0.90, Double(received) / Double(total) * 0.90)
            case .verifying: return 0.93
            case .installing: return 0.97
            case .done, .failed: return 1
            }
        }
    }

    private let entry: DatasetCatalog.Entry
    private let onStage: @Sendable (Stage) -> Void
    private var session: URLSession!
    private var task: URLSessionDownloadTask?
    private var resumeData: Data?
    /// Tentativi automatici dopo un'interruzione di rete.
    private var retriesLeft = 3

    public init(entry: DatasetCatalog.Entry, onStage: @escaping @Sendable (Stage) -> Void) {
        self.entry = entry
        self.onStage = onStage
        super.init()
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 60 * 60
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    public func start() {
        guard let url = entry.archiveURL else {
            onStage(.failed("Indirizzo dell'archivio non valido nel catalogo."))
            return
        }
        onStage(.preparing)
        task = session.downloadTask(with: url)
        task?.resume()
    }

    public func cancel() {
        task?.cancel()
        session.invalidateAndCancel()
    }

    private func resume(with data: Data) {
        task = session.downloadTask(withResumeData: data)
        task?.resume()
    }
}

extension DatasetDownload: URLSessionDownloadDelegate {
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                           totalBytesExpectedToWrite: Int64) {
        // Se il server non dichiara la lunghezza si usa quella del catalogo.
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : entry.archiveBytes
        onStage(.downloading(received: totalBytesWritten, total: total))
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            onStage(.failed("Il server ha risposto con stato \(http.statusCode) scaricando l'archivio."))
            return
        }
        // L'id diventa un percorso su disco: si ricontrolla anche qui, per chi
        // costruisce la voce senza passare da DatasetCatalog.load.
        guard entry.isInstallable else {
            onStage(.failed("La voce del catalogo «\(entry.id)» non è valida e non verrà installata."))
            return
        }
        // Il file temporaneo di URLSession viene rimosso al ritorno da questo
        // metodo: va spostato subito.
        let staged = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("a3dz-download-\(entry.id).\(DatasetArchive.fileExtension)")
        try? FileManager.default.removeItem(at: staged)
        do {
            try FileManager.default.moveItem(at: location, to: staged)
        } catch {
            onStage(.failed("Non è stato possibile salvare l'archivio scaricato: \(error.localizedDescription)"))
            return
        }

        AppPaths.ensureDirectories()
        let destination = AppPaths.datasetDirectory(entry.id)
        do {
            onStage(.verifying)
            try DatasetArchive.install(archive: staged, into: destination, expecting: entry.sha256)
            try? FileManager.default.removeItem(at: staged)
            onStage(.installing)
            onStage(.done)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            onStage(.failed(error.localizedDescription))
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }

        if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, retriesLeft > 0 {
            retriesLeft -= 1
            resumeData = data
            resume(with: data)
            return
        }
        onStage(.failed("Download interrotto: \(error.localizedDescription)"))
    }
}
