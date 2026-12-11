import SwiftUI
import UniformTypeIdentifiers

/// Tab "PS4-Dateien": Ordner der PS4 durchsuchen, Dateien hochladen und löschen.
struct RemoteBrowserView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            DirectoryView(path: "/", navigationPath: $path)
                .navigationDestination(for: String.self) { dir in
                    DirectoryView(path: dir, navigationPath: $path)
                }
        }
    }
}

/// Wandelt "/data/pkg" in den Navigationspfad ["/data", "/data/pkg"] um.
func navigationStack(for target: String) -> [String] {
    var result: [String] = []
    var current = ""
    for comp in target.split(separator: "/") {
        current += "/" + comp
        result.append(current)
    }
    return result
}

struct DirectoryView: View {
    let path: String
    @Binding var navigationPath: [String]

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var browser: FTPBrowserModel
    @EnvironmentObject private var transfers: TransferManager

    @State private var items: [FTPItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var actionError: String?

    @State private var pendingDelete: FTPItem?
    @State private var renameItem: FTPItem?
    @State private var renameText = ""
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var showImporter = false
    @State private var busyMessage: String?

    private var title: String { path == "/" ? "PS4" : FTPPath.name(of: path) }

    var body: some View {
        List {
            if path == "/" {
                Section(tr("Schnellzugriff")) {
                    ForEach(AppSettings.quickFolders, id: \.path) { folder in
                        if folder.path != "/" {
                            Button {
                                navigationPath = navigationStack(for: folder.path)
                            } label: {
                                Label(folder.title, systemImage: "star")
                            }
                        }
                    }
                }
            }

            Section {
                if let errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(tr("Fehler"), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .font(.headline)
                        Text(errorMessage).font(.callout)
                        Text(tr("PS4: %@ – prüfe die Einstellungen und ob der FTP-Server (z. B. GoldHEN) läuft.", "\(settings.host):\(String(settings.port))"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button(tr("Erneut versuchen")) { Task { await load() } }
                    }
                    .padding(.vertical, 4)
                } else if items.isEmpty && !isLoading {
                    Text(tr("Ordner ist leer")).foregroundStyle(.secondary)
                }

                ForEach(items) { item in
                    row(for: item)
                }
            } header: {
                Text(path)
            } footer: {
                if path == "/" {
                    Text("PS4 FTP · \(tr("Entwickelt von")) \(AppInfo.author)")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .overlay {
            if isLoading && items.isEmpty {
                ProgressView(tr("Lade …"))
            }
        }
        .overlay(alignment: .bottom) {
            if let busyMessage {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(busyMessage)
                }
                .padding(12)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 12)
            }
        }
        .refreshable { await load() }
        .task(id: "\(path)|\(browser.refreshToken)|\(transfers.completedCount)|\(settings.host):\(settings.port)") {
            await load()
        }
        .toolbar { toolbarContent }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                transfers.uploadLocalFiles(urls, to: path)
            } else if case .failure(let error) = result {
                actionError = error.localizedDescription
            }
        }
        .confirmationDialog(
            pendingDelete.map { tr("„%@“ löschen?", $0.name) } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { item in
            Button(item.isDirectory ? tr("Ordner und Inhalt löschen") : tr("Datei löschen"), role: .destructive) {
                delete(item)
            }
        } message: { item in
            Text(item.isDirectory
                 ? tr("Der Ordner wird mit allen Unterordnern und Dateien von der PS4 gelöscht. Systemordner nicht löschen!")
                 : tr("Die Datei wird endgültig von der PS4 gelöscht."))
        }
        .alert(tr("Neuer Ordner"), isPresented: $showNewFolder) {
            TextField(tr("Name"), text: $newFolderName)
            Button(tr("Abbrechen"), role: .cancel) { newFolderName = "" }
            Button(tr("Erstellen")) { createFolder() }
        }
        .alert(tr("Umbenennen"), isPresented: Binding(get: { renameItem != nil }, set: { if !$0 { renameItem = nil } })) {
            TextField(tr("Neuer Name"), text: $renameText)
            Button(tr("Abbrechen"), role: .cancel) { renameItem = nil }
            Button(tr("Umbenennen")) { rename() }
        }
        .alert(tr("Fehler"), isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button(tr("OK"), role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    // MARK: Zeilen

    @ViewBuilder
    private func row(for item: FTPItem) -> some View {
        Group {
            if item.isDirectory {
                NavigationLink(value: item.path) {
                    ItemRow(item: item, isDefault: item.path == settings.defaultFolder)
                }
            } else {
                ItemRow(item: item, isDefault: false)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                pendingDelete = item
            } label: {
                Label(tr("Löschen"), systemImage: "trash")
            }
            Button {
                renameText = item.name
                renameItem = item
            } label: {
                Label(tr("Umbenennen"), systemImage: "pencil")
            }
            .tint(.orange)
        }
        .contextMenu {
            if item.isDirectory {
                Button {
                    settings.defaultFolder = item.path
                } label: {
                    Label(tr("Als Standard-Zielordner"), systemImage: "target")
                }
            }
            Button {
                renameText = item.name
                renameItem = item
            } label: {
                Label(tr("Umbenennen"), systemImage: "pencil")
            }
            Button(role: .destructive) {
                pendingDelete = item
            } label: {
                Label(tr("Löschen"), systemImage: "trash")
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button {
                    showImporter = true
                } label: {
                    Label(tr("Dateien vom iPhone hierher hochladen"), systemImage: "square.and.arrow.up")
                }
                Button {
                    newFolderName = ""
                    showNewFolder = true
                } label: {
                    Label(tr("Neuer Ordner"), systemImage: "folder.badge.plus")
                }
                Button {
                    settings.defaultFolder = path
                } label: {
                    Label(tr("Diesen Ordner als Standard-Ziel"), systemImage: "target")
                }
                Divider()
                Button {
                    navigationPath = navigationStack(for: settings.defaultFolder)
                } label: {
                    Label(tr("Zum Standard-Ziel (%@)", settings.defaultFolder), systemImage: "arrow.right.circle")
                }
            } label: {
                Image(systemName: "plus.circle")
            }
        }
    }

    // MARK: Aktionen

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await browser.list(path)
            items = result
            errorMessage = nil
        } catch is CancellationError {
            // Ansicht wurde verlassen
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ item: FTPItem) {
        busyMessage = tr("Lösche %@ …", item.name)
        Task {
            defer { busyMessage = nil }
            do {
                try await browser.delete(item)
                items.removeAll { $0.id == item.id }
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func createFolder() {
        let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        newFolderName = ""
        guard !name.isEmpty else { return }
        Task {
            do {
                _ = try await browser.makeDirectory(in: path, name: name)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func rename() {
        guard let item = renameItem else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renameItem = nil
        guard !name.isEmpty, name != item.name else { return }
        Task {
            do {
                try await browser.rename(item, to: name)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }
}

struct ItemRow: View {
    let item: FTPItem
    let isDefault: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(item.isDirectory ? Color.accentColor : .secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(2)
                HStack(spacing: 6) {
                    if !item.isDirectory {
                        Text(Format.bytes(item.size))
                    }
                    Text(item.date)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if isDefault {
                Spacer()
                Image(systemName: "target").foregroundStyle(.orange)
            }
        }
    }

    private var icon: String {
        if item.isLink { return "folder.badge.questionmark" }
        if item.isDirectory { return "folder.fill" }
        switch (item.name as NSString).pathExtension.lowercased() {
        case "pkg": return "shippingbox.fill"
        case "png", "jpg", "jpeg", "bmp": return "photo"
        case "mp4", "mkv", "avi": return "film"
        case "txt", "log", "ini", "json", "xml": return "doc.text"
        case "bin", "elf", "self", "sprx", "prx": return "cpu"
        default: return "doc"
        }
    }
}
