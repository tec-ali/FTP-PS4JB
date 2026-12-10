import Foundation

/// Hält die FTP-Sitzung für das Durchsuchen der PS4 (Dateien-Tab, Ordnerauswahl).
@MainActor
final class FTPBrowserModel: ObservableObject {
    private let settings: AppSettings
    private var session: FTPSession?

    /// Wird erhöht, wenn sich Inhalte geändert haben (z. B. nach Upload) – Listen laden neu.
    @Published var refreshToken = 0

    init(settings: AppSettings) {
        self.settings = settings
    }

    private func currentSession() -> FTPSession {
        let config = settings.ftpConfig
        if let session, session.config == config {
            return session
        }
        if let old = session {
            Task { await old.disconnect() }
        }
        let new = FTPSession(config: config)
        session = new
        return new
    }

    func reset() {
        if let old = session {
            Task { await old.disconnect() }
        }
        session = nil
    }

    func testConnection() async throws -> Int {
        reset()
        let items = try await currentSession().list("/")
        return items.count
    }

    func list(_ path: String) async throws -> [FTPItem] {
        try await currentSession().list(path)
    }

    func delete(_ item: FTPItem) async throws {
        try await currentSession().delete(item)
        refreshToken += 1
    }

    func makeDirectory(in parent: String, name: String) async throws -> String {
        let path = FTPPath.join(parent, name)
        try await currentSession().makeDirectory(path)
        refreshToken += 1
        return path
    }

    func rename(_ item: FTPItem, to newName: String) async throws {
        let target = FTPPath.join(FTPPath.parent(of: item.path), newName)
        try await currentSession().rename(from: item.path, to: target)
        refreshToken += 1
    }
}
