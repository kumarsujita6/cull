# Changelog

All notable changes to **Cull** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.0] - 2026-12-19 — Auto-Pilot Neural AI & Crisp HD Viewport

### Added
- **Auto-Pilot Confirm & Delete Dashboard** (new 1st tab in the studio mode switcher):
  - **Zone 1 — Safe Auto-Clean**: Pre-checks high-confidence junk (`cullScore >= 90`, pocket shots, exact duplicates, burst runner-ups, expired OTP/UPI > 7d) grouped into 3-column thumbnail cards.
  - **Zone 2 — Smart Suggestions**: Unchecked by default for full user control — weaker lookalike angles (`Best Shot kept ✓`), WhatsApp memes & forwards, eyes closed, and old screenshots, each with a 1-tap `Select All / Clear` toggle.
  - **Zone 3 — Protected Vault**: Locks documents, portraits, pets, and best picks safe with a dedicated modal inspector (`ProtectedVaultSheet`).
  - **Safe Batch Commit**: Confirming routes through Cull's single native Android `MediaStore.createTrashRequest` batch Recycle Bin call (plus `Review in Tray`), preserving staged items safely if cancelled.
  - **Live Neural Progress**: Hairline progress bar with Pause/Resume controls so you can review ready buckets without waiting for 100%.
- **MobileNetV3-Small Neural Embeddings (Offline TFLite / LiteRT)**:
  - Bundled verified `assets/models/mobilenet_v3_small.tflite` (`3.93 MB`, `[1, 224, 224, 3]` → `[1, 1024]`, uncompressed via `noCompress`), executed off-thread via `IsolateInterpreter` with dynamic tensor inspection and pure-Dart 64-dim HSV `ColorGridDescriptor` graceful fallback.
  - Quantized `Int8List` vectors stored permanently in SQLite v4 (`embedding_vec BLOB`) in throttled batches of 10 with `24ms` yields.
- **Cross-Angle Semantic Lookalike Clustering**: Union-Find cosine clustering (`>= 0.88` within 24h, `>= 0.92` any time, `>= 0.83` within 15m) crowning 1 Best Shot per cluster and labeling weaker angles `Weaker Angle`.
- **Offline ML Kit Image Labeling & Meme/Forward Detector**: Extracts top 5 scene labels (`confidenceThreshold: 0.65`) to shield pets (`Pet Memory`, `-25`) and scenic/life moments (`-15`) while catching WhatsApp/Telegram memes & forwarded greeting posters (`Meme / Forward`, `+32`). Anti-Regret Document Shield ALWAYS forces `memeScore = 0.0`.
- **On-Device Personal Adaptive Learning (`user_preference_weights`)**: Learns privately from rescues (`-3.0`) and manual trashes (`+2.5`) bounded to `[-25, +25]`, never overriding `Possible Document`. Includes **Personal AI Insights** and **Reset** inside Settings.
- **SQLite Schema v3 → v4 Migration**: Safely adds neural embedding, semantic clustering, scene label, meme score, personal delta, and AI zone columns plus `user_preference_weights`, preserving all prior v1–v3 data.
- **Settings AI Controls**: Added `Neural Lookalike Embeddings (MobileNetV3)` toggle, live `AI Engine` status indicator, and `Personal AI Insights` card.

### Fixed
- **Blurry photo & tall screenshot rendering**: Introduced an explicit 3-tier isolated LRU image cache (`micro` 256×256 q75 max 80, `grid` 600×600 q85 max 24, `preview` orientation-aware `1440×2560` portrait / `2560×1440` landscape q92 max 10) keyed strictly by `(mediaId, ImageTier)`.
- **Zero-flicker progressive swapping & scrub safety**: Light Table, Boss Fight, and Zoom Modal paint cached `micro` placeholders instantly while HD `preview` loads asynchronously with request-token stale-frame guards, `gaplessPlayback: true`, `FilterQuality.medium`, and lookahead preloading (`preview` current + next 3, `micro` filmstrip window).

