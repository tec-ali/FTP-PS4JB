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
                    LabeledContent(tr("IP-Adresse")) {
                        TextField("192.168.1.50", text: $settings.host)
                            .keyboardType(.numbersAndPunctuation)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent(tr("FTP-Port")) {
                        TextField("2121", value: $settings.port, format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent(tr("Benutzer")) {
                        TextField(tr("anonymous"), text: $settings.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent(tr("Passwort")) {
                        SecureField(tr("leer"), text: $settings.password)
                            .multilineTextAlignment(.trailing)
                    }
                    Button {
                        test()
                    } label: {
                        HStack {
                            Text(tr("Verbindung testen"))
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
                    Text(tr("PS4 FTP-Server"))
                } footer: {
                    Text(tr("GoldHEN-FTP nutzt Port 2121, manche Payloads 1337. Die IP findest du auf der PS4 unter Einstellungen → Netzwerk → Verbindungsstatus anzeigen. iPhone und PS4 müssen im selben WLAN sein."))
                }

                Section {
                    Button {
                        showFolderPicker = true
                    } label: {
                        LabeledContent(tr("Standard-Zielordner"), value: settings.defaultFolder)
                    }
                    .foregroundStyle(.primary)
                    if !settings.recentFolders.isEmpty {
                        Button(tr("Verlauf der Zielordner löschen"), role: .destructive) {
                            settings.recentFolders = []
                        }
                    }
                } header: {
                    Text(tr("Ziel"))
                } footer: {
                    Text(tr("Pakete (.pkg) werden standardmäßig nach /data/pkg geladen. Von dort kannst du sie z. B. mit dem GoldHEN Package Installer installieren."))
                }

                Section {
                    LabeledContent(tr("Startseite")) {
                        TextField(tr("https://…"), text: $settings.homePage)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    if !settings.bookmarks.isEmpty {
                        NavigationLink(tr("Lesezeichen (%d)", settings.bookmarks.count)) {
                            BookmarksView()
                        }
                    }
                } header: {
                    Text(tr("Browser"))
                }

                Section {
                    LabeledContent(tr("Port")) {
                        TextField("12800", value: $settings.installerPort, format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text(tr("Remote Package Installer"))
                } footer: {
                    Text(tr("Optional: Damit kann die PS4 Pakete direkt aus dem Browser installieren (App „Remote Package Installer“ muss auf der PS4 laufen)."))
                }

                Section {
                    Picker(tr("Sprache"), selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                } header: {
                    Text(tr("Sprache"))
                }

                Section {
                    VStack(spacing: 6) {
                        Image(systemName: "gamecontroller.fill")
                            .font(.largeTitle)
                            .foregroundStyle(Color.accentColor)
                        Text("PS4 FTP")
                            .font(.title2.bold())
                        Text(tr("Entwickelt von"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(AppInfo.author)
                            .font(.title3.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    LabeledContent(tr("Version"), value: AppInfo.version)
                    Link(destination: AppInfo.authorURL) {
                        Label("GitHub – \(AppInfo.author)", systemImage: "link")
                    }
                } header: {
                    Text(tr("Über"))
                } footer: {
                    Text("© \(AppInfo.year) \(AppInfo.author)")
                }
            }
            .navigationTitle(tr("Einstellungen"))
            .sheet(isPresented: $showFolderPicker) {
                FolderPickerView(title: tr("Standard-Zielordner"), startPath: settings.defaultFolder) { folder in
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
                testResult = tr("Verbunden ✓ – %d Einträge im Hauptverzeichnis.", count)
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
        .navigationTitle(tr("Lesezeichen"))
        .toolbar { EditButton() }
    }
}

enum AppInfo {
    static let author = "tec-ali"
    static let authorURL = URL(string: "https://github.com/tec-ali")!
    static let year = "2026"

    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }
}
