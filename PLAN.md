# LunarLeaf Reader (`LunarLeaf`) — Moon+ Reader Pro Feature Plan

A full-featured, cross-platform (Android & iOS) mobile e-book reader built with **Flutter**, designed to match and encompass every capability of **Moon+ Reader Pro / Premium**.

> **Progress Convention:** Each feature is tracked with a checkbox. Once a feature is implemented and verified, it is marked with a tick (`[x]`).

---

## Phase 0: App Branding, Logo & Project Foundation

- [x] **App Logo & Brand Identity** — Original LunarLeaf leaf-page + full-moon emblem in Light & Dark Mode variants (`assets/branding/lunarleaf_logo_dark.png`, `lunarleaf_logo_light.png`), native Android/iOS launcher icons, theme-reactive `LunarLeafLogo` widget, and brand palette
- [x] **Flutter Project Scaffold** — Clean Flutter project setup (`mobile_book_reader`) with Android & iOS targets, feature-first folder architecture, routing, state management, and core dependencies
- [x] **Core Local Database** — SQLite persistence layer for books, shelves, tags, reading progress, bookmarks, highlights, annotations, reading sessions, and custom themes
- [x] **App Theme System** — Material 3 Light, Dark, and Pure AMOLED Black app themes with customizable accent color picker persisted in SQLite, defaulting to Follow System + Moon Gold

---

## Phase 1: Library, Bookshelf & File Management

- [x] **Bookshelf Views** — Toggle between Bookshelf Grid (classic wood/clean/card shelf styles) and Detailed List view
- [x] **Continue Reading Banner** — Quick-resume hero card showing current book cover, chapter, progress percentage, and last-read timestamp
- [x] **Cover Extraction & Management** — Automatic cover extraction from EPUB, PDF (page 1), CBZ (image 1), FB2, styled fallback typography covers, and custom cover picker
- [x] **Shelves, Tags & Favorites** — Create/rename/delete custom shelves, assign multiple tags, mark Favorites, and filter by Reading / Unread / Finished
- [x] **Sorting & Instant Search** — Sort by Recently Read, Date Added, Title, Author, Progress, File Size; search by title, author, series, tags, or filename
- [x] **Book Details & Metadata Editor** — View and edit Title, Author, Series, Description, Publisher, Language, Tags, Rating, and Cover image
- [x] **File Import & Folder Scanner** — Single/multi-file picker plus recursive local directory scanning with format filtering and duplicate detection
- [x] **Built-in "My Files" Browser** — Local file explorer inside the app with pinned book folders and quick-import actions
- [x] **Batch Library Operations** — Multi-select mode to move books to shelves, tag, mark read/unread, or remove from library/disk

---

## Phase 2: Multi-Format Document Engine

- [x] **EPUB 2 & EPUB 3 Engine** — Full chapter parsing, nested TOC (NCX & Nav), inline images, CSS/rich-text styling, internal links, pop-up footnotes, and RTL text support
- [x] **TXT Engine** — Smart text encoding detection (UTF-8, UTF-16 LE/BE, Latin-1, Windows-1252), regex-based automatic chapter detection, and paragraph reformatting
- [x] **PDF Engine** — High-speed PDFium rendering (`pdfrx`), pinch-to-zoom, page thumbnails, document outline/TOC, text selection, copy, and full-text search
- [x] **Comic Reader (CBZ / ZIP & CBR / RAR)** — Smooth image archive streaming with natural page sorting, manga right-to-left reading direction, double-page spread, fit-width / fit-height / contain zoom, thumbnails, and RAR signature detection *(ZIP-based `.cbr` opens directly; proprietary RAR requires native unrar plugin)*
- [x] **FB2 & FB2.ZIP Engine** — FictionBook XML parser supporting metadata, embedded cover/images, chapters, epigraphs/poems, and pop-up footnotes
- [x] **HTML / MHTML / Markdown / RTF Engine** — Clean rich-text parsing (including MHTML MIME/quoted-printable & RTF control-word/Unicode decoding) and reflowable rendering
- [x] **MOBI / AZW3 / PRC (DRM-free) & DOCX / ODT Engine** — Pure-Dart parsers for DRM-free PalmDOC/LZ77 MOBI/AZW3/PRC e-books and DOCX/ODT word processor documents

---

## Phase 3: Core Reading Experience & Moon+ Visual Customization

