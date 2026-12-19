# Changelog

All notable changes to **Cull** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
