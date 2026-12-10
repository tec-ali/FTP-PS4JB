import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var browser: FTPBrowserModel

    @State private var testing = false
    @State private var testResult: String?
    @State private var testFailed = false
    @State private var showFolderPicker = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("IP-Adresse") {
                        TextField("192.168.1.50", text: $settings.host)
                            .keyboardType(.numbersAndPunctuation)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("FTP-Port") {
                        TextField("2121", value: $settings.port, format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Benutzer") {
                        TextField("anonymous", text: $settings.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Passwort") {
                        SecureField("leer", text: $settings.password)
                            .multilineTextAlignment(.trailing)
                    }
                    Button {
                        test()
                    } label: {
                        HStack {
                            Text("Verbindung testen")
                            if testing {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(testing)
                    if let testResult {
                        Text(testResult)
                            .font(.footnote)
                            .foregroundStyle(testFailed ? .red : .green)
                    }
                } header: {
                    Text("PS4 FTP-Server")
                } footer: {
                    Text("GoldHEN-FTP nutzt Port 2121, manche Payloads 1337. Die IP findest du auf der PS4 unter Einstellungen → Netzwerk → Verbindungsstatus anzeigen. iPhone und PS4 müssen im selben WLAN sein.")
                }

                Section {
                    Button {
                        showFolderPicker = true
                    } label: {
                        LabeledContent("Standard-Zielordner", value: settings.defaultFolder)
                    }
                    .foregroundStyle(.primary)
                    if !settings.recentFolders.isEmpty {
                        Button("Verlauf der Zielordner löschen", role: .destructive) {
                            settings.recentFolders = []
                        }
                    }
                } header: {
                    Text("Ziel")
                } footer: {
                    Text("Pakete (.pkg) werden standardmäßig nach /data/pkg geladen. Von dort kannst du sie z. B. mit dem GoldHEN Package Installer installieren.")
                }

                Section {
                    LabeledContent("Startseite") {
                        TextField("https://…", text: $settings.homePage)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    if !settings.bookmarks.isEmpty {
                        NavigationLink("Lesezeichen (\(settings.bookmarks.count))") {
                            BookmarksView()
                        }
                    }
                } header: {
                    Text("Browser")
                }

                Section {
                    LabeledContent("Port") {
                        TextField("12800", value: $settings.installerPort, format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("Remote Package Installer")
                } footer: {
                    Text("Optional: Damit kann die PS4 Pakete direkt aus dem Browser installieren (App „Remote Package Installer“ muss auf der PS4 laufen).")
                }
            }
            .navigationTitle("Einstellungen")
            .sheet(isPresented: $showFolderPicker) {
                FolderPickerView(title: "Standard-Zielordner", startPath: settings.defaultFolder) { folder in
                    settings.defaultFolder = folder
                }
            }
        }
    }

    private func test() {
        testing = true
        testResult = nil
        Task {
            defer { testing = false }
            do {
                let count = try await browser.testConnection()
                testFailed = false
                testResult = "Verbunden ✓ – \(count) Einträge im Hauptverzeichnis."
            } catch {
                testFailed = true
                testResult = error.localizedDescription
            }
        }
    }
}

private struct BookmarksView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        List {
            ForEach(settings.bookmarks, id: \.self) { Text($0).lineLimit(2) }
                .onDelete { settings.bookmarks.remove(atOffsets: $0) }
        }
        .navigationTitle("Lesezeichen")
        .toolbar { EditButton() }
    }
}