- [x] **Pagination & Vertical Scroll Modes** — Accurate screen-fitted pagination recalculated dynamically on typography/viewport changes, plus seamless vertical scrolling
- [x] **Dual-Page Landscape Mode** — Two-column book spread layout for tablets and landscape phone orientation
- [x] **Page-Turn Animations** — Real 3D Page Curl, Slide, Shift, Fade, Flip, and None with configurable animation speed and turn direction
- [x] **Full Typography Controls** — Built-in & custom `.ttf`/`.otf` font import, font size, font weight/boldness, italic toggle, line spacing, paragraph spacing, first-line indent, letter/word spacing, text alignment (Justify/Left/Center), and hyphenation
- [x] **Layout & Margin Controls** — Independent Left, Right, Top, and Bottom margins, immersive fullscreen mode, and orientation lock (Auto / Portrait / Landscape)
- [x] **Reading Themes & Custom Theme Builder** — Built-in presets (Day, Night, Sepia, Warm Paper, Eye-Care Green, AMOLED Black) plus custom text/background/link colors, paper texture backgrounds, and theme preset save/import/export
- [x] **Blue-Light Filter & Day/Night Switch** — Adjustable warm amber blue-light filter overlay (up to 95%) and instant Day/Night toggle with optional schedule
- [x] **Customizable Mini Status Bar** — Configurable top/bottom bar displaying clock, chapter name, book %, chapter pages, total pages, progress line, and estimated reading time
- [x] **In-Book Navigation & Search** — Nested Table of Contents drawer, chapter/page progress scrubber, Go-to-Page/Percentage dialog, reading history back/forward stack, and full-book search with highlighted snippets

---

## Phase 4: Controls, Tap Zones, Gestures & Ergonomics

- [x] **Customizable 9-Zone Tap Grid** — Assign any reader command (Next/Prev page, Menu, Bookmark, Day/Night, TOC, Search, Display, Controls, Fullscreen, Brightness, Font Size, History Back) to each of the 9 screen zones with 4 quick presets
- [x] **Edge Slide Gestures** — Left-edge vertical drag for brightness (including ultra-dim software overlay below OS minimum) and right-edge drag for font size or blue-light filter with live HUD readout
- [x] **Swipe & Multi-Touch Gestures** — Configurable horizontal/vertical swipes and two-finger pinch-to-zoom font resizing
- [x] **Hardware Key Support** — Native Android Volume Up/Down & Camera key page turning plus Bluetooth page-turner / keyboard / media remote key bindings
- [x] **Screen & Eye-Care Ergonomics** — Configurable keep-screen-on timer (`FLAG_KEEP_SCREEN_ON`) and periodic eye-rest reminder alerts with snooze

---

## Phase 5: Bookmarks, Highlights, Annotations & Lookup Tools

- [x] **Quick Bookmarks** — One-tap bookmarking with subtle dog-ear corner indicator and per-book Bookmark manager (edit/rename, note, jump, delete)
- [x] **Multi-Color Highlights & Underlines** — Select text to apply Yellow, Green, Blue, Pink, Purple highlights, plus Underline, Strikethrough, and Squiggly styles rendered inline
- [x] **Notes & Annotations Manager** — Attach rich notes to any highlight; browse, filter by color, edit, and search annotations per book or across the entire library
- [x] **Export & Share Annotations** — Export highlights and notes to Markdown, Plain Text, HTML, or JSON via the OS share sheet
- [x] **Dictionary, Translation & Web Lookup** — Instant popup lookup for Dictionary (inline definition + Wiktionary), Wikipedia, Google Translate, Web Search, and custom URL lookup templates directly from selected text
- [x] **Quote Card Image Generator** — Share highlighted passages as stylized quote cards (5 visual card themes + PNG rendering) with book metadata and LunarLeaf branding

---

## Phase 6: PDF Pro Suite

- [x] **PDF Reflow Mode** — Extract and reflow PDF text into customizable pages with font scaling, line spacing, and 5 reading themes (Day, Sepia, Green, Night, AMOLED)
- [x] **Smart Margin Auto-Crop** — Automatic whitespace trimming from page text bounds plus manual per-page or odd/even margin cropping
- [x] **PDF Dark & Sepia Modes** — Smooth Dark Invert, AMOLED Dark, Sepia, and Eye-Care Green color filters for comfortable PDF reading
- [x] **PDF Annotations & Markup** — Freehand ink drawing, highlights, underlines, strikethroughs, shapes (rectangle/circle), text boxes, sticky notes, eraser, undo, and per-book SQLite persistence
- [x] **PDF Interactive Forms & Thumbnail Grid** — Interactive fillable text & checkbox field overlay and visual multi-page thumbnail navigator with annotation badges and "Annotated Only" filter

