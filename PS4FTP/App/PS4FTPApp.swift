import SwiftUI

@main
struct PS4FTPApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var transfers: TransferManager
    @StateObject private var browser: FTPBrowserModel

    init() {
        let settings = AppSettings()
        _settings = StateObject(wrappedValue: settings)
        _transfers = StateObject(wrappedValue: TransferManager(settings: settings))
        _browser = StateObject(wrappedValue: FTPBrowserModel(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(transfers)
                .environmentObject(browser)
        }
    }
}

/// Eine Datei, die per "Teilen" / "Öffnen in" an die App übergeben wurde.
struct IncomingFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct ContentView: View {
    enum Tab: Hashable { case files, web, transfers, settings }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var transfers: TransferManager
    @State private var tab: Tab = .files
    @State private var incoming: IncomingFile?

    var body: some View {
        TabView(selection: $tab) {
            RemoteBrowserView()
                .tabItem { Label("PS4-Dateien", systemImage: "externaldrive.connected.to.line.below") }
                .tag(Tab.files)

            WebBrowserView(onTransferStarted: { tab = .transfers })
                .tabItem { Label("Browser", systemImage: "safari") }
                .tag(Tab.web)

            TransfersView()
                .tabItem { Label("Übertragungen", systemImage: "arrow.up.arrow.down.circle") }
                .badge(transfers.activeCount)
                .tag(Tab.transfers)

            SettingsView()
                .tabItem { Label("Einstellungen", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            incoming = IncomingFile(url: url)
        }
        .sheet(item: $incoming) { file in
            FolderPickerView(title: "Ziel für \(file.url.lastPathComponent)",
                             startPath: settings.defaultFolder) { folder in
                let inInbox = file.url.path.contains("/Inbox/")
                transfers.uploadLocalFiles([file.url], to: folder, deleteAfter: inInbox)
                tab = .transfers
            }
        }
    }
}
