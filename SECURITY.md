# Security & Privacy Policy

**Cull** is engineered to be strictly offline-first. Your photos never leave your device.

## Privacy Architecture

- **Zero Network Access**: `android/app/src/main/AndroidManifest.xml` does **not** request `android.permission.INTERNET`. Neither `photo_manager` nor the bundled ML Kit libraries add it.
- **On-Device Processing Only**: Blur/exposure/hash analysis runs inside local Dart isolates, face/OCR signals run locally via bundled Google ML Kit models, and review state lives solely in a local SQLite database (`cull_reviews.db`).
- **Safe Deletion Flow**: Cull never deletes photos one by one on swipe and never bypasses Android's confirmation dialog. Items are staged in-app and moved to Android's 30-day Recycle Bin via `MediaStore.createTrashRequest`.

## Verifying APK Integrity

Every GitHub Release includes `.sha256` checksum files alongside the signed APKs:

```bash
# Linux / macOS
sha256sum -c cull-arm64-v8a-release.apk.sha256

# Windows PowerShell
Get-FileHash .\cull-arm64-v8a-release.apk -Algorithm SHA256
```

## Reporting a Vulnerability

If you discover a security or privacy issue, please open a private security advisory via GitHub (**Security → Advisories → Report a vulnerability**) rather than posting exploit details publicly. We aim to acknowledge reports within 72 hours.
