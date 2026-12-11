import Foundation

// MARK: - Typen

struct FTPConfig: Equatable {
    var host: String
    var port: UInt16
    var username: String
    var password: String
}

enum FTPError: LocalizedError {
    case connectionFailed(String)
    case timeout
    case localNetworkDenied
    case connectionRefused(port: UInt16)
    case hostUnreachable(host: String)
    case disconnected
    case loginFailed(String)
    case unexpectedReply(command: String, code: Int, message: String)
    case invalidReply(String)
    case invalidPassiveReply(String)

    var errorDescription: String? {
        switch self {
        case .connectionFailed(let msg):
            return tr("Verbindung fehlgeschlagen: %@", msg)
        case .timeout:
            return tr("Zeitüberschreitung – keine Antwort von der PS4. Prüfe: lokales Netzwerk für PS4 FTP erlaubt (iPhone-Einstellungen → Datenschutz & Sicherheit → Lokales Netzwerk), PS4 an (nicht Ruhemodus), FTP-Server in GoldHEN aktiv, IP und Port richtig.")
        case .localNetworkDenied:
            return tr("Kein Zugriff aufs lokale Netzwerk. Erlaube ihn unter iPhone-Einstellungen → Datenschutz & Sicherheit → Lokales Netzwerk → PS4 FTP und versuche es erneut.")
        case .connectionRefused(let port):
            return tr("Die PS4 ist erreichbar, aber auf Port %@ läuft kein FTP-Server. Starte den FTP-Server (GoldHEN → Einstellungen → Server → FTP) oder prüfe den Port.", String(port))
        case .hostUnreachable(let host):
            return tr("Die PS4 (%@) ist im Netzwerk nicht erreichbar. Ist sie eingeschaltet (nicht im Ruhemodus), im selben WLAN und stimmt die IP?", host)
        case .disconnected:
            return tr("Die Verbindung wurde getrennt.")
        case .loginFailed(let msg):
            return tr("Anmeldung fehlgeschlagen: %@", msg)
        case .unexpectedReply(let command, let code, let message):
            return tr("Server-Antwort auf %@: %@", command, "\(code) \(message)")
        case .invalidReply(let line):
            return tr("Ungültige Server-Antwort: %@", line)
        case .invalidPassiveReply(let line):
            return tr("Passiv-Modus nicht möglich: %@", line)
        }
    }

    /// Fehler, bei denen die Steuerverbindung nicht mehr benutzbar ist.
    var breaksConnection: Bool {
        if case .unexpectedReply = self { return false }
        return true
    }
}

struct FTPReply {
    let code: Int
    let message: String
    var isSuccess: Bool { (200..<300).contains(code) }
    var isPreliminary: Bool { (100..<200).contains(code) }
}

struct FTPItem: Identifiable, Hashable {
    var id: String { path }
    let name: String
    let path: String
    let isDirectory: Bool
    let isLink: Bool
    let size: Int64
    let date: String
}

/// Liefert Datenblöcke für einen Upload (lokale Datei, HTTP-Stream, …).
protocol ChunkSource: AnyObject {
    func next() async throws -> Data?
    func close()
}

// MARK: - Pfad-Helfer

enum FTPPath {
    static func join(_ dir: String, _ name: String) -> String {
        if dir.hasSuffix("/") { return dir + name }
        return dir + "/" + name
    }

    static func parent(of path: String) -> String {
        guard path != "/" else { return "/" }
        var trimmed = path
        while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let idx = trimmed.lastIndex(of: "/") else { return "/" }
        let parent = String(trimmed[..<idx])
        return parent.isEmpty ? "/" : parent
    }

    static func name(of path: String) -> String {
        let comps = path.split(separator: "/")
        return comps.last.map(String.init) ?? "/"
    }
}

// MARK: - FTP-Sitzung

