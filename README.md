<p align="center">
  <img src="assets/branding/lunarleaf_logo_dark.png" alt="LunarLeaf Reader Logo" width="110" />
</p>

<h1 align="center">LunarLeaf Reader</h1>

<p align="center">
  <strong>A calm, customizable, open-source cross-platform e-book reader built with Flutter.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.44+-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-3.12+-0175C2?logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Platform-Android%20%7C%20iOS-3DDC84?logo=android&logoColor=white" alt="Platforms" />
  <img src="https://img.shields.io/badge/License-MIT-D4A359" alt="MIT License" />
  <img src="https://img.shields.io/badge/Storage-Local--First%20SQLite-6B7280" alt="Local-First" />
</p>

<p align="center">
  <a href="https://freddy777-01.github.io/lunarleaf-reader/">Website</a> ·
  <a href="https://github.com/freddy777-01/lunarleaf-reader/releases">Download APK</a> ·
  <a href="https://freddy777-01.github.io/lunarleaf-reader/privacy.html">Privacy Policy</a>
</p>

---

## Overview

**LunarLeaf Reader** is a local-first, privacy-respecting e-book reader designed for deep, comfortable reading on phones and tablets. Your library, highlights, bookmarks, and reading statistics stay strictly on your device—with optional sync to your own cloud storage and portable offline backups.

## Supported Formats

| Category | Formats |
| :--- | :--- |
| **Reflowable E-Books** | `EPUB 2 / EPUB 3`, `FB2 / FB2.ZIP`, `MOBI`, `AZW3`, `PRC` *(DRM-free)* |
| **Documents & Text** | `PDF`, `TXT` *(smart encoding + auto-chapters)*, `DOCX`, `ODT`, `HTML / MHTML`, `Markdown`, `RTF` |
| **Comics & Manga** | `CBZ` *(ZIP)*, `CBR` *(ZIP-backed)* with Manga RTL & double-page spread |

---

## Key Features

### Library & Bookshelf
- **4 Bookshelf Styles:** Handcrafted Studio Shelf, Floating Ledge, Editorial Cards, and Detailed List—plus a **Continue Reading** hero card.
- **Organization:** Custom shelves (with visual book cover pickers), tags, favorites, batch multi-select operations, instant search, and multi-criteria sorting.
- **Import & Built-in File Browser:** Single/multi-file picker, recursive folder scanner with SHA-256 duplicate detection, built-in **My Files** explorer, and **Wi-Fi Book Transfer** from any desktop browser.
- **Quick Read Mode:** Open external PDFs/EPUBs (from Downloads, Email, WhatsApp, or My Files) directly without cluttering your Shelf, Stats, Widgets, or Backups—with one-tap **Add to Shelf** inside the reader if you decide to keep it.

### Reading Experience & Customization
- **Paginated & Continuous Scroll Modes:** Screen-fitted dynamic pagination with **6 page-turn animations** (3D Page Curl, Slide, Shift, Fade, 3D Flip, None), **Dual-Page Landscape Spread**, and **Continuous Vertical Scroll** with elastic chapter-boundary loaders.
- **Full Typography & Layout:** Built-in & custom `.ttf`/`.otf` font import, font weight, line/paragraph spacing, first-line indent, hyphenation, independent margins, immersive fullscreen, and orientation lock.
- **Themes & Eye-Care:** Day, Sepia, Warm Matte Charcoal Night, Pure AMOLED Black, custom themes, paper textures, blue-light amber filter, 20-20-20 Eye-Rest reminders, and the **Lunar Lumina** edge-slide brightness/font/warmth dimmer dock.
- **6× Fullscreen Image Zoom:** Long-press any book illustration, diagram, comic page, or scanned PDF image to open a pinch-zoomable, rotatable lightbox viewer.

### Annotations, Audio & PDF Pro
- **Moon+ Style Inline Highlighting:** Long-press any text across EPUB, PDF, TXT, FB2, MOBI, and DOCX to get draggable teardrop selection handles and a 3-row floating toolbar (Highlight, Underline, Strikethrough, Squiggly, 5 colors, Copy, Note, Dictionary, Quote Card Share, Delete).
- **Dog-Ear Bookmarks & Dictionary:** Realistic folded-corner dog-ear bookmarks, offline + installed Android dictionary app lookup (`ColorDict`, `GoldenDict`, etc.), and shareable **Quote Cards**.
- **Read Aloud (TTS) & 5-Mode Auto-Scroll:** System TTS with live sentence highlighting, sleep timer, shake-to-speak, custom pronunciation rules, plus Rolling Blind, Pixel-Smooth, By-Line, By-Page, and Auto-Flip auto-scroll.
- **PDF Pro Suite:** High-speed PDFium rendering (`pdfrx`), PDF Reflow mode, smart margin auto-crop, Dark/AMOLED/Sepia/Green filters, outline/TOC detection, and thumbnail navigator.

