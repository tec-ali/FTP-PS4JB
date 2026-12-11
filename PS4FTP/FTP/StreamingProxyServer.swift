import Foundation
import Network
import UIKit

/// Kleiner HTTP-Server im lokalen Netz, der Downloads für die PS4 durchreicht.
///
/// Der Remote Package Installer der PS4 kommt mit HTTPS, langen Adressen oder
/// Links mit Anmeldung oft nicht klar. Dann bekommt die PS4 stattdessen einen
/// kurzen `http://<iPhone-IP>:<Port>/dl/<id>/<datei>.pkg`-Link. Das iPhone holt die
/// Daten (inkl. Range-Anfragen) aus dem Internet und streamt sie direkt weiter –
/// ohne sie zu speichern.
final class StreamingProxyServer {
    static let shared = StreamingProxyServer()

    private let queue = DispatchQueue(label: "ps4ftp.proxy")
    private let lock = NSLock()
    private var listener: NWListener?
    private var routes: [String: URLRequest] = [:]
    private var activeConnections = 0
    private var port: UInt16 = 0

    private static let preferredPort: UInt16 = 12850

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 60 * 60 * 24
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    enum ProxyError: LocalizedError {
        case noWiFiAddress
        case listenerFailed(String)

        var errorDescription: String? {
            switch self {
            case .noWiFiAddress:
                return tr("Keine WLAN-Adresse gefunden. Ist das iPhone mit demselben WLAN wie die PS4 verbunden?")
            case .listenerFailed(let msg):
                return tr("Der Durchleit-Server konnte nicht gestartet werden: %@", msg)
            }
        }
    }

    // MARK: Öffentliche API

    /// Registriert einen Download und liefert die lokale Adresse für die PS4.
    func register(_ request: URLRequest, fileName: String) async throws -> URL {
        guard let ip = Self.wifiIPv4Address() else { throw ProxyError.noWiFiAddress }
        let port = try await startIfNeeded()

        let token = String(UUID().uuidString.prefix(8)).lowercased()
        lock.lock()
        routes[token] = request
        lock.unlock()

        var safeName = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "file.pkg"
        safeName = safeName.replacingOccurrences(of: "/", with: "_")
        guard let url = URL(string: "http://\(ip):\(port)/dl/\(token)/\(safeName)") else {
            throw URLError(.badURL)
        }
        return url
    }

    // MARK: Server

    private func startIfNeeded() async throws -> UInt16 {
        lock.lock()
        if listener != nil, port != 0 {
            let p = port
            lock.unlock()
            return p
        }
        lock.unlock()

        let listener: NWListener
        do {
            if let fixed = NWEndpoint.Port(rawValue: Self.preferredPort) {
                listener = try NWListener(using: .tcp, on: fixed)
            } else {
                listener = try NWListener(using: .tcp)
            }
        } catch {
            listener = try NWListener(using: .tcp)
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }

        let port: UInt16 = try await withCheckedThrowingContinuation { cont in
            let once = RunOnce()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    once.run { cont.resume(returning: listener.port?.rawValue ?? Self.preferredPort) }
                case .failed(let error):
                    once.run { cont.resume(throwing: ProxyError.listenerFailed(error.localizedDescription)) }
                    self?.reset()
                case .cancelled:
                    once.run { cont.resume(throwing: ProxyError.listenerFailed("cancelled")) }
                    self?.reset()
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }

        lock.lock()
        self.listener = listener
        self.port = port
        lock.unlock()
        return port
    }

    private func reset() {
        lock.lock()
        listener = nil
        port = 0
        lock.unlock()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        changeActive(by: 1)
        Task {
            await self.serve(connection)
            connection.cancel()
            self.changeActive(by: -1)
        }
    }

    private func changeActive(by delta: Int) {
        lock.lock()
        activeConnections += delta
        let active = activeConnections > 0
        lock.unlock()
        DispatchQueue.main.async {
            // Bildschirm anlassen, solange die PS4 lädt
            UIApplication.shared.isIdleTimerDisabled = active
        }
    }

