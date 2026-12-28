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

// Catalogo, download e importazione degli atlanti.
extension AppModel {
    // MARK: - Atlante scaricabile

    /// Interroga il catalogo pubblicato. Senza rete l'app resta usabile: si può
    /// sempre importare un dataset da file.
    public func refreshCatalog() {
        guard !isLoadingCatalog else { return }
        isLoadingCatalog = true
        catalogError = nil
        Task { @MainActor [weak self] in
            do {
                let c = try await DatasetCatalog.load()
                self?.catalog = c
                self?.noteAvailableUpdate(c)
                self?.noteDatasetUpdate(c)
            } catch {
                self?.catalogError = error.localizedDescription
            }
            self?.isLoadingCatalog = false
        }
    }

    func noteAvailableUpdate(_ c: DatasetCatalog) {
        guard let release = c.macApp else { return }
        let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
        availableUpdate = DatasetCatalog.isNewer(release.version, than: current) ? release : nil
    }

    /// Un atlante installato prima che l'app ne registrasse l'impronta conta
    /// come da aggiornare: è per forza anteriore all'archivio che la registra.
    func noteDatasetUpdate(_ c: DatasetCatalog) {
        let id = Preferences.shared.lastDatasetID
        guard !id.isEmpty, let entry = c.datasets.first(where: { $0.id == id }) else { datasetUpdate = nil; return }
        let installed = DatasetArchive.installedSHA256(of: AppPaths.datasetDirectory(id))
        datasetUpdate = installed?.lowercased() == entry.sha256.lowercased() ? nil : entry
    }

    /// Scarica l'atlante aggiornato mentre quello attuale resta aperto; alla
    /// fine si riapre, con segnalibri, note e viste salvate trasferiti.
    public func installDatasetUpdate() {
        guard let entry = datasetUpdate else { return }
        downloadDataset(entry)
    }

    /// Scarica e installa un dataset del catalogo, poi lo apre.
    public func downloadDataset(_ entry: DatasetCatalog.Entry) {
        guard download == nil else { return }
        downloadStage = .preparing
        let task = DatasetDownload(entry: entry) { [weak self] stage in
            DispatchQueue.main.async {
                guard let self else { return }
                self.downloadStage = stage
                switch stage {
                case .done:
                    self.download = nil
                    self.downloadStage = nil
                    self.datasetUpdate = nil
                    self.installedDatasets = DatasetManifest.installed()
                    self.load(dataset: entry.id)
                case .failed:
                    self.download = nil
                default:
                    break
                }
            }
        }
        download = task
        task.start()
    }

    public func cancelDownload() {
        download?.cancel()
        download = nil
        downloadStage = nil
    }

    // MARK: - Importazione

    /// Importa BodyParts3D da una cartella scelta dall'utente (metadati + OBJ).
    public func importBodyParts3D(from directory: URL) {
        phase = .importing(0, "Avvio importazione…")
        let metadata = Self.findMetadataDirectory(in: directory) ?? directory
        let objDir = Self.findOBJDirectory(in: directory) ?? directory
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let options = BodyParts3DImporter.Options(metadataDir: metadata, objDir: objDir)
            do {
                let result = try BodyParts3DImporter(options: options).run { p in
                    DispatchQueue.main.async { self?.phase = .importing(p.fraction, p.message) }
                }
                DispatchQueue.main.async {
                    self?.installedDatasets = DatasetManifest.installed()
                    self?.load(dataset: result.manifest.id)
                }
            } catch {
                DispatchQueue.main.async { self?.phase = .failed(error.localizedDescription) }
            }
        }
    }

    public func importGeneric(from input: URL, name: String, license: String, attribution: String, source: String) {
        phase = .importing(0, "Avvio importazione…")
        let id = name.lowercased().replacingOccurrences(of: " ", with: "-")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let options = GenericDatasetImporter.Options(input: input, datasetID: id, displayName: name,
                                                         license: license, attribution: attribution,
                                                         sourceURL: source)
            do {
                let result = try GenericDatasetImporter(options: options).run { p in
                    DispatchQueue.main.async { self?.phase = .importing(p.fraction, p.message) }
                }
                DispatchQueue.main.async {
                    self?.installedDatasets = DatasetManifest.installed()
                    self?.load(dataset: result.manifest.id)
                }
            } catch {
                DispatchQueue.main.async { self?.phase = .failed(error.localizedDescription) }
            }
        }
    }

    static func findMetadataDirectory(in root: URL) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: root.appendingPathComponent("isa_parts_list_e.txt").path) { return root }
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
        for case let u as URL in e where u.lastPathComponent == "isa_parts_list_e.txt" {
            return u.deletingLastPathComponent()
        }
        return nil
    }

    static func findOBJDirectory(in root: URL) -> URL? {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
        for case let u as URL in e where u.pathExtension.lowercased() == "obj" {
            return u.deletingLastPathComponent()
        }
        return nil
    }
}
