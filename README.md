<p align="center">
  <img src="assets/branding/cull_icon.png" alt="Cull Logo" width="96" height="96" />
</p>

<h1 align="center">Cull</h1>

<p align="center">
  <strong>Offline-first, ad-free, gamified Android gallery cleaner with on-device MobileNetV3 Neural Auto-Pilot, crisp orientation-aware HD previews, and one-tap batch Recycle Bin.</strong>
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
| **100% Offline** | Zero `INTERNET` permission in the main manifest. Every neural embedding, label, OCR check, and preference weight runs strictly on-device. No cloud uploads, no analytics, no accounts. |
| **Zero Ads or Paywalls** | Open-source under MIT. No subscriptions, no nags, no dark patterns. |
| **One-Tap Batch Recycle Bin** | Never silently deletes and never triggers per-photo OS popups. Auto-Pilot and every cleanup mode route through Android's **single native `MediaStore.createTrashRequest` call** (30-day Recycle Bin). |
| **Crisp Orientation-Aware HD** | 3-tier isolated LRU cache (`micro`, `grid`, `preview`) keeps tall screenshots (e.g., `1080x2241`) razor-sharp with zero-flicker progressive swapping. |
| **AMOLED Minimal Craft** | True pitch-black `#000000` background, `#121214` elevated surfaces, `1px #242428` borders, crisp haptics. |

## 5 Cleanup Modes

Switch instantaneously from the top studio bar (`Auto-Pilot | Light Table | Pop Grid | Showdown | Boss Fight`):

| Mode | Best For | Controls |
| :--- | :--- | :--- |
| **Auto-Pilot** | One-tap AI cleanup | AI pre-sorts **Safe Auto-Clean** (pre-checked), **Smart Suggestions** (unchecked with `Select All / Clear`), and **Protected Vault** (`Documents, Portraits, Pets`). Tap to rescue (teaches AI!), long-press for HD zoom, then **Confirm & Recycle** in one tap. |
| **Light Table** | Careful photo curation | Full-bleed orientation-aware HD viewport, **Filmstrip Scrubber Dock**, magnetic flick **UP** to Vault (Keep) or **DOWN** into the glowing Incinerator Dock (Trash Tray). |
| **Pop Grid** | Arcade speed triage | Sharp `600x600` 2x2 grid — tap junk to pop, then **Incinerate X & Vault Rest** (or Vault All 4) in one tap. |
| **Burst Showdown** | Bursts & duplicates | 1-vs-Many comparison highlighting AI's **Best Pick** crown. Keep winners and stage every sibling in one tap. |
| **Boss Fight** | Heavy videos & large files | Storage Boss HP bar (up to `500 MB`) drained by staging heavy hitters and large videos. |

Earn **Storage Ranks** (`Clutter Scout` → `Shutter Sifter` → `Storage Sniper` → `Byte Hunter` → `Archive Architect` → `Gallery Zen Master`), build **daily cleanup streaks**, and chase fast-decision **combo multipliers** (`3x`, `5x`, `10x`, `20x`).

## On-Device Neural AI Engine

- **Tier 1 Pure-Dart Math Engine** (`Isolate.run`, `256x256` micro thumbnails, batches of 25 with `16ms` yields):
  - **Center-60% Laplacian Blur** (skips Portrait Mode bokeh edges and screenshots).
  - **Exposure & Pocket-Shot Detection** (dark pocket shots, overexposed frames, flat frames).
  - **64-bit dHash Clustering** (crowns 1 `Best Pick` per 20s burst; flags cross-time exact duplicates as `Duplicate · Copy X/Y`).
  - **Folder, Age & Heavy-File Heuristics** (old screenshots > 30d, WhatsApp/Telegram, Downloads, heavy files > 8 MB images / > 50 MB videos).
- **Tier 2 Lazy On-Device ML Kit Enricher** (next 25 unreviewed cards, optional Settings toggle):
  - **Face, Smile & Blink Detection** (`google_mlkit_face_detection`).
  - **Anti-Regret Document Shield vs. Ephemeral Junk OCR** (`google_mlkit_text_recognition` + pure-Dart regex classifier) protecting IDs, invoices, and certificates while flagging OTPs, UPI refs, and delivery screenshots.
  - **Offline Scene Image Labeling** (`google_mlkit_image_labeling`, threshold `0.65`, top 5 labels) protecting pets (`Pet Memory`, `-25`) and scenic/life moments (`-15`).