---

## Phase 7: Auto-Scroll & Text-to-Speech (TTS / Read Aloud)

- [x] **5-Mode Auto-Scroll Engine** — Rolling Blind, Pixel-by-Pixel smooth scroll, By-Line, By-Page, and Auto-Flip modes with live speed slider, mode switcher, and pause/resume pill
- [x] **Text-to-Speech (TTS) Engine** — System TTS integration (`flutter_tts`) with language/voice selection, speed & pitch sliders, synchronized sentence highlighting, auto page/chapter turning, and sleep timer with countdown
- [x] **Shake-to-Speak & Media Controls** — Native Android accelerometer shake gesture to start/pause reading, iOS/Android playback audio config, and Bluetooth/wired headset play/pause/skip button support
- [x] **TTS Pronunciation Rules** — Custom regex / word-replacement dictionary (with case sensitivity & enable toggles) applied before speech synthesis and persisted in SQLite

---

## Phase 8: Reading Statistics, Goals & Insights

- [x] **Automatic Session Tracking** — Track active reading duration, pages turned, words read, and live reading speed (WPM) with idle detection
- [x] **Reading Analytics Dashboard** — Daily, weekly, and monthly reading charts, GitHub-style reading calendar heatmap, total books finished, and current/longest streaks
- [x] **Per-Book Statistics** — Time invested, average speed, completion date, and dynamic time-remaining estimates
- [x] **Daily Reading Goals** — Configurable daily time/page goals with gentle daily reminders

---

## Phase 9: Cloud Sync, OPDS Catalogs & Backup / Restore

- [x] **OPDS 1.2 / 2.0 Net Library** — Built-in catalog browser (preloaded with Project Gutenberg, Standard Ebooks, Feedbooks) plus custom OPDS feeds with Basic Auth, search, and direct download
- [x] **Cloud Storage & Position Sync** — WebDAV (Nextcloud, Synology, etc.), Google Drive, Dropbox, and Local Folder (Syncthing) integration to browse cloud books and sync reading position, bookmarks, and highlights across devices
- [x] **One-Tap Cloud OAuth Sign-In (Google Drive & Dropbox)** — Replace manual OAuth bearer token entry with normal-user native "Sign in with Google" (`google_sign_in`) and "Connect Dropbox" (OAuth 2.0 PKCE + deep-link redirect) with automatic background token refresh
- [x] **Backup & Restore Archive** — One-tap export/import of a complete backup archive (library metadata, reading progress, bookmarks, highlights, themes, settings, statistics)
- [x] **Wi-Fi Book Transfer** — Built-in local HTTP upload server to transfer e-books wirelessly from any desktop browser on the same network

---

## Phase 10: Pro Polish, Privacy, Widgets & Release Readiness

- [x] **App Lock & Private Shelf** — PIN/Password and Biometric (Fingerprint / Face ID) app lock plus a hidden password-protected shelf
- [x] **Home Screen Widgets** — Android & iOS home-screen widgets for Recent Books quick-launch and Daily Reading Streak
- [x] **OS Open-With Integration** — Register file associations so tapping an EPUB, PDF, TXT, or CBZ in Files/Downloads/Email opens directly in LunarLeaf Reader
- [x] **Quality Assurance & Release Builds** — Unit, widget, and integration tests, 60/120fps performance profiling, and verified Android & iOS builds

---

## Phase 11: First-Launch Onboarding Tour, Tap-Zone Guide & Bundled Sample Book

- [x] **First-Launch App Tour** — Interactive multi-step onboarding walkthrough on first install (with always-available Skip button and replay option in Settings) covering supported formats, reading modes, highlights & selection pointers, TTS/Auto-Scroll, eye-care, stats, and cloud/OPDS features
- [x] **First-Open Reader Tap-Zone & Gesture Overlay** — Semi-transparent 3×3 screen tap-zone map and edge-slide/book-open swipe hints shown the very first time a user opens a book (dismissible with "Got it" or "Skip" and re-accessible anytime from Controls)
- [x] **Bundled Starter Sample Book** — Preloaded multi-chapter starter EPUB (interactive LunarLeaf Reader Guide & classic short stories with cover art, headings, inline illustration, and interactive pop-up footnotes) automatically added to the Shelf on first launch so users can start reading immediately

