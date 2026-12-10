# PS4 FTP – iOS-App

iOS-App (SwiftUI, ab iOS 16), die sich per FTP mit einer PS4 verbindet (z. B. GoldHEN-FTP).

## Funktionen

- **PS4-Dateien**: Ordner der PS4 durchsuchen, Dateien/Ordner **löschen**, umbenennen, neue Ordner anlegen, Schnellzugriff auf `/data/pkg`, `/mnt/usb0` usw.
- **Hochladen vom iPhone**: `.pkg` und andere Dateien aus der Dateien-App in den aktuell geöffneten Ordner laden. Dateien lassen sich auch über „Teilen → PS4 FTP“ an die App schicken.
- **Browser**: Webseite öffnen; Downloads (z. B. `.pkg`) werden abgefangen und **direkt per FTP auf die PS4 gestreamt**, ohne Speicher auf dem iPhone zu belegen. Den **Zielordner** wählst du vor jedem Download.
- **Direkt installieren** (optional): `.pkg`-Links an den *Remote Package Installer* der PS4 (Port 12800) schicken, dann lädt und installiert die PS4 das Paket selbst.
- **Übertragungen**: Warteschlange mit Fortschritt, Geschwindigkeit, Abbrechen und Wiederholen. Bei Abbruch wird die halbe Datei auf der PS4 gelöscht.

## Bauen

Das Xcode-Projekt wird mit [XcodeGen](https://github.com/yonaskolb/XcodeGen) erzeugt:

```bash
brew install xcodegen
xcodegen generate
open PS4FTP.xcodeproj
```

In Xcode unter *Signing & Capabilities* dein Team auswählen und auf dem iPhone starten.

**Ohne Mac:** Bei jedem Push baut GitHub Actions (`.github/workflows/build-ios.yml`) eine unsignierte `PS4FTP-unsigned.ipa`. Du findest sie im Tab *Actions* → letzter Lauf → *Artifacts*. Installieren kannst du sie mit AltStore, Sideloadly oder TrollStore.

## Einrichtung auf der PS4

1. FTP-Server starten (GoldHEN: Einstellungen → Server → FTP aktivieren, Port 2121).
2. IP der PS4 nachsehen: Einstellungen → Netzwerk → Verbindungsstatus anzeigen.
3. In der App unter *Einstellungen* IP und Port eintragen und auf *Verbindung testen* tippen. Beim ersten Mal fragt iOS nach dem Zugriff aufs **lokale Netzwerk**. Diesen erlauben.

## Hinweise

- Lass die App während einer Übertragung geöffnet. iOS hält Apps im Hintergrund nur kurz aktiv; der Bildschirm bleibt während Übertragungen an.
- Downloads mit Anmeldung oder Cookies funktionieren über den FTP-Weg, weil die App die Browser-Cookies mitschickt. Beim Remote Package Installer lädt dagegen die PS4 selbst und hat keine Cookies.
- Vorsicht beim Löschen von Systemordnern.
