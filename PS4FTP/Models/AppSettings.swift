import Foundation

/// Persistente Einstellungen (UserDefaults).
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var host: String { didSet { defaults.set(host, forKey: "host") } }
    @Published var port: Int { didSet { defaults.set(port, forKey: "port") } }
    @Published var username: String { didSet { defaults.set(username, forKey: "username") } }
    @Published var password: String { didSet { defaults.set(password, forKey: "password") } }
    @Published var defaultFolder: String { didSet { defaults.set(defaultFolder, forKey: "defaultFolder") } }
    @Published var installerPort: Int { didSet { defaults.set(installerPort, forKey: "installerPort") } }
    @Published var homePage: String { didSet { defaults.set(homePage, forKey: "homePage") } }
    @Published var recentFolders: [String] { didSet { defaults.set(recentFolders, forKey: "recentFolders") } }
    @Published var bookmarks: [String] { didSet { defaults.set(bookmarks, forKey: "bookmarks") } }
    @Published var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: "language")
            L10n.language = language
        }
    }

    init() {
        host = defaults.string(forKey: "host") ?? "192.168.1.50"
        port = defaults.object(forKey: "port") as? Int ?? 2121
        username = defaults.string(forKey: "username") ?? "anonymous"
        password = defaults.string(forKey: "password") ?? ""
        defaultFolder = defaults.string(forKey: "defaultFolder") ?? "/data/pkg"
        installerPort = defaults.object(forKey: "installerPort") as? Int ?? 12800
        homePage = defaults.string(forKey: "homePage") ?? "https://www.google.com"
        recentFolders = defaults.stringArray(forKey: "recentFolders") ?? []
        bookmarks = defaults.stringArray(forKey: "bookmarks") ?? []
        language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
        L10n.language = language
    }

    var ftpConfig: FTPConfig {
        FTPConfig(
            host: host.trimmingCharacters(in: .whitespacesAndNewlines),
            port: UInt16(clamping: max(1, port)),
            username: username,
            password: password
        )
    }

    /// Ordner, die oft auf der PS4 gebraucht werden.
    static var quickFolders: [(title: String, path: String)] {
        [
            (tr("Pakete (/data/pkg)"), "/data/pkg"),
            (tr("Daten (/data)"), "/data"),
            ("USB 0 (/mnt/usb0)", "/mnt/usb0"),
            ("USB 1 (/mnt/usb1)", "/mnt/usb1"),
            (tr("Installierte Apps (/user/app)"), "/user/app"),
            (tr("Hauptverzeichnis (/)"), "/")
        ]
    }

    func rememberFolder(_ path: String) {
        var list = recentFolders.filter { $0 != path }
        list.insert(path, at: 0)
        recentFolders = Array(list.prefix(8))
    }
}