### Changed
- Added `androidResources.noCompress` for `.tflite`/`.lite` assets and R8/ProGuard keep rules for TensorFlow Lite & LiteRT.
- Updated `CullBadge` priority order to include `weakerLookalike`, `memeOrForward`, and `petMemory`.

## [0.3.0] - 2026-12-19 — Light Table, Pop Grid & Burst Showdown

### Added
- **4-Mode Gamified Cleanup Studio** replacing generic tilted swipe cards:
  - **Light Table**: Full-bleed darkroom viewport with interactive Filmstrip Scrubber Dock and vertical magnetic flick (`up` = Vault/Keep, `down` = Incinerate/Trash Tray).
  - **Pop Grid**: Arcade 2x2 speed triage — tap junk to pop, then incinerate popped photos and vault the rest in one tap.
  - **Burst Showdown**: Dedicated 1-vs-Many comparison view for burst shots and duplicate clusters with AI Best Pick highlights.
  - **Boss Fight**: Heavy-hitter storage arena with live animated Storage Boss HP bar and damage feedback chips.
- **Gamification & Progression (SQLite v3)**: Daily cleanup streak, peak fast-decision combo multiplier (`3x`, `5x`, `10x`, `20x`), and 6 Storage Ranks (`Clutter Scout` → `Gallery Zen Master`).
- **Duplicate Copy Transparency**: Exact/re-saved duplicates now display `Duplicate · Copy X/Y` labels so users understand why two visually similar files exist.
- **Custom AMOLED Branding**: Razor-sharp anti-aliased `Cull` icon, Android Adaptive Icon XMLs, and pitch-black launch splash logo.
- **Split-ABI Signed Releases**: CI now publishes both compact `arm64-v8a` and fallback `universal` signed APKs with SHA-256 checksums and named GitHub Releases.
- **Open-Source Repository Docs**: Added `LICENSE`, `CHANGELOG.md`, `CONTRIBUTING.md`, `SECURITY.md`, and GitHub issue templates.

### Fixed
- **Kept photos repeating in deck**: Introduced an authoritative synchronous `_reviewedIds` exclusion set in `DeckController`, enforced `_sanitizeDeck()` deduplication and exclusion across all pagination, sorting, Tier 1 indexing, and Tier 2 enrichment merges.
- **Unbounded native asset cache**: Bounded `PhotoManagerGalleryRepository._assetCache` to an LRU cache of 300 entries.

### Changed
- Upgraded GitHub Actions workflow actions (`actions/checkout@v5`, `actions/setup-java@v5`) with zero-tag auto-release driven directly by `pubspec.yaml` `version:` bumps.
- Removed obsolete tilted card stack widget (`swipe_card_stack.dart`).

## [0.2.0] - 2026-12-19

### Added
- **Tier 1 Pure-Dart Math Engine (Background Isolate)**: Center-60% Laplacian blur detection, exposure/pocket-shot detection, 64-bit dHash burst/duplicate clustering, and folder/age/heavy-file heuristics.
- **Tier 2 Lazy On-Device ML Kit Enricher**: Offline face/smile/blink detection and OCR classifier with **Anti-Regret Document Shield** (IDs, invoices, certificates) vs. ephemeral junk (OTP, UPI, delivery alerts).
- **Smart Purge UX**: Sort toggle (`Smart Purge` / `Newest First`), card intelligence pills, hairline 2px indexing bar, safe Quick Sweep staging pill, and Settings toggles.
- **SQLite Schema v2**: Added `media_analysis` (indexed by `cull_score DESC` and `burst_group_id`) and `app_preferences`.
- **R8 / ProGuard safety**: Added `android/app/proguard-rules.pro` for ML Kit release builds.

## [0.1.0] - 2026-12-19

### Added
- Initial offline-first Phase 1 MVP with pitch-black AMOLED UI.
- In-app Trash Tray staging and single native Android `MediaStore.createTrashRequest` batch Recycle Bin commit.
- Smart album picker, pinch-to-zoom preview, multi-step undo, local SQLite review cache, and zero `INTERNET` permission.
