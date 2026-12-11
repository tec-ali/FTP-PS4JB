# PS4 FTP – iOS App

**Made by [tec-ali](https://github.com/tec-ali)**

An iOS app (SwiftUI, iOS 16+) that connects to your PS4 over FTP (e.g. the GoldHEN FTP server). It lets you manage files on the console and send packages from the web straight to the PS4, without storing them on your phone.

The app is available in **English and German**. You can switch the language in *Settings → Language*. By default it follows the iPhone's language.

## Features

- **PS4 Files**: browse the PS4's folders, **delete** files and folders, rename them and create new folders. Quick access to `/data/pkg`, `/mnt/usb0`, `/user/app` and more.
- **Upload from iPhone**: send `.pkg` and other files from the Files app into the folder you have open. You can also share files to the app via *Share → PS4 FTP*.
- **Browser**: open any website. Downloads (e.g. `.pkg`) are intercepted and **streamed straight to the PS4 over FTP**, so nothing is stored on the phone. You choose the **destination folder** before every download.
- **Install directly on the PS4** (optional): send `.pkg` links to the PS4's *Remote Package Installer* (port 12800). The PS4 then downloads and installs the package by itself.
- **Transfers**: a queue with progress, speed, cancel and retry. If you cancel a transfer, the partial file is removed from the PS4.

## Download

Get `PS4FTP-unsigned.ipa` from the [Releases](../../releases) page. Install it with AltStore, Sideloadly or TrollStore.

## PS4 setup

1. Start the FTP server (GoldHEN: Settings → Server → enable FTP, port 2121).
2. Look up the PS4's IP address: Settings → Network → View Connection Status.
3. In the app, enter the IP and port under *Settings* and tap *Test connection*. The first time, iOS asks for access to the **local network**. Allow it.

## Building

The Xcode project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen generate
open PS4FTP.xcodeproj
```

**Without a Mac:** GitHub Actions (`.github/workflows/build-ios.yml`) builds an unsigned IPA on every push. When you publish a release with a tag that starts with `v` (e.g. `v1.1.0`), the IPA is attached to that release automatically.

## Notes

- Keep the app open while a transfer is running. iOS only keeps apps active in the background for a short time. The screen stays on during transfers.
- FTP downloads from the browser also work on sites that need a login, because the app sends the browser's cookies along. With the Remote Package Installer, the PS4 downloads the file itself and has no cookies.
- Be careful when deleting system folders.

## Credits

Developed by **[tec-ali](https://github.com/tec-ali)**.
