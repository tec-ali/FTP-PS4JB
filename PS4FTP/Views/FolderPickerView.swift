import SwiftUI

/// Sheet zum Auswählen eines Zielordners auf der PS4.
struct FolderPickerView: View {
    let title: String
    let startPath: String
    let onSelect: (String) -> Void

    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            FolderPickerDirectory(path: "/", navigationPath: $path, select: select)
                .navigationDestination(for: String.self) { dir in
                    FolderPickerDirectory(path: dir, navigationPath: $path, select: select)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Abbrechen")) { dismiss() }
                    }
                }
        }
        .onAppear {
            if path.isEmpty { path = navigationStack(for: startPath) }
        }
    }

    private func select(_ folder: String) {
        onSelect(folder)
        dismiss()
    }
}

private struct FolderPickerDirectory: View {
    let path: String
    @Binding var navigationPath: [String]
    let select: (String) -> Void

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var browser: FTPBrowserModel

    @State private var folders: [FTPItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showNewFolder = false
    @State private var newFolderName = ""

    var body: some View {
        List {
            if path == "/" {
                Section(tr("Schnellzugriff")) {
                    ForEach(AppSettings.quickFolders.filter { $0.path != "/" }, id: \.path) { folder in
                        Button(folder.title) { navigationPath = navigationStack(for: folder.path) }
                    }
                    ForEach(settings.recentFolders.filter { !AppSettings.quickFolders.map(\.path).contains($0) }, id: \.self) { folder in
                        Button {
                            navigationPath = navigationStack(for: folder)
                        } label: {
                            Label(folder, systemImage: "clock")
                        }
                    }
                }
            }

            Section {
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                    Button(tr("Erneut versuchen")) { Task { await load() } }
                } else if folders.isEmpty && !isLoading {
                    Text(tr("Keine Unterordner")).foregroundStyle(.secondary)
                }
                ForEach(folders) { folder in
                    NavigationLink(value: folder.path) {
                        Label(folder.name, systemImage: "folder.fill")
                    }
                }
            } header: {
                Text(path)
            }
        }
        .navigationTitle(path == "/" ? tr("Zielordner") : FTPPath.name(of: path))
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if isLoading && folders.isEmpty { ProgressView() }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                select(path)
            } label: {
                Label(tr("Hier speichern: %@", path), systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
            .background(.bar)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    newFolderName = ""
                    showNewFolder = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
            }
        }
        .alert(tr("Neuer Ordner"), isPresented: $showNewFolder) {
            TextField(tr("Name"), text: $newFolderName)
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Erstellen")) { createFolder() }
        }
        .task(id: "\(path)|\(browser.refreshToken)") { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            folders = try await browser.list(path).filter(\.isDirectory)
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createFolder() {
        let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        Task {
            do {
                let created = try await browser.makeDirectory(in: path, name: name)
                navigationPath.append(created)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