### Stats, Privacy, Sync & Offline Backups
- **Reading Statistics:** Automatic session tracking, live WPM, daily/weekly/monthly charts, calendar heatmap, reading streaks, and daily goals.
- **Privacy & OS Integration:** PIN/Password + Biometric App Lock, hidden Private Shelf vault, Android & iOS Home Screen Widgets, and OS **Open With** file associations.
- **OPDS Net Library & Cloud Sync:** Built-in OPDS 1.2/2.0 catalog browser, plus two-way progress, shelf, tag, annotation, and stats sync via **Google Drive**, **Dropbox**, **WebDAV (Nextcloud)**, or **Local Folder (Syncthing)**.
- **Offline Backup & Restore (`.llbackup`):** Export your entire library metadata, shelves, tags, covers, progress, highlights, bookmarks, stats, themes, and settings into a portable `.llbackup` archive—save directly to Downloads or share, and restore cleanly on any device without needing cloud sign-in.

---

## Getting Started (Build from Source)

### Prerequisites
- **Flutter SDK** `3.44+` (Dart `^3.12.2`)
- **Android Studio / Android SDK** (JDK 17) for Android builds
- **Xcode** (macOS) for iOS builds

### 1. Clone & Install Dependencies
```bash
git clone https://github.com/freddy777-01/lunarleaf-reader.git
cd lunarleaf-reader
flutter pub get
```

### 2. Optional Cloud OAuth Configuration
LunarLeaf works completely offline (including local `.llbackup` backup/restore, WebDAV, OPDS, and Wi-Fi Transfer) with zero API keys.

If you want to enable **Sign in with Google Drive** or **Connect Dropbox** in your own build:
```bash
cp env/oauth.example.json env/oauth.local.json
```
Fill in your own `GOOGLE_SERVER_CLIENT_ID` and/or `DROPBOX_APP_KEY` in `env/oauth.local.json` (git-ignored) and pass it via `--dart-define-from-file`:

```bash
# Run on connected device / emulator (uses default github flavor)
flutter run --dart-define-from-file=env/oauth.local.json

# Build GitHub Direct release APK (includes SHA-256 verified in-app updater)
flutter build apk --release --flavor github --dart-define=APP_DISTRIBUTION=github --dart-define-from-file=env/oauth.local.json

# Build App Store release APK (Uptodown / Play Store — excludes REQUEST_INSTALL_PACKAGES)
flutter build apk --release --flavor store --dart-define=APP_DISTRIBUTION=store --dart-define-from-file=env/oauth.local.json
```

*(Without OAuth keys, simply run `flutter run` or `flutter build apk --release` directly.)*

### 3. Run Analysis & Tests
```bash
flutter analyze
flutter test
```

---

## Automated Releases with GitHub Actions

This repository includes ready-to-use GitHub Actions workflows:

- **CI (`.github/workflows/ci.yml`):** Automatically runs `flutter analyze` and `flutter test` on every push and pull request.
- **Release (`.github/workflows/release.yml`):** Automatically builds signed dual-channel Android APKs (**GitHub Direct** universal + split `arm64-v8a` / `armeabi-v7a` / `x86_64` with built-in SHA-256 auto-updater, plus **App Store** store-safe universal + `arm64-v8a` APKs without `REQUEST_INSTALL_PACKAGES`) along with `SHA256SUMS.txt` and publishes them to **GitHub Releases** whenever you push a version tag:
  ```bash
  git tag v1.0.0
  git push origin v1.0.0
  ```

### Optional GitHub Repository Secrets for Signed Releases
Add these under **GitHub Repo → Settings → Secrets and variables → Actions**:
- `ANDROID_KEYSTORE_BASE64` — base64-encoded contents of your `.jks` release keystore
- `ANDROID_KEYSTORE_PASSWORD` — keystore password
- `ANDROID_KEY_ALIAS` — signing key alias
- `ANDROID_KEY_PASSWORD` — key password
- `GOOGLE_SERVER_CLIENT_ID` *(optional)* — Google OAuth Web Client ID
- `DROPBOX_APP_KEY` *(optional)* — Dropbox PKCE App Key

Users can download APKs directly from **Releases** or track automatic updates using **Obtainium**.

---

## Project Structure

```text
lib/
├── app/                   # App root, navigation & lifecycle lock gate
├── core/
│   ├── constants/         # Brand identity & theme presets
│   ├── database/          # SQLite schema & typed repositories
│   ├── models/            # Book, Shelf, Tag, Bookmark, Highlight, Session
│   ├── services/          # Open-With, Home Widgets, Permissions
│   └── theme/             # Material 3 Light/Dark/AMOLED & custom theme engine
└── features/
    ├── annotations/       # Inline highlight toolbar, dictionary, quote cards
    ├── files/             # Built-in My Files browser
    ├── home/              # Navigation shell & About sheet
    ├── library/           # Bookshelf styles, import service, book details
    ├── onboarding/        # First-launch App Tour, tap-zone guide, starter EPUB
    ├── opds/              # OPDS 1.2/2.0 Net Library
    ├── privacy/           # App Lock (PIN/Biometric) & Private Shelf Vault
    ├── reader/            # Reflowable, PDF Pro, Comic readers, Quick Read, TTS
    ├── settings/          # App preferences & theme studio
    ├── stats/             # Reading analytics, heatmap, goals & streaks
    └── sync/              # Cloud Sync, Offline Backup/Restore, Wi-Fi Transfer
```

See [PLAN.md](PLAN.md) for the full feature roadmap and implementation checklist.

## Contributing

Contributions, bug reports, and pull requests are welcome! Please run `flutter analyze` and `flutter test` before opening a PR.

## License

LunarLeaf Reader is open-source software licensed under the [MIT License](LICENSE).

