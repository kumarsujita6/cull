# Cull

**Cull** is a 100% offline-first, ad-free, gamified Android gallery cleaner built with Flutter.

Instead of triggering an Android delete confirmation popup on every swipe, Cull stages unwanted photos into an in-app **Trash Tray** and moves the entire batch to Android's 30-day Recycle Bin in a **single native `MediaStore.createTrashRequest` tap**.

## Phase 1 MVP Features

- **AMOLED Minimal UI**: Pitch-black `#000000` background, `#121214` elevated surfaces, subtle `1px #242428` borders, zero clutter on the swipe canvas.
- **Tactile Swipe Deck**: Smooth 60/120Hz drag physics with proportional rotation, color wash overlays (**TRASH** / **KEEP** / **SKIP**), haptic feedback, next-2-card peek, and 5-card thumbnail memory preloading.
- **One-Tap Batch Recycle Bin**:
  - Swipe left stages items into the Trash Tray (never deletes one by one).
  - Review staged items newest-first in a 3-column grid; tap any thumbnail to rescue it back to the top of the deck.
  - Commit moves all staged items via `PhotoManager.editor.android.moveToTrash`.
  - If the system dialog is cancelled, denied, or unsupported (Android 8–10), un-trashed items remain safely in the Trash Tray.
- **Smart Album Filter**: Switch between **All Photos**, **Screenshots**, **WhatsApp Images** (folders containing `WhatsApp`), **Camera**, and any other device album. Already `kept` items are hidden automatically.
- **Zoom Preview & Controls**: Tap any card for pinch-to-zoom (`InteractiveViewer`), plus one-handed Undo (multi-step), Trash, Skip, and Keep buttons.
- **Offline SQLite Persistence**: Stores `reviewed_media` (`kept` / `trashed`) and `cleanup_history` locally on-device with lifetime reclaimed storage stats and a reset-history option.
- **Privacy Guarantee**: Zero `INTERNET` permission in the main manifest, zero analytics, zero ads, zero cloud uploads.

## Architecture

```text
lib/
  main.dart
  core/
    theme/app_theme.dart
    utils/byte_formatter.dart
  data/
    models/
      media_item.dart
      review_status.dart
      session_summary.dart
    repositories/
      gallery_repository.dart        # Abstract interface + PhotoManager implementation
      review_database.dart           # SQLite cache (reviewed_media & cleanup_history)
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
- **Persistence**: `sqflite` + `path`
- **Android Target**: `minSdk 26`, `compileSdk 35`, `targetSdk 35`, `com.sujit.cull`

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
2. Builds a **signed release APK** if all four signing secrets are configured, or falls back to a **debug APK** so initial Phase 1 pushes succeed out of the box.
3. Generates a SHA-256 checksum and uploads the `cull-apk` artifact.
4. Publishes a GitHub Release automatically when triggered by a `v*` tag.

### Configuring Permanent Release Signing

1. Generate an upload keystore locally (never commit it):
   ```bash
   keytool -genkey -v -keystore upload-keystore.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Base64-encode the keystore:
   - macOS/Linux: `base64 -w 0 upload-keystore.jks` (macOS: `base64 -i upload-keystore.jks | tr -d '\n'`)
   - Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks"))`
3. Add these GitHub repository secrets (**Settings → Secrets and variables → Actions**):
   - `KEYSTORE_BASE64`
   - `KEYSTORE_PASSWORD`
   - `KEY_ALIAS`
   - `KEY_PASSWORD`
4. Push a version tag to cut a signed release:
   ```bash
   git tag v0.1.0
   git push origin v0.1.0
   ```
