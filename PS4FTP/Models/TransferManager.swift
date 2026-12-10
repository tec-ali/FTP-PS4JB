import Foundation
import UIKit

@MainActor
final class TransferItem: ObservableObject, Identifiable {
    enum Kind {
        case localFile(URL, deleteAfter: Bool)
        case web(URLRequest)
    }

    enum State: Equatable {
        case waiting
        case running
        case finished
        case failed(String)
        case cancelled

        var isActive: Bool { self == .waiting || self == .running }
    }

    let id = UUID()
    let kind: Kind
    let folder: String
    @Published var fileName: String
    @Published var state: State = .waiting
    @Published var totalBytes: Int64?
    @Published var transferredBytes: Int64 = 0
    @Published var bytesPerSecond: Double = 0

    var task: Task<Void, Never>?
    private var lastSampleTime = Date()
    private var lastSampleBytes: Int64 = 0

    init(kind: Kind, fileName: String, folder: String, totalBytes: Int64? = nil) {
        self.kind = kind
        self.fileName = fileName
        self.folder = folder
        self.totalBytes = totalBytes
    }

    var remotePath: String { FTPPath.join(folder, fileName) }

    var fraction: Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        return min(1, Double(transferredBytes) / Double(totalBytes))
    }

    var isWeb: Bool {
        if case .web = kind { return true }
        return false
    }

    func update(bytes: Int64) {
        transferredBytes = bytes
        let now = Date()
        let dt = now.timeIntervalSince(lastSampleTime)
        if dt >= 0.7 {
            bytesPerSecond = Double(bytes - lastSampleBytes) / dt
            lastSampleTime = now
            lastSampleBytes = bytes
        }
    }

    func resetSpeed() {
        lastSampleTime = Date()
        lastSampleBytes = transferredBytes
        bytesPerSecond = 0
    }
}

/// Verwaltet die Warteschlange der Übertragungen zur PS4 (immer eine nach der anderen).
@MainActor
final class TransferManager: ObservableObject {
    @Published private(set) var items: [TransferItem] = []
    /// Wird nach jeder erfolgreichen Übertragung erhöht (Dateilisten laden dann neu).
    @Published private(set) var completedCount = 0

    private let settings: AppSettings
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    init(settings: AppSettings) {
        self.settings = settings
    }

    var activeCount: Int { items.filter { $0.state.isActive }.count }

    // MARK: Aufträge anlegen

    func uploadLocalFiles(_ urls: [URL], to folder: String, deleteAfter: Bool = false) {
        for url in urls {
            let item = TransferItem(kind: .localFile(url, deleteAfter: deleteAfter),
                                    fileName: url.lastPathComponent,
                                    folder: folder)
            items.insert(item, at: 0)
        }
        settings.rememberFolder(folder)
        startNextIfIdle()
    }

    func downloadToPS4(request: URLRequest, fileName: String, folder: String, expectedSize: Int64?) {
        let item = TransferItem(kind: .web(request), fileName: fileName, folder: folder, totalBytes: expectedSize)
        items.insert(item, at: 0)
        settings.rememberFolder(folder)
        startNextIfIdle()
    }

    // MARK: Steuerung

    func cancel(_ item: TransferItem) {
        switch item.state {
        case .waiting:
            item.state = .cancelled
        case .running:
            item.task?.cancel()
        default:
            break
        }
    }

    func retry(_ item: TransferItem) {
        guard !item.state.isActive else { return }
        let copy = TransferItem(kind: item.kind, fileName: item.fileName, folder: item.folder, totalBytes: item.totalBytes)
        items.removeAll { $0.id == item.id }
        items.insert(copy, at: 0)
        startNextIfIdle()
    }

    func remove(_ item: TransferItem) {
        guard !item.state.isActive else { return }
        items.removeAll { $0.id == item.id }
    }

    func clearFinished() {
        items.removeAll { !$0.state.isActive }
    }

    // MARK: Ablauf

    private func startNextIfIdle() {
        guard !items.contains(where: { $0.state == .running }) else { return }
        // Älteste wartende Übertragung zuerst
        guard let next = items.last(where: { $0.state == .waiting }) else {
            UIApplication.shared.isIdleTimerDisabled = false
            endBackgroundTask()
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        beginBackgroundTask()
        run(next)
    }

    private func run(_ item: TransferItem) {
        item.state = .running
        item.transferredBytes = 0
        item.resetSpeed()
        let config = settings.ftpConfig

        item.task = Task { [weak self] in
            var source: ChunkSource?
            let session = FTPSession(config: config)
            do {
                switch item.kind {
                case .localFile(let url, _):
                    let file = try FileChunkSource(url: url)
                    item.totalBytes = file.totalBytes
                    source = file
                case .web(let request):
                    let http = try await HTTPChunkSource.open(request)
                    if let total = http.totalBytes { item.totalBytes = total }
                    source = http
                }
                try Task.checkCancellation()
                try await session.connect()
                try await session.upload(from: source!, to: item.remotePath) { bytes in
                    Task { @MainActor in item.update(bytes: bytes) }
                }
                source?.close()
                await session.disconnect()
                item.state = .finished
                self?.completedCount += 1
                if case .localFile(let url, true) = item.kind {
                    try? FileManager.default.removeItem(at: url)
                }
            } catch {
                source?.close()
                let wasCancelled = Task.isCancelled || error is CancellationError
                if wasCancelled {
                    item.state = .cancelled
                    // Unvollständige Datei auf der PS4 entfernen
                    let cleanup = FTPSession(config: config)
                    try? await cleanup.deleteFile(item.remotePath)
                    await cleanup.disconnect()
                } else {
                    item.state = .failed(error.localizedDescription)
                }
                await session.disconnect()
            }
            item.bytesPerSecond = 0
            self?.startNextIfIdle()
        }
    }

    // MARK: Hintergrund

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "PS4-Übertragung") { [weak self] in
            Task { @MainActor in self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

enum Format {
    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond > 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }
}
