# Phase 6 — Native HardwareBuffer Preview path

## Current implementation status

A native-first Android persistent-playback route is now connected at source level:

MediaExtractor → MediaCodec → ImageReader/RGBA HardwareBuffer → EGLImage/GL texture → GLES textured quad → Flutter SurfaceProducer Texture.

Flutter retains the canonical project model, playback clock, timeline, clip transforms, effect-widget wrappers, and compositing of non-video layers. The native texture supplies the active video media layer. The existing JPEG decoder and random-access Preview remain the compatibility/fallback route. No pixels travel through MethodChannel on the new route; only metadata and control messages do.

## Implemented in this changeset

- Android API 29+ persistent MediaCodec session writes to GPU-sampled ImageReader output.
- A bounded native-preview bridge serializes decoder operations and enforces one active HardwareBuffer session and one frame request at a time.
- Native GLES renderer imports the HardwareBuffer via EGLImage and draws it with a textured quad into the Flutter SurfaceProducer surface.
- JNI exposes the imported-frame render operation; GPU resources are pinned while the native draw/fence is pending, then unpinned and released after completion to keep memory bounded.
- Flutter persistent playback prefers the native texture route. If native session or output-texture initialization fails, it opens the existing JPEG persistent decoder instead. If native frame import/render fails later, the editor stops the native session and falls back to its existing JPEG random-access Preview clock path.
- Editor transformations and non-video visual overlays remain on the Flutter side; the exported output path is untouched.

## Explicit limitations

- This is a single active video decoder / single video texture path, not simultaneous overlapping-video composition.
- Native GLES currently presents the decoded video layer only. It does not yet composite the full project scene, keyframe transforms, Flutter text/shapes, effect graphs, adjustment layers, or audio. Flutter continues to handle its current UI-level composition.
- Output is currently requested in the source video's dimensions. Large sources may exceed the native GPU budget or a device's supported ImageReader/HardwareBuffer format, in which case the native path fails and playback falls back.
- The import path currently accepts RGBA8 HardwareBuffers with GPU-sampled usage. Hardware codecs, OEM drivers, image layouts, color spaces, crop behavior, and surface lifecycle must be validated across devices.
- This does not add Skia; the first native sample stage uses the project's own GLES3 implementation.

## Compatibility and quality policy

- JPEG random-access decode remains available for seek/scrub and runtime fallback.
- The native source is preferred for persistent Editor Play on supported Android devices (API 29+); start-up/output/import failures route back to JPEG.
- Preview's GPU budget and texture handling do not modify export dimensions, encoding quality, or rendering correctness. Export implementation and configuration are not changed by this work.
- No AbsentMotion source code or assets are copied; only general architectural patterns are independently implemented.

## Validation and release gates

Source implementation is committed, but no local Flutter format/analyze/test run, Android NDK build, Debug/Profile APK build, or physical Xiaomi 12 test was run in this update. CI and target-device acceptance are still required before treating this native path as verified or removing the JPEG compatibility path.
