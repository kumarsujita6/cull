# Contributing to Cull

Thank you for helping keep **Cull** fast, private, and genuinely fun to use.

## Core Principles

1. **100% Offline-First**: Never add `android.permission.INTERNET`, telemetry, crash reporters, analytics, or ads.
2. **Never Delete Per Swipe**: All destructive flows across every mode must stage items into the Trash Tray and commit through Android's single native batch `MediaStore.createTrashRequest` call.
3. **Pure-Dart Intelligence**: Files under `lib/intelligence/math/`, `lib/intelligence/models/`, and `lib/core/utils/rank_calculator.dart` must stay free of `flutter`, `material_ui`, and `dart:ui` imports so they remain fast and unit-testable in CI.

## Development Workflow

```bash
git clone https://github.com/kumarsujita6/cull.git
cd cull
flutter pub get
flutter analyze --fatal-warnings
flutter test
```

## Pull Request Checklist

- Create a feature branch from `main` (e.g., `feat/my-improvement` or `fix/edge-case`).
- Keep changes focused and add/update automated tests covering your behavior.
- Confirm `flutter analyze --fatal-warnings` reports `No issues found!`.
- Confirm `flutter test` passes 100%.
- Never commit keystores (`*.jks`, `*.keystore`), `android/key.properties`, or secrets.

## Releases (Zero-Tag Auto-Release)

No manual `git tag` step is required:

- Pushes to `main` without changing `version:` in `pubspec.yaml` run CI checks and upload build artifacts only.
- To cut a release, bump `version:` in `pubspec.yaml`, add a matching `## [X.Y.Z] - YYYY-MM-DD — Subtitle` entry to `CHANGELOG.md`, and push to `main`. GitHub Actions automatically tags `vX.Y.Z` and publishes the signed release in one run.
