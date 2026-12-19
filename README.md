<p align="center">
  <img src="assets/branding/cull_icon.png" alt="Cull Logo" width="96" height="96" />
</p>

<h1 align="center">Cull</h1>

<p align="center">
  <strong>Offline-first, ad-free, gamified Android gallery cleaner with on-device AI scoring and one-tap batch Recycle Bin.</strong>
</p>

<p align="center">
  <a href="https://github.com/kumarsujita6/cull/actions/workflows/build_apk.yml">
    <img src="https://github.com/kumarsujita6/cull/actions/workflows/build_apk.yml/badge.svg" alt="Build Android APK" />
  </a>
  <a href="https://github.com/kumarsujita6/cull/releases/latest">
    <img src="https://img.shields.io/github/v/release/kumarsujita6/cull?color=30D158" alt="Latest Release" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-F5F5F7" alt="MIT License" />
  </a>
  <img src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Android-8.0%2B%20(API%2026%2B)-3DDC84?logo=android&logoColor=white" alt="Android 8.0+" />
  <img src="https://img.shields.io/badge/Network-100%25%20Offline-000000" alt="100% Offline" />
</p>

---

## Why Cull?

| Guarantee | What It Means |
| :--- | :--- |
| **100% Offline** | Zero `INTERNET` permission in the main manifest. No cloud uploads, no analytics, no accounts. |
| **Zero Ads or Paywalls** | Open-source under MIT. No subscriptions, no nags, no dark patterns. |
| **One-Tap Batch Recycle Bin** | Never triggers Android's delete popup per photo. Stage junk in the Trash Tray and move everything to Android's 30-day Recycle Bin in a **single native `MediaStore.createTrashRequest` call**. |
| **AMOLED Minimal Craft** | True pitch-black `#000000` background, `#121214` elevated surfaces, `1px #242428` borders, crisp haptics. |

## 4 Cleanup Modes

Switch instantaneously from the top studio bar:

| Mode | Best For | Controls |
| :--- | :--- | :--- |
| **Light Table** *(default)* | Careful photo curation | Full-bleed darkroom viewport, **Filmstrip Scrubber Dock**, magnetic flick **UP** to Vault (Keep) or **DOWN** into the glowing Incinerator Dock (Trash Tray). |
| **Pop Grid** | Arcade speed triage | 2x2 grid — tap junk to pop, then **Incinerate X & Vault Rest** (or Vault All 4) in one tap. |
| **Burst Showdown** | Bursts & duplicates | 1-vs-Many comparison highlighting AI's **Best Pick** crown. Keep winners and stage every sibling in one tap. |
| **Boss Fight** | Heavy videos & large files | Storage Boss HP bar (up to `500 MB`) drained by staging heavy hitters and large videos. |

Earn **Storage Ranks** (`Clutter Scout` → `Shutter Sifter` → `Storage Sniper` → `Byte Hunter` → `Archive Architect` → `Gallery Zen Master`), build **daily cleanup streaks**, and chase fast-decision **combo multipliers** (`3x`, `5x`, `10x`, `20x`).

## On-Device Intelligence

- **Tier 1 Pure-Dart Math Engine** (`Isolate.run`, `256x256` thumbnails, batches of 25 with `16ms` yields):
  - **Center-60% Laplacian Blur** (skips Portrait Mode bokeh edges and screenshots).
  - **Exposure & Pocket-Shot Detection** (dark pocket shots, overexposed frames, flat frames).
  - **64-bit dHash Clustering** (crowns 1 `Best Pick` per 20s burst; flags cross-time exact duplicates as `Duplicate · Copy X/Y`).
  - **Folder, Age & Heavy-File Heuristics** (old screenshots > 30d, WhatsApp/Telegram, Downloads, heavy files > 8 MB images / > 50 MB videos).
