import Foundation

/// Client für den "Remote Package Installer" (RPI) auf der PS4 (Standard-Port 12800).
/// Die PS4 lädt das Paket dabei selbst von der URL herunter und installiert es.
enum RemoteInstaller {
    struct Result {
        let taskId: Int?
        let title: String?
    }

    enum InstallerError: LocalizedError {
        case rejected(String)

        var errorDescription: String? {
            switch self {
            case .rejected(let msg): return tr("Die PS4 hat die Installation abgelehnt: %@", msg)
            }
        }
    }

    static func install(urls: [URL], host: String, port: Int) async throws -> Result {
        guard let endpoint = URL(string: "http://\(host):\(port)/api/install") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "type": "direct",
            "packages": urls.map(\.absoluteString)
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let status = json?["status"] as? String
        guard status == "success" else {
            let text = String(decoding: data, as: UTF8.self)
            throw InstallerError.rejected(text.isEmpty ? tr("keine Antwort") : text)
        }
        return Result(taskId: json?["task_id"] as? Int, title: json?["title"] as? String)
    }

    /// Folgt Weiterleitungen und gibt die endgültige Download-Adresse zurück.
    /// Der Installer der PS4 kommt mit Weiterleitungen oft nicht klar.
    static func resolveRedirects(_ url: URL) async -> URL {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse,
               (200..<400).contains(http.statusCode),
               let final = http.url {
                return final
            }
        } catch {}
        return url
    }

    /// Prüft, ob der RPI erreichbar ist.
    static func isReachable(host: String, port: Int) async -> Bool {
        guard let url = URL(string: "http://\(host):\(port)/") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.httpMethod = "GET"
        do {
            _ = try await URLSession.shared.data(for: request)
            return true
        } catch {
            return false
        }
    }
}
