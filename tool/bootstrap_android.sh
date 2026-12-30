#!/usr/bin/env bash
set -euo pipefail

# Generate the Flutter Android host project, then apply the tracked native
# frame-provider templates so local builds and CI use the same implementation.
flutter create \
  --platforms=android \
  --org com.flutterframe \
  --project-name flutter_frame \
  .

kotlin_dir="android/app/src/main/kotlin/com/flutterframe/flutter_frame"
mkdir -p "$kotlin_dir"
cp "tool/android/MainActivity.kt" "$kotlin_dir/MainActivity.kt"
cp "tool/android/AndroidFrameBridge.kt" "$kotlin_dir/AndroidFrameBridge.kt"
cp "tool/android/MediaCodecFrameDecoder.kt" "$kotlin_dir/MediaCodecFrameDecoder.kt"
cp "tool/android/MediaCodecPlaybackSession.kt" "$kotlin_dir/MediaCodecPlaybackSession.kt"