    // MARK: HTTP

    private func serve(_ connection: NWConnection) async {
        let tcp = TCPConnection(existing: connection)
        guard let head = await readRequestHead(tcp) else { return }

        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else {
            await sendStatus(tcp, 400, "Bad Request")
            return
        }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        // /dl/<token>/<name>
        let comps = path.split(separator: "/")
        guard comps.count >= 2, comps[0] == "dl" else {
            await sendStatus(tcp, 404, "Not Found")
            return
        }
        lock.lock()
        let stored = routes[String(comps[1])]
        lock.unlock()
        guard var upstream = stored else {
            await sendStatus(tcp, 404, "Not Found")
            return
        }

        upstream.httpMethod = method == "HEAD" ? "HEAD" : "GET"
        upstream.httpBody = nil
        upstream.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let range = headers["range"] {
            upstream.setValue(range, forHTTPHeaderField: "Range")
        } else {
            upstream.setValue(nil, forHTTPHeaderField: "Range")
        }

        do {
            let (bytes, response) = try await session.bytes(for: upstream)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else {
                await sendStatus(tcp, 502, "Bad Gateway")
                return
            }

            let reason = http.statusCode == 206 ? "Partial Content" : (http.statusCode == 200 ? "OK" : "Status")
            var out = "HTTP/1.1 \(http.statusCode) \(reason)\r\n"
            out += "Content-Type: application/octet-stream\r\n"
            out += "Accept-Ranges: bytes\r\n"
            if let length = http.value(forHTTPHeaderField: "Content-Length") {
                out += "Content-Length: \(length)\r\n"
            } else if response.expectedContentLength >= 0 {
                out += "Content-Length: \(response.expectedContentLength)\r\n"
            }
            if let contentRange = http.value(forHTTPHeaderField: "Content-Range") {
                out += "Content-Range: \(contentRange)\r\n"
            }
            out += "Connection: close\r\n\r\n"
            try await tcp.send(Data(out.utf8))

            guard method != "HEAD" else { return }

            var iterator = bytes.makeAsyncIterator()
            var buffer = [UInt8]()
            let chunk = 256 * 1024
            buffer.reserveCapacity(chunk)
            while let byte = try await iterator.next() {
                buffer.append(byte)
                if buffer.count >= chunk {
                    try await tcp.send(Data(buffer))
                    buffer.removeAll(keepingCapacity: true)
                }
            }
            if !buffer.isEmpty {
                try await tcp.send(Data(buffer))
            }
            try? await tcp.sendEOF()
        } catch {
            // Verbindung von der PS4 oder vom Server abgebrochen – nichts weiter zu tun
        }
    }

    private func readRequestHead(_ tcp: TCPConnection) async -> String? {
        var data = Data()
        let terminator = Data("\r\n\r\n".utf8)
        while data.range(of: terminator) == nil {
            guard data.count < 32 * 1024,
                  let chunk = try? await tcp.receive(maxLength: 8192, timeout: 30)
            else { return nil }
            data.append(chunk)
        }
        guard let range = data.range(of: terminator) else { return nil }
        return String(decoding: data[data.startIndex..<range.lowerBound], as: UTF8.self)
    }

    private func sendStatus(_ tcp: TCPConnection, _ code: Int, _ text: String) async {
        let out = "HTTP/1.1 \(code) \(text)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        try? await tcp.send(Data(out.utf8))
        try? await tcp.sendEOF()
    }

    // MARK: WLAN-Adresse

    static func wifiIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = pointer {
            defer { pointer = ifa.pointee.ifa_next }
            guard let addr = ifa.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.pointee.ifa_name)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if name == "en0" { return ip }
            if fallback == nil, name.hasPrefix("en"), !ip.hasPrefix("169.254") { fallback = ip }
        }
        return fallback
    }
}