- **Tier 2 Lazy On-Device ML Kit Enricher** (optional Settings toggle, next 25 unreviewed cards):
  - **Face, Smile & Blink Detection** (`google_mlkit_face_detection`).
  - **Anti-Regret Document Shield vs. Ephemeral Junk OCR** (`google_mlkit_text_recognition` + pure-Dart regex classifier) protecting IDs, invoices, and certificates while flagging OTPs, UPI refs, and delivery screenshots.
- **Quick Sweep (Safe Staging Only)**: Appears when 3+ unreviewed items score `>= 80`. Stages them safely into the Trash Tray for review and rescue before deletion.

## Download & Install

Grab the latest signed APK from [**GitHub Releases**](https://github.com/kumarsujita6/cull/releases/latest):

| File | Recommended For |
| :--- | :--- |
| `cull-vX.Y.Z-arm64-v8a-release.apk` | **Recommended** — smaller download for modern 64-bit Android phones. |
| `cull-vX.Y.Z-universal-release.apk` | Fallback for older 32-bit or x86 Android devices. |
| `*.sha256` | SHA-256 checksums to verify integrity before installing. |

> Android's native `MediaStore.createTrashRequest` (30-day Recycle Bin) requires **Android 11 (API 30+)**. On Android 8–10, Cull safely retains staged items in the Trash Tray and displays a notice.

## Architecture & Privacy Audit

```text
lib/
  main.dart
  core/
    theme/app_theme.dart
    utils/byte_formatter.dart
    utils/rank_calculator.dart       # Pure-Dart Storage Ranks
  intelligence/
    models/                          # Pure-Dart models (AnalysisResult, CullBadge)
    math/                            # Pure-Dart math (dHash, Laplacian, exposure, bursts, OCR, scoring)
    workers/                         # Isolate worker, lazy ML Kit provider, incremental indexer
  data/
    models/                          # MediaItem, ReviewStatus, SessionSummary, ProgressionStats
    repositories/                    # GalleryRepository (LRU-capped), ReviewDatabase (SQLite v3)
  features/
    onboarding/permission_screen.dart
    deck/
      deck_controller.dart           # 4-mode state machine + authoritative _reviewedIds guard
      deck_screen.dart
      widgets/                       # LightTableView, PopGridView, BurstShowdownView, MediaThumbnail, Zoom, AlbumPicker
    tray/                            # TrashTrayScreen, RoundCompleteSheet
    settings/                        # SettingsSheet (Rank, Streak, Combo, ML Boost, Re-index, Reset)
```

Verify zero network permissions in [android/app/src/main/AndroidManifest.xml](android/app/src/main/AndroidManifest.xml). See [SECURITY.md](SECURITY.md) for full details.

## Local Development

```bash
flutter pub get
flutter analyze --fatal-warnings
flutter test
flutter build apk --debug
```

### Zero-Tag Auto-Release CI

GitHub Actions (`.github/workflows/build_apk.yml`) builds and publishes releases automatically from `pubspec.yaml`:

- **Pushing to `main` without changing `version:`**: Runs `flutter analyze --fatal-warnings`, `flutter test`, builds APKs, and uploads CI artifacts only (skips duplicate release creation).
- **Bumping `version:` in `pubspec.yaml`** (plus a matching `## [X.Y.Z] - YYYY-MM-DD — Subtitle` section in `CHANGELOG.md`) **and pushing to `main`**: Automatically creates the `vX.Y.Z` Git tag and publishes a named signed GitHub Release with `arm64-v8a` + `universal` APKs and `.sha256` checksums in one run.

Required repository secrets for signed releases:

| Secret | Purpose |
| :--- | :--- |
| `KEYSTORE_BASE64` | Base64-encoded upload keystore (`.jks`) |
| `KEYSTORE_PASSWORD` | Keystore password |
| `KEY_ALIAS` | Key alias inside the keystore |
| `KEY_PASSWORD` | Private key password |

## Contributing & License

Contributions are welcome — read [CONTRIBUTING.md](CONTRIBUTING.md) first. Released under the [MIT License](LICENSE).
