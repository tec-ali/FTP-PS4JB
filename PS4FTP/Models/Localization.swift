import Foundation

/// App-Sprache: System, Deutsch oder Englisch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, de, en

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return tr("Systemsprache")
        case .de: return "Deutsch"
        case .en: return "English"
        }
    }
}

/// Einfache In-App-Übersetzung. Die Schlüssel sind die deutschen Texte,
/// `english` enthält die Übersetzungen.
enum L10n {
    /// Wird von `AppSettings` gesetzt.
    static var language: AppLanguage = .system

    static var isEnglish: Bool {
        switch language {
        case .de: return false
        case .en: return true
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return !preferred.hasPrefix("de")
        }
    }

    static let english: [String: String] = [
        // Tabs
        "PS4-Dateien": "PS4 Files",
        "Browser": "Browser",
        "Übertragungen": "Transfers",
        "Einstellungen": "Settings",

        // Fehler
        "Download fehlgeschlagen (HTTP %@).": "Download failed (HTTP %@).",
        "Verbindung fehlgeschlagen: %@": "Connection failed: %@",
        "Zeitüberschreitung – keine Antwort von der PS4. Prüfe: lokales Netzwerk für PS4 FTP erlaubt (iPhone-Einstellungen → Datenschutz & Sicherheit → Lokales Netzwerk), PS4 an (nicht Ruhemodus), FTP-Server in GoldHEN aktiv, IP und Port richtig.":
            "Timed out – no response from the PS4. Check: Local Network allowed for PS4 FTP (iPhone Settings → Privacy & Security → Local Network), PS4 turned on (not in rest mode), FTP server enabled in GoldHEN, IP and port correct.",
        "Kein Zugriff aufs lokale Netzwerk. Erlaube ihn unter iPhone-Einstellungen → Datenschutz & Sicherheit → Lokales Netzwerk → PS4 FTP und versuche es erneut.":
            "No access to the local network. Allow it in iPhone Settings → Privacy & Security → Local Network → PS4 FTP and try again.",
        "Die PS4 ist erreichbar, aber auf Port %@ läuft kein FTP-Server. Starte den FTP-Server (GoldHEN → Einstellungen → Server → FTP) oder prüfe den Port.":
            "The PS4 is reachable, but no FTP server is running on port %@. Start the FTP server (GoldHEN → Settings → Server → FTP) or check the port.",
        "Die PS4 (%@) ist im Netzwerk nicht erreichbar. Ist sie eingeschaltet (nicht im Ruhemodus), im selben WLAN und stimmt die IP?":
            "The PS4 (%@) can't be reached on the network. Is it turned on (not in rest mode), on the same Wi-Fi, and is the IP correct?",
        "Die Verbindung wurde getrennt.": "The connection was closed.",
        "Anmeldung fehlgeschlagen: %@": "Login failed: %@",
        "Server-Antwort auf %@: %@": "Server reply to %@: %@",
        "Ungültige Server-Antwort: %@": "Invalid server reply: %@",
        "Passiv-Modus nicht möglich: %@": "Passive mode not possible: %@",
        "Begrüßung": "greeting",
        "Die PS4 hat die Installation abgelehnt: %@": "The PS4 rejected the installation: %@",
        "keine Antwort": "no response",

        // Schnellzugriff
        "Pakete (/data/pkg)": "Packages (/data/pkg)",
        "Daten (/data)": "Data (/data)",
        "Installierte Apps (/user/app)": "Installed apps (/user/app)",
        "Hauptverzeichnis (/)": "Root (/)",

        // Allgemein
        "Abbrechen": "Cancel",
        "Schnellzugriff": "Quick access",
        "Erneut versuchen": "Try again",
        "Keine Unterordner": "No subfolders",
        "Zielordner": "Destination folder",
        "Ziel für %@": "Destination for %@",
        "Hier speichern: %@": "Save here: %@",
        "Neuer Ordner": "New folder",
        "Name": "Name",
        "Erstellen": "Create",
        "Fehler": "Error",
        "OK": "OK",

        // Dateien
        "PS4: %@ – prüfe die Einstellungen und ob der FTP-Server (z. B. GoldHEN) läuft.":
            "PS4: %@ – check the settings and make sure the FTP server (e.g. GoldHEN) is running.",
        "Ordner ist leer": "Folder is empty",
        "Lade …": "Loading …",
        "„%@“ löschen?": "Delete “%@”?",
        "Ordner und Inhalt löschen": "Delete folder and contents",
        "Datei löschen": "Delete file",
        "Der Ordner wird mit allen Unterordnern und Dateien von der PS4 gelöscht. Systemordner nicht löschen!":
            "The folder and all its subfolders and files will be deleted from the PS4. Don't delete system folders!",
        "Die Datei wird endgültig von der PS4 gelöscht.": "The file will be permanently deleted from the PS4.",
        "Umbenennen": "Rename",
        "Neuer Name": "New name",
        "Löschen": "Delete",
        "Als Standard-Zielordner": "Set as default destination",
        "Dateien vom iPhone hierher hochladen": "Upload files from iPhone here",
        "Diesen Ordner als Standard-Ziel": "Use this folder as default destination",
        "Zum Standard-Ziel (%@)": "Go to default destination (%@)",
        "Lösche %@ …": "Deleting %@ …",

        // Einstellungen
        "IP-Adresse": "IP address",
        "FTP-Port": "FTP port",
        "Benutzer": "User",
        "anonymous": "anonymous",
        "Passwort": "Password",
        "leer": "empty",
        "Verbindung testen": "Test connection",
        "PS4 FTP-Server": "PS4 FTP server",
        "GoldHEN-FTP nutzt Port 2121, manche Payloads 1337. Die IP findest du auf der PS4 unter Einstellungen → Netzwerk → Verbindungsstatus anzeigen. iPhone und PS4 müssen im selben WLAN sein.":
            "GoldHEN FTP uses port 2121, some payloads use 1337. You can find the IP on the PS4 under Settings → Network → View Connection Status. iPhone and PS4 must be on the same Wi-Fi.",
        "Standard-Zielordner": "Default destination folder",
        "Verlauf der Zielordner löschen": "Clear folder history",
        "Ziel": "Destination",
        "Pakete (.pkg) werden standardmäßig nach /data/pkg geladen. Von dort kannst du sie z. B. mit dem GoldHEN Package Installer installieren.":
            "Packages (.pkg) are sent to /data/pkg by default. From there you can install them, e.g. with the GoldHEN Package Installer.",
        "Startseite": "Home page",
        "https://…": "https://…",
        "Lesezeichen (%d)": "Bookmarks (%d)",
        "Port": "Port",
        "Remote Package Installer": "Remote Package Installer",
        "Optional: Damit kann die PS4 Pakete direkt aus dem Browser installieren (App „Remote Package Installer“ muss auf der PS4 laufen).":
            "Optional: lets the PS4 install packages straight from the browser (the “Remote Package Installer” app must be running on the PS4).",
        "Verbunden ✓ – %d Einträge im Hauptverzeichnis.": "Connected ✓ – %d items in the root folder.",
        "Lesezeichen": "Bookmarks",
        "Sprache": "Language",
        "Systemsprache": "System language",
        "Über": "About",
        "Entwickelt von": "Developed by",
        "Version": "Version",
        "Credits": "Credits",

        // Übertragungen
        "Keine Übertragungen": "No transfers",
        "Lade Dateien im Tab „PS4-Dateien“ hoch oder starte einen Download im Browser.":
            "Upload files in the “PS4 Files” tab or start a download in the browser.",
        "Entfernen": "Remove",
        "Aufräumen": "Clear",
        "Wartet …": "Waiting …",
        "Fertig – %@": "Done – %@",
        "Abgebrochen": "Cancelled",

        // Browser
        "Download-Link einfügen": "Paste download link",
        "https://…/datei.pkg": "https://…/file.pkg",
        "Weiter": "Continue",
        "Die Datei wird direkt auf die PS4 übertragen.": "The file will be sent straight to the PS4.",
        "Adresse oder Suche": "Address or search",
        "Lesezeichen hinzufügen": "Add bookmark",
        "Datei": "File",
        "Dateiname": "File name",
        "Größe": "Size",
        "Quelle": "Source",
        "Direkt auf der PS4 installieren": "Install directly on the PS4",
        "Empfohlen": "Recommended",
        "Nutzt den „Remote Package Installer“ auf der PS4 (Port %@). Die App muss auf der PS4 geöffnet sein. Die PS4 lädt und installiert das Paket selbst – über dein Handy läuft dabei nichts. Klappt nur bei Links ohne Anmeldung/Cookies; sonst den FTP-Weg unten nutzen.":
            "Uses the “Remote Package Installer” on the PS4 (port %@). The app must be open on the PS4. The PS4 downloads and installs the package itself – nothing goes through your phone. Only works for links without login/cookies; otherwise use the FTP option below.",
        "Ändern": "Change",
        "Zielordner auf der PS4": "Destination folder on the PS4",
        "Per FTP direkt auf die PS4 laden": "Send directly to the PS4 via FTP",
        "Die Datei wird aus dem Internet gelesen und gleichzeitig per FTP in den Zielordner geschrieben – nichts wird auf dem Handy gespeichert. Danach liegt die Datei nur auf der PS4. Lass die App dabei geöffnet.":
            "The file is read from the internet and written to the destination folder via FTP at the same time – nothing is stored on your phone. Afterwards the file is only on the PS4. Keep the app open while it runs.",
        "Auf PS4 laden": "Send to PS4",
        "Installation gestartet%@. Die PS4 lädt über dein iPhone – lass die App geöffnet, bis der Download auf der PS4 fertig ist.":
            "Installation started%@. The PS4 is downloading through your iPhone – keep the app open until the download on the PS4 has finished.",
        "Keine WLAN-Adresse gefunden. Ist das iPhone mit demselben WLAN wie die PS4 verbunden?":
            "No Wi-Fi address found. Is the iPhone connected to the same Wi-Fi as the PS4?",
        "Der Durchleit-Server konnte nicht gestartet werden: %@":
            "Couldn't start the relay server: %@",
        "Der Remote Package Installer auf der PS4 antwortet nicht (Port %@). Öffne die App „Remote Package Installer“ auf der PS4 und lass sie im Vordergrund – oder nutze unten „Per FTP direkt auf die PS4 laden“ und installiere danach mit dem GoldHEN Package Installer.":
            "The Remote Package Installer on the PS4 isn't responding (port %@). Open the “Remote Package Installer” app on the PS4 and keep it in the foreground – or use “Send directly to the PS4 via FTP” below and install afterwards with the GoldHEN Package Installer.",
        "Installation gestartet%@ – Fortschritt in den PS4-Benachrichtigungen.":
            "Installation started%@ – see the PS4 notifications for progress."
    ]
}

/// Übersetzt einen (deutschen) Text in die aktuelle App-Sprache.
/// Platzhalter (%@, %d) werden mit `args` gefüllt.
func tr(_ key: String, _ args: CVarArg...) -> String {
    let text = L10n.isEnglish ? (L10n.english[key] ?? key) : key
    return args.isEmpty ? text : String(format: text, arguments: args)
}