- **MobileNetV3-Small Neural Embeddings** (`tflite_flutter` / LiteRT `IsolateInterpreter`, `assets/models/mobilenet_v3_small.tflite`, `3.93 MB`, uncompressed):
  - Extracts unit-normalized `1024`-dim embeddings quantized to compact `Int8List` BLOBs (~1 KB/photo) in throttled batches of 10 with `24ms` yields.
  - Falls back gracefully to a pure-Dart 64-dim HSV `ColorGridDescriptor` on unusual devices without crashing.
  - **Cross-Angle Lookalike Clustering**: Groups re-cropped copies and multi-angle shots (`cosine >= 0.88` within 24h, `>= 0.92` any time, `>= 0.83` within 15m), crowns 1 Best Shot, and tags siblings `Weaker Angle`.
- **Meme & WhatsApp Forward Detector**: Combines clutter labels, folder priors, and forwarded greeting phrases (`Good Morning`, `Forwarded`, `Share with`, etc.). **Anti-Regret Document Shield ALWAYS forces `memeScore = 0.0`.**
- **Personal Adaptive Learner (`user_preference_weights`)**: Learns privately on-device from your rescues (`-3.0`) and manual trashes (`+2.5`), bounded strictly to `[-25, +25]`, and **never** overrides `Possible Document`. Inspect or reset anytime in Settings.

## Crisp Orientation-Aware HD Viewport & Progressive Cache

Every image request is isolated strictly by `(mediaId, ImageTier)` in a pure-Dart bounded LRU cache:

| Tier | Resolution & Quality | LRU Max | Used In |
| :--- | :--- | :--- | :--- |
| `micro` | `256x256` (q75) | 80 | Filmstrip scrubber, 3-col Auto-Pilot & Trash Tray grids, Tier 1 AI math |
| `grid` | `600x600` (q85) | 24 | 2x2 Pop Grid & Burst Showdown comparison cards |
| `preview` | `1440x2560` portrait/square or `2560x1440` landscape (q92) | 10 | Light Table, Boss Fight, and pinch-to-zoom modal fallback |

Light Table and Boss Fight paint already-cached `micro` bytes immediately while HD `preview` loads asynchronously with request-token stale-frame guards, `gaplessPlayback: true`, `FilterQuality.medium`, and lookahead preloading (`preview` current + next 3, `micro` filmstrip window).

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
assets/
  models/mobilenet_v3_small.tflite   # Bundled Google MediaPipe embedder (3.93 MB, TFL3 verified)
lib/
  main.dart
  core/
    cache/tiered_image_cache.dart    # Pure-Dart (mediaId, ImageTier) LRU cache & orientation helper
    theme/app_theme.dart
    utils/byte_formatter.dart
    utils/rank_calculator.dart       # Pure-Dart Storage Ranks
  intelligence/
    models/                          # Pure-Dart models (AnalysisResult, CullBadge, AutopilotPlan, PreferenceWeight)
    math/                            # Pure-Dart math (vector, color grid, semantic clusterer, meme, adaptive learner, bucketer, dHash, Laplacian, exposure, bursts, OCR, scoring)
    workers/                         # TFLite IsolateInterpreter, ML Kit (Face/OCR/Labeler), Tier 1 isolate, GalleryIndexer
  data/
    models/                          # ImageTier, MediaItem, ReviewStatus, SessionSummary, ProgressionStats
    repositories/                    # GalleryRepository (tier-aware LRU), ReviewDatabase (SQLite v4)
  features/
    autopilot/                       # Auto-Pilot Confirm & Delete Dashboard, Bucket Cards, Protected Vault Sheet
    onboarding/permission_screen.dart
    deck/                            # 5-mode DeckController (+ _reviewedIds guard), DeckScreen, LightTable, PopGrid, Showdown, Zoom
    tray/                            # TrashTrayScreen, RoundCompleteSheet
    settings/                        # SettingsSheet (Rank, Streak, Combo, ML/Neural toggles, Personal AI Insights, Re-index, Reset)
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
