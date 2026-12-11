import Foundation
import Network

/// Führt einen Block genau einmal aus (threadsicher). Wird benötigt, damit
/// Continuations nicht mehrfach fortgesetzt werden.
final class RunOnce {
    private var done = false
    private let lock = NSLock()

    func run(_ block: () -> Void) {
        lock.lock()
        if done {
            lock.unlock()
            return
        }
        done = true
        lock.unlock()
        block()
    }
}

/// Merkt sich den letzten Fehler aus dem Zustand `.waiting`.
final class ErrorBox {
    var error: NWError?
}

/// Dünner async/await-Wrapper um `NWConnection` (TCP).
final class TCPConnection {
    let connection: NWConnection
    private let queue: DispatchQueue
    private let hostName: String
    private let portNumber: UInt16
    /// Gegenseite hat die Verbindung geschlossen – weitere Lesevorgänge liefern `nil`.
    private var reachedEOF = false

    init(host: String, port: UInt16) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        let params = NWParameters(tls: nil, tcp: tcp)
        connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port) ?? 21,
            using: params
        )
        queue = DispatchQueue(label: "ps4ftp.tcp.\(host).\(port)")
        hostName = host
        portNumber = port
    }

    /// Umhüllt eine bereits angenommene Verbindung (z. B. vom NWListener).
    init(existing connection: NWConnection) {
        self.connection = connection
        queue = DispatchQueue(label: "ps4ftp.tcp.incoming")
        hostName = "\(connection.endpoint)"
        portNumber = 0
    }

    /// Baut die Verbindung auf und wartet, bis sie bereit ist.
    func start(timeout: TimeInterval = 10) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = RunOnce()
            let lastWaiting = ErrorBox()
            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    once.run { cont.resume() }
                case .failed(let error):
                    once.run { cont.resume(throwing: self.describe(error)) }
                    self.connection.cancel()
                case .waiting(let error):
                    // Lokales Netzwerk verweigert oder Port geschlossen -> sofort melden
                    if self.connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                        once.run { cont.resume(throwing: FTPError.localNetworkDenied) }
                        self.connection.cancel()
                    } else if case .posix(let code) = error, code == .ECONNREFUSED {
                        once.run { cont.resume(throwing: self.describe(error)) }
                        self.connection.cancel()
                    } else {
                        // z. B. während der Abfrage "Lokales Netzwerk" -> auf Timeout warten
                        lastWaiting.error = error
                    }
                case .cancelled:
                    once.run { cont.resume(throwing: FTPError.disconnected) }
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                once.run {
                    if let self, let error = lastWaiting.error {
                        cont.resume(throwing: self.describe(error))
                    } else {
                        cont.resume(throwing: FTPError.timeout)
                    }
                    self?.connection.cancel()
                }
            }
        }
    }

    private func describe(_ error: NWError) -> FTPError {
        if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
            return .localNetworkDenied
        }
        if case .posix(let code) = error {
            switch code {
            case .ECONNREFUSED:
                return .connectionRefused(port: portNumber)
            case .EHOSTUNREACH, .EHOSTDOWN, .ENETUNREACH, .ETIMEDOUT:
                return .hostUnreachable(host: hostName)
            default:
                break
            }
        }
        return .connectionFailed(error.localizedDescription)
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    cont.resume(throwing: FTPError.connectionFailed(error.localizedDescription))
                } else {
                    cont.resume()
                }
            })
        }
    }

    /// Schließt die Schreibseite (TCP FIN) – signalisiert dem Server das Dateiende.
    func sendEOF() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { error in
                if let error {
                    cont.resume(throwing: FTPError.connectionFailed(error.localizedDescription))
                } else {
                    cont.resume()
                }
            })
        }
    }

    /// Liest Daten. Gibt `nil` zurück, wenn die Gegenseite die Verbindung geschlossen hat.
    func receive(maxLength: Int = 256 * 1024, timeout: TimeInterval? = 30) async throws -> Data? {
        if reachedEOF { return nil }
        while true {
            let (result, complete): (Data?, Bool) = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(Data?, Bool), Error>) in
                let once = RunOnce()
                var timer: DispatchWorkItem?
                if let timeout {
                    let item = DispatchWorkItem { [weak self] in
                        once.run { cont.resume(throwing: FTPError.timeout) }
                        self?.connection.cancel()
                    }
                    timer = item
                    queue.asyncAfter(deadline: .now() + timeout, execute: item)
                }
                connection.receive(minimumIncompleteLength: 1, maximumLength: maxLength) { data, _, isComplete, error in
                    timer?.cancel()
                    once.run {
                        if let data, !data.isEmpty {
                            cont.resume(returning: (data, isComplete))
                        } else if isComplete {
                            cont.resume(returning: (nil, true))
                        } else if let error {
                            // Die PS4 schließt Datenverbindungen nach dem Senden. iOS meldet das
                            // teils als ENODATA (96) oder ECONNRESET statt als normales Ende.
                            if case .posix(let code) = error, code == .ENODATA || code == .ECONNRESET {
                                cont.resume(returning: (nil, true))
                            } else {
                                cont.resume(throwing: FTPError.connectionFailed(error.localizedDescription))
                            }
                        } else {
                            cont.resume(returning: (Data(), false))
                        }
                    }
                }
            }
            if complete { reachedEOF = true }
            if let result, !result.isEmpty { return result }
            if complete { return nil }
        }
    }

    func cancel() {
        connection.cancel()
    }
}