/// Eine FTP-Sitzung (eine Steuerverbindung). Alle Befehle werden serialisiert.
actor FTPSession {
    let config: FTPConfig

    private var control: TCPConnection?
    private var buffer = Data()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(config: FTPConfig) {
        self.config = config
    }

    // MARK: Öffentliche API

    func connect() async throws {
        await lock(); defer { unlock() }
        try await ensureConnected()
    }

    func disconnect() async {
        await lock(); defer { unlock() }
        if control != nil {
            _ = try? await sendCommand("QUIT", timeout: 3)
        }
        closeControl()
    }

    func list(_ path: String) async throws -> [FTPItem] {
        try await withConnection(retry: true) {
            try await self.listUnlocked(path)
        }
    }

    func makeDirectory(_ path: String) async throws {
        try await withConnection(retry: false) {
            try await self.expectSuccess("MKD \(path)")
        }
    }

    func deleteFile(_ path: String) async throws {
        try await withConnection(retry: false) {
            try await self.expectSuccess("DELE \(path)")
        }
    }

    func deleteDirectory(_ path: String) async throws {
        try await withConnection(retry: false) {
            try await self.deleteDirectoryUnlocked(path)
        }
    }

    func delete(_ item: FTPItem) async throws {
        if item.isDirectory && !item.isLink {
            try await deleteDirectory(item.path)
        } else {
            try await deleteFile(item.path)
        }
    }

    func rename(from: String, to: String) async throws {
        try await withConnection(retry: false) {
            let r = try await self.sendCommand("RNFR \(from)")
            guard r.code == 350 else {
                throw FTPError.unexpectedReply(command: "RNFR", code: r.code, message: r.message)
            }
            try await self.expectSuccess("RNTO \(to)")
        }
    }

    /// Lädt die Daten der Quelle als Datei `remotePath` auf den Server (STOR).
    func upload(from source: ChunkSource,
                to remotePath: String,
                progress: @escaping @Sendable (Int64) -> Void) async throws {
        try await withConnection(retry: false) {
            try await self.uploadUnlocked(from: source, to: remotePath, progress: progress)
        }
    }

    // MARK: Sperre (Actors sind reentrant – Befehle dürfen sich nicht überlappen)

    private func lock() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func unlock() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    private func withConnection<T>(retry: Bool, _ body: () async throws -> T) async throws -> T {
        await lock(); defer { unlock() }
        do {
            try await ensureConnected()
            return try await body()
        } catch let error as FTPError where error.breaksConnection {
            closeControl()
            guard retry, !Task.isCancelled else { throw error }
            // Die PS4-FTP-Server trennen inaktive Verbindungen gern – einmal neu verbinden.
            try await ensureConnected()
            return try await body()
        } catch {
            if !(error is FTPError) { closeControl() }
            throw error
        }
    }

    // MARK: Verbindung

    private func ensureConnected() async throws {
        if control != nil { return }
        let conn = TCPConnection(host: config.host, port: config.port)
        control = conn
        buffer.removeAll()
        do {
            try await conn.start()
            let greeting = try await readReply()
            guard greeting.isSuccess else {
                throw FTPError.unexpectedReply(command: tr("Begrüßung"), code: greeting.code, message: greeting.message)
            }
            let user = config.username.isEmpty ? "anonymous" : config.username
            var reply = try await sendCommand("USER \(user)")
            if reply.code == 331 || reply.code == 332 {
                reply = try await sendCommand("PASS \(config.password)")
            }
            guard reply.isSuccess else {
                throw FTPError.loginFailed("\(reply.code) \(reply.message)")
            }
            _ = try? await sendCommand("OPTS UTF8 ON")
            _ = try await sendCommand("TYPE I")
        } catch {
            closeControl()
            throw error
        }
    }

    private func closeControl() {
        control?.cancel()
        control = nil
        buffer.removeAll()
    }

    // MARK: Steuerkanal

    private func readLine(timeout: TimeInterval) async throws -> String {
        while true {
            if let idx = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer[buffer.startIndex..<idx]
                buffer.removeSubrange(buffer.startIndex...idx)
                var line = String(decoding: lineData, as: UTF8.self)
                if line.hasSuffix("\r") { line.removeLast() }
                return line
            }
            guard let control else { throw FTPError.disconnected }
            guard let chunk = try await control.receive(maxLength: 8192, timeout: timeout) else {
                throw FTPError.disconnected
            }
            buffer.append(chunk)
        }
    }

    private func readReply(timeout: TimeInterval = 30) async throws -> FTPReply {
        var first = try await readLine(timeout: timeout)
        // Leere Zeilen überspringen
        while first.trimmingCharacters(in: .whitespaces).isEmpty {
            first = try await readLine(timeout: timeout)
        }
        guard first.count >= 3, let code = Int(first.prefix(3)) else {
            throw FTPError.invalidReply(first)
        }
        let codeString = String(first.prefix(3))
        var message = first.count > 4 ? String(first.dropFirst(4)) : ""
        let isMultiline = first.count > 3 && first[first.index(first.startIndex, offsetBy: 3)] == "-"
        if isMultiline {
            while true {
                let line = try await readLine(timeout: timeout)
                if line.hasPrefix(codeString + " ") || line == codeString {
                    message += "\n" + String(line.dropFirst(4))
                    break
                }
                message += "\n" + line
            }
        }
        return FTPReply(code: code, message: message)
    }

    @discardableResult
    private func sendCommand(_ command: String, timeout: TimeInterval = 30) async throws -> FTPReply {
        guard let control else { throw FTPError.disconnected }
        try await control.send(Data((command + "\r\n").utf8))
        return try await readReply(timeout: timeout)
    }

    @discardableResult
    private func expectSuccess(_ command: String) async throws -> FTPReply {
        let reply = try await sendCommand(command)
        guard reply.isSuccess else {
            let verb = command.split(separator: " ").first.map(String.init) ?? command
            throw FTPError.unexpectedReply(command: verb, code: reply.code, message: reply.message)
        }
        return reply
    }

    // MARK: Datenkanal (Passiv-Modus)

    private func openPassiveData() async throws -> TCPConnection {
        let reply = try await sendCommand("PASV")
        guard reply.code == 227 else {
            throw FTPError.invalidPassiveReply("\(reply.code) \(reply.message)")
        }
        guard let port = Self.parsePassivePort(reply.message) else {
            throw FTPError.invalidPassiveReply(reply.message)
        }
        // Die von der PS4 gemeldete IP wird ignoriert (oft 0.0.0.0) – wir nutzen die bekannte Adresse.
        let data = TCPConnection(host: config.host, port: port)
        try await data.start()
        return data
    }

    static func parsePassivePort(_ message: String) -> UInt16? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)"#),
              let match = regex.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)),
              match.numberOfRanges == 7,
              let r5 = Range(match.range(at: 5), in: message),
              let r6 = Range(match.range(at: 6), in: message),
              let p1 = Int(message[r5]), let p2 = Int(message[r6])
        else { return nil }
        let port = p1 * 256 + p2
        guard port > 0 && port <= 65535 else { return nil }
        return UInt16(port)
    }

    // MARK: Implementierungen (Sperre bereits gehalten)

    private func listUnlocked(_ path: String) async throws -> [FTPItem] {
        try await expectSuccess("CWD \(path)")
        let data = try await openPassiveData()
        defer { data.cancel() }

        let reply = try await sendCommand("LIST")
        guard reply.isPreliminary || reply.isSuccess else {
            throw FTPError.unexpectedReply(command: "LIST", code: reply.code, message: reply.message)
        }

        var raw = Data()
        while let chunk = try await data.receive(timeout: 60) {
            raw.append(chunk)
        }

        if reply.isPreliminary {
            let done = try await readReply(timeout: 60)
            guard done.isSuccess else {
                throw FTPError.unexpectedReply(command: "LIST", code: done.code, message: done.message)
            }
        }

        let text = String(decoding: raw, as: UTF8.self)
        let items = text
            .split(whereSeparator: { $0.isNewline })
            .compactMap { Self.parseListLine(String($0), in: path) }
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// Parst eine Zeile im Unix-Format, z. B.
    /// `drwxr-xr-x 1 root root 512 Jan 01 12:00 data`
    static func parseListLine(_ line: String, in dir: String) -> FTPItem? {
        let parts = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)
        guard parts.count >= 9, let typeChar = parts[0].first else { return nil }
        guard "dl-".contains(typeChar) else { return nil }

        var name = String(parts[8].drop(while: { $0 == " " }))
        let isLink = typeChar == "l"
        if isLink, let arrow = name.range(of: " -> ") {
            name = String(name[..<arrow.lowerBound])
        }
        guard !name.isEmpty, name != ".", name != ".." else { return nil }

        return FTPItem(
            name: name,
            path: FTPPath.join(dir, name),
            isDirectory: typeChar == "d" || isLink,
            isLink: isLink,
            size: Int64(parts[4]) ?? 0,
            date: "\(parts[5]) \(parts[6]) \(parts[7])"
        )
    }

    private func deleteDirectoryUnlocked(_ path: String) async throws {
        let children = try await listUnlocked(path)
        for child in children {
            try Task.checkCancellation()
            if child.isDirectory && !child.isLink {
                try await deleteDirectoryUnlocked(child.path)
            } else {
                try await expectSuccess("DELE \(child.path)")
            }
        }
        // Aus dem Ordner herausgehen, bevor er gelöscht wird
        _ = try? await sendCommand("CWD \(FTPPath.parent(of: path))")
        try await expectSuccess("RMD \(path)")
    }

    private func uploadUnlocked(from source: ChunkSource,
                                to remotePath: String,
                                progress: @escaping @Sendable (Int64) -> Void) async throws {
        let data = try await openPassiveData()
        let control = self.control

        try await withTaskCancellationHandler {
            let reply = try await sendCommand("STOR \(remotePath)")
            guard reply.isPreliminary else {
                data.cancel()
                throw FTPError.unexpectedReply(command: "STOR", code: reply.code, message: reply.message)
            }

            var sent: Int64 = 0
            do {
                while let chunk = try await source.next() {
                    try Task.checkCancellation()
                    try await data.send(chunk)
                    sent += Int64(chunk.count)
                    progress(sent)
                }
                try await data.sendEOF()
            } catch {
                data.cancel()
                throw error
            }

            // Der Server bestätigt nach dem Schreiben mit 226
            let done = try await readReply(timeout: 300)
            data.cancel()
            guard done.isSuccess else {
                throw FTPError.unexpectedReply(command: "STOR", code: done.code, message: done.message)
            }
        } onCancel: {
            data.cancel()
            control?.cancel()
        }
    }
}