---

## Phase 12: Quick Read Mode (Untracked Document Reading)

- [x] **Ephemeral Quick Read Mode** — Open PDF, EPUB, TXT, DOCX, FB2, MOBI, and Comic files directly in the reader without adding them to the Shelf database, Continue Reading card, Home Widgets, Reading Statistics, or Backups/Cloud Sync
- [x] **OS "Open With" & My Files Quick Read Integration** — Open unimported external files (from Files, Downloads, WhatsApp, Email) and unimported rows in My Files directly in Quick Read by default (while already-imported books still open with full tracking), plus a one-tap **Add to Shelf** button inside the reader bar to keep & track the document anytime
- [x] **External File Behavior Setting** — Add a Settings toggle ("Auto-add external files to Shelf", default OFF = Quick Read) for users who prefer automatic library import on every external open

---

## Phase 13: Cloud Book Upload & Dedicated Drive Folder Backup *(Planned)*

- [ ] **Dedicated `LunarLeaf` Folder on Google Drive** — Automatically create and use a dedicated `LunarLeaf` folder inside Google Drive (under the safe `drive.file` scope) for `lunarleaf_sync_v1.json`, uploaded e-books, and cloud backups, and open that folder by default in **Browse Books**
- [ ] **Upload Books to Cloud** — Add an **Upload to Cloud** action (from Book Details, Shelf batch actions, and Cloud Browser) so users can push `.epub`/`.pdf`/`.cbz`/etc. files from LunarLeaf into their connected Google Drive, Dropbox, WebDAV, or Local Folder—making them visible and re-downloadable via **Browse Books** even after reinstalling
- [ ] **One-Tap Cloud Backup & Restore (`.llbackup`)** — Allow uploading and restoring full `.llbackup` library archives (shelves, tags, covers, stats, themes, annotations, and settings) directly to/from the connected cloud folder without manual file picking

---

## Phase 14: Zero-Knowledge Encrypted Firebase Cloud Sync *(Later Release)*

- [ ] **Firebase Auth (Email & Password)** — Cross-store, Google-Play-Services-free user accounts for syncing metadata across Android (any store) and iOS
- [ ] **Client-Side Zero-Knowledge E2EE (`PBKDF2 / Argon2id` + `AES-256-GCM`)** — Derive encryption keys strictly on-device from a user Sync Passphrase / Recovery Key (cached in Android Keystore / iOS Keychain) and compress + encrypt snapshots locally before upload so neither the server nor admins can read user data
- [ ] **Chunked Encrypted Firestore Sync** — Store opaque gzipped+encrypted metadata blobs (`progress_shelves`, `annotations`, `stats`) under strict `request.auth.uid == uid` Firestore Security Rules and merge seamlessly via `CloudSyncService`

---

## Feature Improvement Plan *(Post-v1.0 Enhancements)*

A running backlog of UX refinements and quality-of-life upgrades to ship across `v1.1+` updates.

- [x] **Dual-Flavor (`github` + `store`) Built-In App Updater** — Separate `github` (self-updating APK with `REQUEST_INSTALL_PACKAGES`, ABI matching, `SHA256SUMS.txt` verification, streaming download progress, and 1-tap `FileProvider` installer) and `store` (store-safe Uptodown/Play Store APK with zero install-packages permission) flavors sharing the same app ID and signing key, with daily auto-check, Skip Version, About/Settings triggers, and automated dual-APK GitHub Actions releases
- [ ] **Re-Read Tracking & Completion History** — Add a `read_count` counter and completion history log per book, plus a **"Read Again"** action in Book Details that starts a fresh pass from 0% without losing previous completions (keeps the book counted in "Books Finished", displays a `Re-reading · Finished N×` badge, and syncs across `.llbackup` & Cloud Sync)
- [ ] **Direct "Add / Manage Books" Inside Custom Shelves** — Expose a persistent **Add Books** button while viewing any non-empty custom shelf (and in the shelf chip long-press menu) to open the cover-equipped **"Books in `<Shelf>`"** picker anytime, plus automatically offer/assign newly imported files into the currently open shelf


