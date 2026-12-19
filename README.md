# Cull

**Cull** is a 100% offline-first, ad-free, gamified Android gallery cleaner built with Flutter.

Instead of triggering an Android delete confirmation popup on every swipe, Cull stages unwanted photos into an in-app **Trash Tray** and moves the entire batch to Android's 30-day Recycle Bin in a **single native `MediaStore.createTrashRequest` tap**.

## Features

### Phase 1 — Core Swipe Cleaner
- **AMOLED Minimal UI**: Pitch-black `#000000` background, `#121214` elevated surfaces, subtle `1px #242428` borders, zero clutter on the swipe canvas.
- **Tactile Swipe Deck**: Smooth 60/120Hz drag physics with proportional rotation, color wash overlays (**TRASH** / **KEEP** / **SKIP**), haptic feedback, next-2-card peek, and 5-card thumbnail memory preloading.
- **One-Tap Batch Recycle Bin**:
  - Swipe left stages items into the Trash Tray (never deletes one by one).
  - Review staged items newest-first in a 3-column grid; tap any thumbnail to rescue it back to the top of the deck.
  - Commit moves all staged items via `PhotoManager.editor.android.moveToTrash`.
  - If the system dialog is cancelled, denied, or unsupported (Android 8–10), un-trashed items remain safely in the Trash Tray.
- **Smart Album Filter**: Switch between **All Photos**, **Screenshots**, **WhatsApp Images**, **Camera**, and any other device album. Already `kept` items are hidden automatically.
- **Zoom Preview & Controls**: Tap any card for pinch-to-zoom (`InteractiveViewer`), plus one-handed Undo (multi-step), Trash, Skip, and Keep buttons.
- **Privacy Guarantee**: Zero `INTERNET` permission in the main manifest, zero analytics, zero ads, zero cloud uploads.

### Phase 2 — On-Device Intelligence & Smart Purge Engine
- **Tier 1 Pure-Dart Math Engine (Background Isolate)**:
  - Runs on downscaled `256x256` thumbnails in batches of 25 with `16ms` frame-safe yields.
  - **Center-60% 3x3 Laplacian Blur Detector** (skips Portrait Mode bokeh edges and screenshots).
  - **Exposure & Pocket-Shot Detection** (dark pocket shots, overexposed frames, flat/blank frames).
  - **64-bit dHash & Burst/Duplicate Clustering** (crowns 1 `Best Pick` per 20s burst; flags cross-time exact duplicates while preserving highest resolution).
  - **Folder, Age & Heavy-File Heuristics** (old screenshots > 30d, WhatsApp/Telegram, Downloads, heavy hitters > 8 MB images / > 50 MB videos).
- **Tier 2 Lazy On-Device ML Kit Enricher**:
  - Runs lazily only on the next 25 unreviewed cards (controlled by the **Smart ML Boost** toggle in Settings).
  - **Face, Smile & Blink Detection** (`google_mlkit_face_detection`): flags `Great Portrait`, `Clear Faces`, and `Eyes Closed`.
  - **Anti-Regret Document Shield vs. Ephemeral Junk OCR** (`google_mlkit_text_recognition` + pure-Dart regex classifier): protects IDs, certificates, invoices, and receipts (`Possible Document`) while surfacing OTPs, UPI confirmations, and delivery screenshots (`Temp Screenshot`).
- **Smart Purge UX**:
  - Toggle cleanly between **Smart Purge** (`cull_score DESC`, pushing documents & strong keepers to the bottom) and **Newest First**.
  - Subtle **Card Intelligence Pill** showing score tier color dot, numeric score (`0–100`), and highest-priority badge.
  - Hairline **2px Indexing Bar** during background Tier 1 analysis.
  - **Quick Sweep (Safe Staging Only)** pill appears when 3+ items score `>= 80` — stages items into the Trash Tray for review and rescue before Android's single batch Recycle Bin prompt.
- **SQLite Schema v2**: Non-destructive v1 → v2 migration adding `media_analysis` (indexed by `cull_score DESC` and `burst_group_id`) and `app_preferences`.

## Architecture

```text
lib/
  main.dart
  core/
    theme/app_theme.dart
    utils/byte_formatter.dart
  intelligence/
    models/
      analysis_result.dart           # Matches SQLite media_analysis table
      cull_badge.dart                # Priority-ordered badges & AMOLED score tiers
      tier1_metrics.dart
      tier2_signals.dart
    math/                            # 100% pure Dart (zero flutter / dart:ui imports)
      grayscale_image.dart
      dhash.dart
      laplacian.dart
      exposure.dart
      burst_clusterer.dart
      ocr_classifier.dart
      scoring_engine.dart
    workers/
      tier1_isolate_worker.dart      # package:image decoding + math in Isolate.run
      ml_signal_provider.dart        # Abstract MlSignalProvider + MlKitSignalProvider
      gallery_indexer.dart           # Incremental SQLite indexing + 16ms yields
  data/
    models/
      media_item.dart
      review_status.dart
      session_summary.dart
    repositories/
      gallery_repository.dart        # Abstract interface + PhotoManager implementation
      review_database.dart           # SQLite v2 (reviewed_media, cleanup_history, media_analysis, app_preferences)
  features/
    onboarding/permission_screen.dart
    deck/
      deck_controller.dart           # Pure Riverpod Notifier state machine + ThumbnailCache
      deck_screen.dart
      widgets/
        swipe_card_stack.dart
        photo_zoom_modal.dart
        album_picker_sheet.dart
    tray/
      trash_tray_screen.dart
      round_complete_sheet.dart
    settings/
      settings_sheet.dart
```

## Tech Stack

- **Flutter** (stable) / **Dart 3** (strict analyzer casts/inference/raw-types)
- **State Management**: `flutter_riverpod`
- **Media Access & Batch Trash**: `photo_manager` (`PhotoManager.editor.android.moveToTrash`)
- **Pure-Dart Image Math**: `image`
- **Offline On-Device ML**: `google_mlkit_face_detection`, `google_mlkit_text_recognition` (with `android/app/proguard-rules.pro` for R8 release builds)
- **Persistence**: `sqflite` + `path` (`sqflite_common_ffi` for migration unit tests)
- **Android Target**: `minSdk 26`, `compileSdk 36`, `targetSdk 35`, `com.sujit.cull`

> Note: Android's native `MediaStore.createTrashRequest` (30-day Recycle Bin) requires Android 11 (API 30) or newer. On Android 8–10, Cull safely keeps staged items in the Trash Tray and informs the user.

## Local Development

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

## CI/CD & Release Signing

GitHub Actions (`.github/workflows/build_apk.yml`) runs on pushes to `main`, pull requests, `v*` tags, and manual dispatches:

1. Runs `flutter pub get`, `flutter analyze --fatal-warnings`, and `flutter test`.
2. Builds a **signed release APK** if all four signing secrets are configured, or falls back to a **debug APK** so bootstrap pushes succeed cleanly.
3. Generates a SHA-256 checksum and uploads the `cull-apk` artifact.
4. Publishes a GitHub Release automatically when triggered by a `v*` tag.

### Configuring Release Signing Secrets

Add these GitHub repository secrets (**Settings → Secrets and variables → Actions**):
- `KEYSTORE_BASE64`
- `KEYSTORE_PASSWORD`
- `KEY_ALIAS`
- `KEY_PASSWORD`

Then push a version tag to cut a signed release:
```bash
git tag -a v0.2.0 -m "Cull v0.2.0"
git push origin v0.2.0
```
