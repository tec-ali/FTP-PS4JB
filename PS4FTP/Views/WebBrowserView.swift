import SwiftUI
import WebKit

/// Ein Download, den der Nutzer im Browser angestoßen hat.
struct PendingDownload: Identifiable {
    let id = UUID()
    var request: URLRequest
    var fileName: String
    var expectedSize: Int64?
}

// MARK: - Browser-Zustand

/// Hinweis: WebKit ruft die Delegate-Methoden auf dem Main-Thread auf; alles, was
/// WebKit oder @Published-Werte anfasst, läuft über @MainActor.
final class BrowserState: NSObject, ObservableObject {
    let webView: WKWebView

    @Published var addressText = ""
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var pendingDownload: PendingDownload?

    private var observations: [NSKeyValueObservation] = []
    private var recentRequests: [URL: URLRequest] = [:]
    private var userAgent: String?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self

        observations = [
            webView.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
                Task { @MainActor in self?.canGoBack = web.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] web, _ in
                Task { @MainActor in self?.canGoForward = web.canGoForward }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] web, _ in
                Task { @MainActor in self?.isLoading = web.isLoading }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
                Task { @MainActor in self?.progress = web.estimatedProgress }
            },
            webView.observe(\.url, options: [.new]) { [weak self] web, _ in
                Task { @MainActor in
                    if let url = web.url { self?.addressText = url.absoluteString }
                }
            }
        ]
    }

    // MARK: Navigation

    @MainActor
    func load(_ text: String) {
        guard let url = Self.url(from: text) else { return }
        webView.load(URLRequest(url: url))
    }

    static func url(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()) {
            return url
        }
        let looksLikeHost = !trimmed.contains(" ") && (trimmed.contains(".") || trimmed.contains(":"))
        if looksLikeHost, let url = URL(string: "http\(trimmed.hasPrefix("192.") || trimmed.hasPrefix("10.") ? "" : "s")://\(trimmed)") {
            return url
        }
        var comps = URLComponents(string: "https://www.google.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        return comps?.url
    }

    // MARK: Downloads

    /// Erstellt den Download-Dialog für eine URL (z. B. manuell eingefügter Link).
    @MainActor
    func offerDownload(url: URL, suggestedName: String? = nil, size: Int64? = nil) {
        let request = recentRequests[url] ?? URLRequest(url: url)
        Task { @MainActor in
            let prepared = await prepare(request)
            pendingDownload = PendingDownload(
                request: prepared,
                fileName: Self.cleanFileName(suggestedName ?? url.lastPathComponent),
                expectedSize: size
            )
        }
    }

    /// Übernimmt Cookies, User-Agent und Referer aus dem Browser, damit geschützte Downloads funktionieren.
    @MainActor
    private func prepare(_ request: URLRequest) async -> URLRequest {
        var req = request
        req.timeoutInterval = 120
        guard let url = req.url else { return req }

        let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cont.resume(returning: $0) }
        }
        let matching = cookies.filter { Self.cookie($0, matches: url) }
        for (key, value) in HTTPCookie.requestHeaderFields(with: matching) {
            req.setValue(value, forHTTPHeaderField: key)
        }

        if userAgent == nil {
            userAgent = try? await webView.evaluateJavaScript("navigator.userAgent") as? String
        }
        if let userAgent, req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        if let referer = webView.url, req.value(forHTTPHeaderField: "Referer") == nil, referer != url {
            req.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }
        return req
    }

    private static func cookie(_ cookie: HTTPCookie, matches url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        var domain = cookie.domain.lowercased()
        if domain.hasPrefix(".") { domain.removeFirst() }
        let domainOK = host == domain || host.hasSuffix("." + domain)
        let pathOK = cookie.path.isEmpty || url.path.isEmpty || url.path.hasPrefix(cookie.path)
        let secureOK = !cookie.isSecure || url.scheme?.lowercased() == "https"
        let notExpired = cookie.expiresDate.map { $0 > Date() } ?? true
        return domainOK && pathOK && secureOK && notExpired
    }

    static func cleanFileName(_ name: String) -> String {
        var result = name.removingPercentEncoding ?? name
        result = result.replacingOccurrences(of: "/", with: "_")
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "download.pkg" : result
    }

    @MainActor
    private func remember(_ request: URLRequest) {
        guard let url = request.url else { return }
        if recentRequests.count > 40 { recentRequests.removeAll() }
        recentRequests[url] = request
    }

    fileprivate static func isPackage(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.pathExtension.lowercased() == "pkg"
    }
}

// MARK: - WKNavigationDelegate / WKUIDelegate

