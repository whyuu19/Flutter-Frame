# Phase 6 — HardwareBuffer media path integration

## Goal
Replace the production playback pixel round-trip (MediaCodec → YUV CPU conversion → JPEG → MethodChannel → Flutter image decode) with a decoder-to-native GPU path inspired by the study of [AbsentMotion](https://github.com/Comett1225/AbsentMotion).

Flutter-Frame keeps its own canonical project model, Flutter editor UI, scheduler, and independently implemented renderer.

## Added in this changeset
- A persistent Android MediaCodec session configured with an API 29+ GPU-sampled RGBA ImageReader surface.
- An explicitly owned decoded-frame wrapper carrying exact MediaCodec PTS, crop rectangle, dimensions, and rotation.
- Bounded pull/wait behavior, cooperative cancellation, and stale ImageReader frame draining on seek.
- The existing JPEG path remains unchanged as the compatibility path.

## Integration boundary
This is decoder-side foundation only. AndroidFrameBridge, NativeRendererHost, JNI resource import, and production Preview are not connected to this session. No claim is made that Editor Play now bypasses JPEG or that native rendering presents decoded video.

Next steps: serialize decoder/native ownership; import HardwareBuffer and pin resources through render-fence completion; add textured GLES scene composition; hand the Flutter SurfaceProducer texture to Preview; add generation-safe lifecycle and JPEG fallback; validate codec output format and GPU drivers on Xiaomi 12 and a lower-memory device.

No AbsentMotion source code or assets are copied. No new Skia dependency is introduced. The existing export quality policy is unchanged.

## Validation
Not run in this changeset. CI compilation, Android Debug/Profile builds, and physical-device tests are required before production integration.
