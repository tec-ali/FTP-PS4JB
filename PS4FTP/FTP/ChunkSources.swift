import Foundation

/// Liest eine lokale Datei (z. B. aus der Dateien-App) blockweise.
final class FileChunkSource: ChunkSource {
    private let url: URL
    private let handle: FileHandle
    private let chunkSize: Int
    private let scoped: Bool
    let totalBytes: Int64?

    init(url: URL, chunkSize: Int = 1024 * 1024) throws {
        self.url = url
        self.chunkSize = chunkSize
        scoped = url.startAccessingSecurityScopedResource()
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .totalFileSizeKey])
        if let size = values?.totalFileSize ?? values?.fileSize {
            totalBytes = Int64(size)
        } else {
            totalBytes = nil
        }
    }

    func next() async throws -> Data? {
        let data = try handle.read(upToCount: chunkSize)
        guard let data, !data.isEmpty else { return nil }
        return data
    }

    func close() {
        try? handle.close()
        if scoped { url.stopAccessingSecurityScopedResource() }
    }
}

/// Streamt eine HTTP(S)-Datei direkt weiter – sie wird nicht auf dem iPhone gespeichert.
final class HTTPChunkSource: ChunkSource {
    private var iterator: URLSession.AsyncBytes.AsyncIterator
    private let task: URLSessionDataTask
    private let chunkSize: Int
    let totalBytes: Int64?
    let suggestedFilename: String?

    private init(bytes: URLSession.AsyncBytes, response: URLResponse, chunkSize: Int) {
        iterator = bytes.makeAsyncIterator()
        task = bytes.task
        self.chunkSize = chunkSize
        totalBytes = response.expectedContentLength > 0 ? response.expectedContentLength : nil
        suggestedFilename = response.suggestedFilename
    }

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 60 * 60 * 24
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    static func open(_ request: URLRequest, chunkSize: Int = 512 * 1024) async throws -> HTTPChunkSource {
        let (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            bytes.task.cancel()
            throw URLError(.badServerResponse, userInfo: [
                NSLocalizedDescriptionKey: tr("Download fehlgeschlagen (HTTP %@).", String(http.statusCode))
            ])
        }
        return HTTPChunkSource(bytes: bytes, response: response, chunkSize: chunkSize)
    }

    func next() async throws -> Data? {
        var buffer = [UInt8]()
        buffer.reserveCapacity(chunkSize)
        while buffer.count < chunkSize, let byte = try await iterator.next() {
            buffer.append(byte)
        }
        return buffer.isEmpty ? nil : Data(buffer)
    }

    func close() {
        task.cancel()
    }
}