extension BrowserState: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView,
                             decidePolicyFor navigationAction: WKNavigationAction,
                             decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let request = navigationAction.request
        let shouldDownload: Bool
        if #available(iOS 14.5, *) {
            shouldDownload = navigationAction.shouldPerformDownload
        } else {
            shouldDownload = false
        }
        let isPkg = Self.isPackage(request.url)

        Task { @MainActor in
            self.remember(request)
            if (shouldDownload || isPkg), let url = request.url {
                decisionHandler(.cancel)
                self.offerDownload(url: url)
            } else {
                decisionHandler(.allow)
            }
        }
    }

    func webView(_ webView: WKWebView,
                             decidePolicyFor navigationResponse: WKNavigationResponse,
                             decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let response = navigationResponse.response
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        let name = response.suggestedFilename ?? response.url?.lastPathComponent
        let isPkg = name?.lowercased().hasSuffix(".pkg") ?? false
        let isDownload = disposition.contains("attachment") || isPkg || !navigationResponse.canShowMIMEType

        guard isDownload, let url = response.url else {
            decisionHandler(.allow)
            return
        }
        let size = response.expectedContentLength > 0 ? response.expectedContentLength : nil
        decisionHandler(.cancel)
        Task { @MainActor in
            self.offerDownload(url: url, suggestedName: name, size: size)
        }
    }

    func webView(_ webView: WKWebView,
                             createWebViewWith configuration: WKWebViewConfiguration,
                             for navigationAction: WKNavigationAction,
                             windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Links mit target="_blank" im selben Fenster öffnen
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

// MARK: - SwiftUI-Wrapper

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct WebBrowserView: View {
    var onTransferStarted: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @StateObject private var state = BrowserState()
    @FocusState private var addressFocused: Bool
    @State private var showPasteLink = false
    @State private var pastedLink = ""
    @State private var didLoadHome = false

    var body: some View {
        VStack(spacing: 0) {
            addressBar
            if state.isLoading {
                ProgressView(value: state.progress)
                    .progressViewStyle(.linear)
                    .frame(height: 2)
            } else {
                Divider()
            }
            WebViewContainer(webView: state.webView)
            bottomBar
        }
        .onAppear {
            if !didLoadHome {
                didLoadHome = true
                state.load(settings.homePage)
            }
        }
        .sheet(item: $state.pendingDownload) { download in
            DownloadSheet(download: download, onTransferStarted: onTransferStarted)
        }
        .alert(tr("Download-Link einfügen"), isPresented: $showPasteLink) {
            TextField(tr("https://…/datei.pkg"), text: $pastedLink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Weiter")) {
                if let url = URL(string: pastedLink.trimmingCharacters(in: .whitespacesAndNewlines)),
                   url.scheme?.hasPrefix("http") == true {
                    state.offerDownload(url: url)
                }
            }
        } message: {
            Text(tr("Die Datei wird direkt auf die PS4 übertragen."))
        }
    }

    private var addressBar: some View {
        HStack(spacing: 8) {
            Image(systemName: state.webView.url?.scheme == "https" ? "lock.fill" : "globe")
                .foregroundStyle(.secondary)
            TextField(tr("Adresse oder Suche"), text: $state.addressText)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($addressFocused)
                .onSubmit { state.load(state.addressText) }
            if state.isLoading {
                Button { state.webView.stopLoading() } label: { Image(systemName: "xmark") }
            } else {
                Button { state.webView.reload() } label: { Image(systemName: "arrow.clockwise") }
            }
        }
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    private var bottomBar: some View {
        HStack {
            Button { state.webView.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(!state.canGoBack)
            Spacer()
            Button { state.webView.goForward() } label: { Image(systemName: "chevron.right") }
                .disabled(!state.canGoForward)
            Spacer()
            Button { state.load(settings.homePage) } label: { Image(systemName: "house") }
            Spacer()
            Menu {
                Button {
                    if let url = state.webView.url?.absoluteString, !settings.bookmarks.contains(url) {
                        settings.bookmarks.append(url)
                    }
                } label: {
                    Label(tr("Lesezeichen hinzufügen"), systemImage: "bookmark")
                }
                if !settings.bookmarks.isEmpty {
                    Section(tr("Lesezeichen")) {
                        ForEach(settings.bookmarks, id: \.self) { bookmark in
                            Button(bookmark) { state.load(bookmark) }
                        }
                    }
                }
            } label: {
                Image(systemName: "book")
            }
            Spacer()
            Button {
                pastedLink = UIPasteboard.general.string ?? ""
                showPasteLink = true
            } label: {
                Image(systemName: "link.badge.plus")
            }
        }
        .font(.title3)
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

// MARK: - Download-Dialog

struct DownloadSheet: View {
    let download: PendingDownload
    var onTransferStarted: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var transfers: TransferManager
    @Environment(\.dismiss) private var dismiss

    @State private var fileName = ""
    @State private var folder = ""
    @State private var showFolderPicker = false
    @State private var installing = false
    @State private var installMessage: String?
    @State private var installFailed = false

    private var isPackage: Bool { fileName.lowercased().hasSuffix(".pkg") }

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("Datei")) {
                    TextField(tr("Dateiname"), text: $fileName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if let size = download.expectedSize {
                        LabeledContent(tr("Größe"), value: Format.bytes(size))
                    }
                    if let host = download.request.url?.host {
                        LabeledContent(tr("Quelle"), value: host)
                    }
                }

                if isPackage {
                    Section {
                        Button {
                            install()
                        } label: {
                            HStack {
                                Label(tr("Direkt auf der PS4 installieren"), systemImage: "shippingbox.and.arrow.backward")
                                    .font(.headline)
                                if installing {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(installing)
                        if let installMessage {
                            Text(installMessage)
                                .font(.footnote)
                                .foregroundStyle(installFailed ? .red : .green)
                        }
                    } header: {
                        Text(tr("Empfohlen"))
                    } footer: {
                        Text(tr("Nutzt den „Remote Package Installer“ auf der PS4 (Port %@). Die App muss auf der PS4 geöffnet sein. Die PS4 lädt und installiert das Paket selbst – über dein Handy läuft dabei nichts. Klappt nur bei Links ohne Anmeldung/Cookies; sonst den FTP-Weg unten nutzen.", String(settings.installerPort)))
                    }
                }

                Section {
                    Button {
                        showFolderPicker = true
                    } label: {
                        HStack {
                            Label(folder, systemImage: "folder.fill")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(tr("Ändern"))
                        }
                    }
                    if !settings.recentFolders.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(settings.recentFolders, id: \.self) { recent in
                                    Button(recent) { folder = recent }
                                        .buttonStyle(.bordered)
                                        .tint(recent == folder ? .accentColor : .gray)
                                        .font(.caption)
                                }
                            }
                        }
                    }
                } header: {
                    Text(tr("Zielordner auf der PS4"))
                }

                Section {
                    Button {
                        transfers.downloadToPS4(request: download.request,
                                                fileName: BrowserState.cleanFileName(fileName),
                                                folder: folder,
                                                expectedSize: download.expectedSize)
                        dismiss()
                        onTransferStarted()
                    } label: {
                        Label(tr("Per FTP direkt auf die PS4 laden"), systemImage: "arrow.down.to.line.circle.fill")
                    }
                    .disabled(fileName.isEmpty || folder.isEmpty)
                } footer: {
                    Text(tr("Die Datei wird aus dem Internet gelesen und gleichzeitig per FTP in den Zielordner geschrieben – nichts wird auf dem Handy gespeichert. Danach liegt die Datei nur auf der PS4. Lass die App dabei geöffnet."))
                }
            }
            .navigationTitle(tr("Auf PS4 laden"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Abbrechen")) { dismiss() }
                }
            }
            .sheet(isPresented: $showFolderPicker) {
                FolderPickerView(title: tr("Zielordner"), startPath: folder) { selected in
                    folder = selected
                }
            }
        }
        .onAppear {
            if fileName.isEmpty { fileName = download.fileName }
            if folder.isEmpty { folder = settings.defaultFolder }
        }
    }

    private func install() {
        guard let url = download.request.url else { return }
        installing = true
        installMessage = nil
        let host = settings.ftpConfig.host
        let port = settings.installerPort
        let name = BrowserState.cleanFileName(fileName)
        Task {
            defer { installing = false }
            do {
                let (result, viaPhone) = try await installWithFallbacks(url: url, name: name, host: host, port: port)
                installFailed = false
                let title = result.title.map { ": \($0)" } ?? ""
                installMessage = viaPhone
                    ? tr("Installation gestartet%@. Die PS4 lädt über dein iPhone – lass die App geöffnet, bis der Download auf der PS4 fertig ist.", title)
                    : tr("Installation gestartet%@ – Fortschritt in den PS4-Benachrichtigungen.", title)
            } catch let error as URLError where [.cannotConnectToHost, .timedOut, .networkConnectionLost, .cannotFindHost, .notConnectedToInternet].contains(error.code) {
                installFailed = true
                installMessage = tr("Der Remote Package Installer auf der PS4 antwortet nicht (Port %@). Öffne die App „Remote Package Installer“ auf der PS4 und lass sie im Vordergrund – oder nutze unten „Per FTP direkt auf die PS4 laden“ und installiere danach mit dem GoldHEN Package Installer.", String(port))
            } catch {
                installFailed = true
                installMessage = error.localizedDescription
            }
        }
    }

    /// 1. Original-Link, 2. aufgelöster Link, 3. Durchleitung über das iPhone (kurzer http-Link).
    private func installWithFallbacks(url: URL, name: String, host: String, port: Int) async throws -> (RemoteInstaller.Result, Bool) {
        if url.scheme?.lowercased() == "http" {
            if let result = try? await RemoteInstaller.install(urls: [url], host: host, port: port) {
                return (result, false)
            }
        } else {
            do {
                return (try await RemoteInstaller.install(urls: [url], host: host, port: port), false)
            } catch is RemoteInstaller.InstallerError {
                let resolved = await RemoteInstaller.resolveRedirects(url)
                if resolved != url,
                   let result = try? await RemoteInstaller.install(urls: [resolved], host: host, port: port) {
                    return (result, false)
                }
            }
        }
        let local = try await StreamingProxyServer.shared.register(download.request, fileName: name)
        return (try await RemoteInstaller.install(urls: [local], host: host, port: port), true)
    }
}
