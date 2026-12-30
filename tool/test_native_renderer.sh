#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
temp_dir="$(printenv TMPDIR || printf /tmp)"
build_dir="$temp_dir/flutter-frame-native-renderer-tests"

cmake -S "$repo_root/tool/android/cpp" \
  -B "$build_dir" \
  -DFLUTTER_FRAME_BUILD_NATIVE_TESTS=ON
cmake --build "$build_dir" --parallel
ctest --test-dir "$build_dir" --output-on-failure
