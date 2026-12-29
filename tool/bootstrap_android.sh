#!/usr/bin/env bash
set -euo pipefail

# Generate only the Android host platform for this existing Flutter app.
# Run from the repository root with Flutter stable installed.
flutter create \
  --platforms=android \
  --org com.flutterframe \
  --project-name flutter_frame \
  .
