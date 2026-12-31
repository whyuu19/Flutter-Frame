#!/usr/bin/env bash
set -euo pipefail

# Generate the Flutter Android host project, then apply the tracked native
# frame-provider and native-renderer templates so local builds and CI use the
# same implementation.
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
cp "tool/android/HardwareBufferPlaybackSession.kt" "$kotlin_dir/HardwareBufferPlaybackSession.kt"
cp "tool/android/NativeRendererJni.kt" "$kotlin_dir/NativeRendererJni.kt"
cp "tool/android/NativeRendererHost.kt" "$kotlin_dir/NativeRendererHost.kt"
cp "tool/android/NativeRendererControlBridge.kt" "$kotlin_dir/NativeRendererControlBridge.kt"
cp "tool/android/NativeHardwareBufferPlaybackBridge.kt" "$kotlin_dir/NativeHardwareBufferPlaybackBridge.kt"

if [[ -f "android/app/build.gradle.kts" ]]; then
  app_gradle="android/app/build.gradle.kts"
  apply_line='apply(from = "../../tool/android/native_renderer.gradle")'
elif [[ -f "android/app/build.gradle" ]]; then
  app_gradle="android/app/build.gradle"
  apply_line='apply from: "../../tool/android/native_renderer.gradle"'
else
  echo "Flutter generated neither android/app/build.gradle.kts nor build.gradle." >&2
  exit 1
fi

if ! grep -Fq "$apply_line" "$app_gradle"; then
  printf '\n%s\n' "$apply_line" >> "$app_gradle"
fi
