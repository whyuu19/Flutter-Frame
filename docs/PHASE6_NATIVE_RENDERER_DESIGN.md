# Phase 6 — Native Renderer and GPU Resource Management

> **Status: P6.2–P6.5 SOURCE FOUNDATIONS IMPLEMENTED — P6.6 device acceptance pending.** The implementation adds an opt-in GLES3/EGL backend and Flutter SurfaceProducer output texture, an RGBA8-only HardwareBuffer-to-EGLImage import primitive with acquired native reference and completion wait, memory-class-derived resource budgeting with pin/deferred-release/LRU trim, and SurfaceProducer cleanup/reattach hooks. The importer is not yet connected to MediaCodec/ImageReader or scene sampling. Production Preview stays on JPEG; no physical-device acceptance is claimed.
> **Authorized sequencing exception (2026-12-31):** the user explicitly deferred Phase 5 manual device testing and authorized Phase 6 work to proceed. Phase 5 remains ACTIVE and unaccepted; this is not a claim that Phase 5 is complete.
> **Reference snapshot:** `Comett1225/AbsentMotion` main at `fc2979a24146d6b07f7b7c732e9f03b813ad5c77`, inspected read-only on 2026-12-31.

## 1. Goal

Introduce an independently implemented Android native rendering subsystem behind a stable Flutter-facing contract. The subsystem must render the canonical project state to a Preview output, own its GPU context and resources, and recover safely from surface, memory, and backend failures.

The first priority is **correct ownership and lifecycle**, not a large effect catalog or a headline FPS target. The renderer must coexist with the accepted Phase 4 scheduling and MediaCodec pipeline, then replace expensive frame-copy paths only after the accelerated transport is proven.

## 2. Scope and boundaries

### Phase 6 owns

- Dart-to-Android-native control and data contracts.
- Native library/build integration using the NDK and CMake.
- Renderer lifecycle, output surfaces, and render-thread ownership.
- Backend abstraction and runtime capability/self-check.
- Native frame/scene submission and composition.
- GPU texture, buffer, surface, fence, and context ownership.
- Bounded GPU caches, eviction, memory-pressure response, and context-loss recovery.
- A deterministic CPU reference path for correctness tests.
- Diagnostics and target-device rendering benchmarks.

### Phase 6 does not own

- Timeline/editor UX repairs; Phase 3 remains OPEN.
- Completion of keyframe UI, cubic curves, typed vector/color properties, or the Phase 5 evaluator; Phase 5 remains ACTIVE.
- Audio mixing, audio synchronization, encoder/export workflow, or final export profiles; these remain Phase 7.
- Final product-wide performance certification; that remains Phase 8.
- A promise to copy AbsentMotion's source layout, Skia version, backend selection, memory numbers, or internal APIs.

## 3. Current Flutter-Frame baseline (verified in this repository)

The design is based on the current code, not on an assumed native renderer:

| Area | Current implementation | Phase 6 implication |
|---|---|---|
| Android host | `tool/bootstrap_android.sh` generates the Android host, copies the frame-provider and native-renderer Kotlin templates, and applies `tool/android/native_renderer.gradle` to enable the tracked CMake target | Keep generated `android/` files out of source control; bootstrap and CI must reproduce the JNI/native build |
| Platform bridge | `tool/android/MainActivity.kt` registers `AndroidFrameBridge` using a MethodChannel | Extend the control plane without putting pixel payloads on MethodChannel |
| Video decode | `MediaCodecPlaybackSession` configures a decoder without a render Surface and encodes each output to JPEG | Preserve this path as compatibility fallback while adding an accelerated frame transport |
| Dart frame ownership | `AndroidEncodedVideoFrame` owns JPEG bytes after the platform-channel response and exposes explicit disposal | Define a separate native/GPU resource handle contract; do not pretend JPEG bytes are GPU textures |
| Decode scheduling | Android bridge uses one worker, a bounded queue, and bounded playback sessions; the persistent playback controller keeps one pull in flight and at most one pending frame | Keep decode scheduling bounded and independent of the render queue |
| Stale work protection | Frame requests carry project/session generation and sequence identity with cooperative cancellation | Carry generation/revision identity across the native boundary too |
| Project model | Integer frame positions and rational frame-rate numerator/denominator are canonical; clips already carry transform, animation tracks, and a declarative effect graph | Native rendering consumes evaluated snapshots; it must not become a second project database |
| Native renderer | P6.1 adds a C++ CPU reference renderer, JNI opaque-handle registry, serialized Kotlin lifecycle host, and diagnostics bridge; GPU resource manager and Flutter external-texture output do not exist | Keep CPU reference rendering separate from production Preview; P6.2 introduces GPU/texture only after its build/device gates |

The current persistent MediaCodec session is deliberately a pull API and its output remains JPEG. It is not zero-copy and it does not establish GPU rendering throughput. P6.1's CPU reference renderer is a separate deterministic path; it does not consume decoded frames or publish Preview pixels. See `tool/android/MediaCodecPlaybackSession.kt`, `tool/android/AndroidFrameBridge.kt`, `lib/engine/android_frame_provider.dart`, and `lib/engine/persistent_preview_playback_controller.dart`.

## 4. Reference study: patterns to adapt from AbsentMotion

The source-level pass followed the Android/native path in the reference snapshot above:

- `android/src/main/kotlin/app/absentmotion/engine/EngineThread.kt`: a dedicated `HandlerThread` serializes engine operations; pending view/scene changes and render requests are coalesced; surface attach/detach is ordered; failed engines can be rebuilt; and retry delay is bounded.
- `android/src/main/kotlin/app/absentmotion/engine/NativeEngine.kt`: Kotlin wraps an opaque native engine handle and exposes explicit attach, detach, render, buffer release, trim, and close operations.
- `shared/cpp/engine.cpp`: native code owns render targets, native windows, backend contexts, imported textures, swapchains, synchronization, and deferred cleanup. The observed backend paths are Skia Graphite/Vulkan and Ganesh/OpenGL.
- `android/src/main/kotlin/app/absentmotion/engine/GpuCheck.kt`: backend selection considers recorded device/build state and performs an actual known-picture rendering check; failure/crash history informs subsequent fallback choice.
- `shared/kotlin/app/absentmotion/editor/PreviewCache.kt` and its tests: preview cache storage is bounded, frame identity is tracked, and cached data has explicit cleanup.
- Native tests cover engine recovery decisions, bounded retry delay, backend selection, and pipeline-cache invalidation.

The transferable lessons are ownership, serialization, coalescing, self-check, bounded resource use, deferred destruction, and measured fallback. The reference's constants are **not** Flutter-Frame defaults. A source review does not prove that AbsentMotion is crash-free or stable on every device; it is an engineering reference, not a certification.

See [the refreshed source audit](ABSENTMOTION_ARCHITECTURE_AUDIT.md) for the checked paths and limitations.

## 5. Proposed architecture

```text
Flutter Editor / Preview widget
        |
        | displays texture; sends user intent only
        v
Dart RendererFacade + ScenePacketBuilder
        |
        | versioned scene snapshot, frame request, generation
        v
Android NativeRendererHost (Kotlin)
        |
        | low-rate lifecycle/control API
        v
JNI boundary + opaque NativeRenderer handle
        |
        v
Native Render Owner (single serialized render thread)
        |
        +---- Scene/Frame evaluator adapter
        |
        +---- GPU ResourceManager
        |       |-- textures / imported frames
        |       |-- buffers / surfaces
        |       |-- fences / deferred releases
        |       |-- bounded caches / eviction
        |
        +---- RenderBackend interface
                |-- first correctness backend
                |-- optional accelerated backends after capability checks
                |-- deterministic CPU reference backend for tests
        |
        v
Flutter-owned Preview output surface / external texture
```

**Control plane and frame plane stay separate.** MethodChannel (or a typed generated channel if it materially improves contract safety) is for lifecycle, configuration, diagnostics, and low-frequency commands. It must not carry per-frame JPEG/bitmap payloads once the accelerated path is enabled. Frame data should travel through native buffer/surface ownership with explicit synchronization.

The Flutter output should be exposed as an external texture backed by a Flutter-managed Android output surface. The exact adapter (`SurfaceProducer` or a compatible texture-entry API) must be selected against the Flutter SDK generated by the repository's bootstrap script; do not hard-code an API without checking the pinned SDK.

## 6. Core contracts

### 6.1 Dart-facing renderer facade

Widgets do not call JNI or own GPU state. A single service boundary should expose operations equivalent to:

- `initialize(config)` — create the host/native engine and report capabilities.
- `attachPreviewOutput(output)` / `resizePreviewOutput(size)` — bind or resize the Preview target.
- `submitScene(snapshot)` — submit a versioned, immutable scene snapshot when project content changes.
- `requestFrame(frameRequest)` — request rendering of the canonical timeline frame.
- `releaseMediaResource(resourceId)` — release an imported media resource when no longer referenced.
- `onMemoryPressure(level)` — ask the renderer to trim eligible resources.
- `diagnostics()` — expose backend, generation, frame result, resource counts, and recent failures.
- `dispose()` — stop accepting work, drain or cancel bounded work, detach surfaces, release resources, then destroy the native engine.

The exact Dart types and names are implementation details; the ownership and behavior are the contract.

### 6.2 Scene and frame packets

A versioned immutable scene packet should contain only evaluated render data:

- project/session identity, scene revision, and renderer generation;
- canvas size, pixel format/color-space intent, and rational project frame rate;
- stable clip/layer IDs, layer kind/order, transforms, visibility, opacity, and resource IDs;
- evaluated animation property values at the requested integer frame;
- declarative effect-graph data or a validated compiled graph representation;
- explicit source crop/rotation and media color metadata where applicable.

Do not serialize and resend the entire project for every frame. Submit a new scene snapshot only when its revision changes; send a separate frame request for each render time. The canonical project model remains in Dart/domain code. The native engine receives a render snapshot and must not mutate project persistence or timeline state.

Frames remain identified by integer timeline frame plus the existing rational FPS. Any microsecond/PTS conversion happens at the media boundary, not by repeatedly accumulating rounded frame durations inside the renderer.

### 6.3 Native handles and results

Native objects are opaque handles, not raw pointers exposed to Dart. Handles must carry or resolve to a generation so a stale handle from a destroyed engine/context cannot accidentally address a newly allocated resource.

Use typed result categories such as:

- success / unchanged frame;
- cancelled / stale generation;
- invalid scene or unsupported node;
- invalid/detached output surface;
- backend unavailable / self-check failed;
- resource budget exhausted;
- context lost / device lost;
- native shutdown in progress.

Failures must be observable in diagnostics. A rejected or stale frame must never be presented as the latest frame.

## 7. Threading, scheduling, and back-pressure

1. The UI isolate only builds intent and displays the Flutter texture. No GPU call, decoder wait, JNI render, or resource destruction runs on the UI thread.
2. Kotlin owns a serialized native-render command lane. The native backend/context is created, used, and destroyed on its owning render thread.
3. The render lane is latest-wins and bounded: at most one render operation executes and at most one newest pending frame is retained. Superseded requests are discarded before expensive work where possible.
4. Decode and render remain separate bounded pipelines. A slow GPU must not cause an unbounded decode queue; a slow decoder must not block surface lifecycle commands.
5. Carry project ID, session generation, scene revision, and frame sequence across the boundary. Check them before render, after asynchronous acquisition, and before publication.
6. Never hold the Dart project/model lock while waiting for GPU work. Native render snapshots are immutable for the duration of a frame.
7. Surface attach, resize, detach, and engine destruction must be serialized with rendering. Detach invalidates pending work targeting the old surface before releasing it.

The initial policy should favor the current playhead frame. Directional prefetch is not a Phase 6 prerequisite and must not compete with an interactive seek for the render lane.

## 8. Decoded-frame transport and zero-copy strategy

### Current compatibility route

Keep the accepted MediaCodec/JPEG route operational while the native renderer is developed behind a feature gate. It remains the correctness/compatibility fallback until native input, output, and lifecycle behavior are validated. Do not remove JPEG because a native class merely compiles.

### Target accelerated route

Evaluate an Android image/buffer handoff based on `ImageReader`/decoder output and `HardwareBuffer` (or an equivalent supported native surface path):

1. MediaCodec produces a decoded frame into a native-shareable buffer.
2. The Android host acquires the image/buffer and passes an opaque resource registration to native code.
3. The native backend imports or copies the buffer according to actual extension/format support.
4. The renderer records the frame's PTS, dimensions, crop, rotation, and color metadata.
5. The input image/buffer remains alive until GPU work that references it has completed.
6. A fence or backend synchronization event signals when the buffer can be released or returned to the decoder pool.
7. The Flutter Preview output is published only for the current generation/frame request.

**Zero-copy is a goal to measure, not a promise.** Vulkan import, EGLImage/OpenGL import, external textures, and CPU-copy fallback have different format and synchronization requirements. Probe capabilities per device and format. If import is unsupported, use a bounded copy path rather than retaining an unsafe or unbounded buffer.

No code in this design assumes that a Java `HardwareBuffer` wrapper automatically keeps the native producer buffer valid for the full GPU lifetime. The implementation must acquire/release the native reference explicitly and prove fence ordering.

## 9. Backend strategy

Create a backend-neutral interface before selecting a production GPU API. The first native slice should establish deterministic output and lifecycle with the least risky supported path; an OpenGL ES 3 baseline is a reasonable initial candidate, but the final choice must follow a small build/device spike.

Vulkan is an optional accelerated backend, not an unconditional default. It may be enabled only after:

- extension, queue, surface, format, and import capability checks;
- a deterministic known-picture self-check;
- verified synchronization and resource destruction;
- tested context/device-loss behavior;
- measured gains on target devices relative to the simpler backend.

Skia may be evaluated as a rendering abstraction if its dependency, build size, native integration, license, and backend support fit this project. Do not vendor an AbsentMotion binary or copy its implementation. Do not add Skia, Vulkan, or another third-party renderer dependency in the design-only commit.

A CPU reference renderer should be deterministic and useful for unit/golden tests. It is not advertised as a realtime production fallback for complex projects.

## 10. GPU resource ownership and memory policy

### Resource identity and lifetime

Each native resource should have:

- opaque ID + context generation;
- resource kind (decoded frame, texture, intermediate surface, render target, buffer, pipeline);
- dimensions, format, color space, and estimated byte cost;
- ownership/reference state and last-use submission/fence;
- cache key/revision when reusable;
- lifecycle state (registered, ready, pinned/in-flight, eviction-pending, released, invalid).

Rules:

1. The resource manager is the only component allowed to create, retain, cache, evict, or destroy GPU resources.
2. Rendering pins all resources it references until its completion fence resolves.
3. Eviction selects only resources that are not pinned or in-flight.
4. Destruction is deferred onto the render owner and only occurs after required GPU synchronization.
5. Engine/context generation changes invalidate all GPU handles from the old generation.
6. CPU source assets and project references outlive a GPU context; resources can be recreated from valid sources after recovery.
7. Every image/buffer path must have one documented owner and one release path, including error, cancellation, and app-shutdown paths.

### Budgets and eviction

- Derive budgets from device memory class, low-RAM status, available graphics capability, current render dimensions, observed usage, and memory-pressure signals.
- Track CPU resident bytes, GPU allocated/estimated bytes, pinned bytes, pending upload bytes, cache hits/misses, evictions, and failed allocations separately.
- Use bounded LRU or dependency-aware eviction for reusable resources. The current playhead and active scene take priority over background/prefetch work.
- Handle Android memory callbacks by trimming discardable caches first, then nonessential intermediate resources. Never evict a resource that is still in flight.
- Do not copy the reference's recorded RAM, disk, texture, or pipeline-cache limits. Establish Flutter-Frame baselines from measurements on Xiaomi 12 and at least one lower-memory Android device before choosing fixed ceilings.

A cache key must include every property that affects pixels: source/PTS identity, dimensions, color metadata, crop/rotation, scene/effect revision, and relevant render-quality settings. Incomplete keys cause incorrect reuse.

## 11. Surface, context, and device-loss recovery

Treat these as distinct events:

- **Output surface replaced/resized:** invalidate target-specific work, detach old target, create/resize target on render thread, attach new target, request the newest frame. Keep the engine if its context remains valid.
- **Activity background/foreground:** pause unnecessary rendering; preserve logical scene state; release transient output resources only when lifecycle requires it; reattach and render a fresh frame on resume.
- **Memory pressure:** trim unpinned caches and transient intermediates, then reduce optional preview resolution/quality through an explicit Preview policy. Never change canonical project data.
- **Context/device loss:** stop submitting to the failed backend, invalidate its GPU handles by advancing generation, clean up what is safe, recreate the context/backend, re-upload from CPU/source resources, rerun the self-check, then publish only a fresh frame.
- **Backend self-check failure:** mark that backend unhealthy for the current device/build fingerprint and try the next supported backend. If none pass, show an actionable renderer-unavailable state and keep the compatibility JPEG Preview path available.

Retries must be bounded with backoff and visible diagnostics. Do not spin indefinitely on an unsupported driver. Do not blame a GPU backend for unrelated process death or ordinary memory-pressure termination.

## 12. Preview output and Phase 7 boundary

The renderer owns the native output surface and publishes it through a Flutter external texture. The Flutter widget displays that texture; it does not copy every frame into a Dart `Image` or transfer raw pixel arrays for normal playback.

Preview and export share scene definitions and effect semantics but use separate render targets and resource/quality policies. Phase 6 may define an offscreen target contract, but the production encoder/export pipeline, audio mix, timestamps-to-encoder policy, progress, and final output validation remain Phase 7.

## 13. Diagnostics and observability

Expose a lightweight renderer diagnostics snapshot:

- backend and device/API identity;
- renderer/context generation and surface generation;
- output size, pixel format, and active target state;
- last requested/presented frame identity;
- render duration and surface/present status;
- queue depth, coalesced/stale/cancelled frame counts;
- live/pinned/evictable resource counts and byte estimates;
- cache hit/miss/eviction/allocation-failure counts;
- backend self-check, recovery attempts, fallback reason, and last native error.

Use structured logs with session/generation/frame IDs. Do not log imported file paths, media contents, personal data, or raw project documents.

## 14. Implementation sequence

| Slice | Deliverable | Exit condition |
|---|---|---|
| P6.0 — design (this commit) | Contracts, ownership rules, transport plan, backend gates, failure model, acceptance plan | README/roadmap synced; no native implementation claim |
| P6.1 — native host | **Implemented at source level:** tracked CMake/NDK template, JNI lifecycle wrapper, opaque handle registry, deterministic CPU reference renderer, serialized Kotlin host, diagnostics channel + Dart wrapper, host CMake tests | Host CMake tests pass 1/1 suite; Android Debug/Profile Gradle/NDK builds and device lifecycle checks pending; JPEG Preview unchanged |
| P6.2 — first GPU backend | **Source implemented:** OpenGL ES 3/EGL render owner, TextureRegistry.SurfaceProducer, opt-in Flutter Texture widget/controller, output sizing, surface attach/cleanup/recreate, deterministic GPU clear-frame diagnostic and EGL fence wait with bounded glFinish fallback | Android Debug/Profile builds and real-device visual/surface lifecycle checks still required; the diagnostic clear frame is not full scene composition or a CPU/GPU golden match |
| P6.3 — decoded-buffer import | **Importer primitive implemented:** RGBA8 HardwareBuffer validation, EGLImage/GL texture import, explicit AHardwareBuffer_acquire/release, GPU completion wait and opaque resource ID | Not yet wired to MediaCodec/ImageReader, PTS/crop/rotation/color propagation, or scene sampling; supported-format/driver matrix and repeated playback import stress remain pending |
| P6.4 — resource manager | **Source implemented:** memory-class/low-RAM-derived initial budget, resource byte accounting, LRU eviction, pin/unpin, deferred release, cache metrics and memory-pressure trim that preserves pinned entries | Host C++ tests cover eviction, pinned protection, deferred release, and hard budget rejection; real GPU allocation accounting and device memory-pressure behavior remain pending |
| P6.5 — recovery/fallback | **Source implemented:** SurfaceProducer availability/cleanup callbacks, serialized EGL detach/reattach, context-generation increments, observable native failure diagnostics, event-driven retry on a later surface callback, and untouched JPEG production path | No retry loop is used; actual driver/context-loss recovery, failure injection and automatic UI fallback behavior need device validation |
| P6.6 — device acceptance | **Automated source/CI gate added; physical acceptance remains OPEN:** native resource-manager tests and NDK-backed Debug/Profile packaging run in the consolidated CI | Xiaomi 12 plus lower-memory device visual, decoder/import, lifecycle, memory and recovery checks still must pass before Phase 6 can be marked complete |

Each slice should be vertically testable, but user-requested commit consolidation takes priority where it does not compromise reviewability or correctness.

## 15. Validation and acceptance plan

### Automated

- Pure tests for packet validation, revision/generation rejection, queue coalescing, handle state transitions, resource pin/unpin, budget math, eviction ordering, and backend-selection policy.
- Host CMake tests for deterministic CPU-reference RGBA output, frame identity, and invalid dimensions; the initial P6.1 suite passes 1/1 executable locally.
- Android instrumentation/integration tests for JNI handle lifecycle remain required; host-side C++ tests do not replace them.
- Android instrumentation or integration tests for JNI handle lifecycle, surface attach/detach/resize, buffer import/release, and memory-pressure dispatch.
- CI must build the NDK library for supported ABIs and package Debug/Profile APKs. Keep native build and generated-host bootstrap reproducible.

### Physical-device

- Cold start and first Preview output.
- Repeated project open/close and repeated surface attach/detach.
- Screen resize/rotation and activity background/foreground.
- Long sequential video Preview with accurate increasing PTS and no stale-frame publication.
- GPU memory pressure, cache trim, decoder stop, and renderer disposal.
- Context/device-loss simulation and real backend fallback where supported.
- Visual comparison for transform, alpha, crop, rotation, color, and layer ordering.
- Observe CPU, GPU, RAM, peak resident buffers, dropped/late frames, and thermal behavior.

Do not invent a minimum FPS, latency, memory ceiling, or temperature threshold before measuring the current baseline. Record p50/p95 and sustained behavior, then agree on acceptance thresholds using actual device capabilities.

## 16. Risks and decisions that remain open

- Exact Flutter external-texture API depends on the SDK generated by `flutter create`; verify its lifecycle and surface callbacks before implementing the adapter.
- Skia versus direct GLES/Vulkan remains a measured engineering choice; the contract must not expose a backend-specific API.
- HardwareBuffer import support varies by Android version, format, color metadata, and GPU driver; keep a bounded copy/compatibility path.
- CMake 3.22.1 is declared by the Android native-build template. The importer uses Android AHardwareBuffer NDK APIs and the native Gradle template therefore enforces minSdk 26; verify this platform floor and the generated Flutter ndkVersion/ABI integration in CI.
- Phase 5 typed effect graph is currently declarative data. Phase 6 must not treat it as an executable GPU graph until node schemas, property bindings, and evaluator contracts are finalized.
- Full export rendering is intentionally deferred to Phase 7.

## 17. Reference links

- [AbsentMotion EngineThread.kt](https://github.com/Comett1225/AbsentMotion/blob/main/android/src/main/kotlin/app/absentmotion/engine/EngineThread.kt)
- [AbsentMotion NativeEngine.kt](https://github.com/Comett1225/AbsentMotion/blob/main/android/src/main/kotlin/app/absentmotion/engine/NativeEngine.kt)
- [AbsentMotion engine.cpp](https://github.com/Comett1225/AbsentMotion/blob/main/shared/cpp/engine.cpp)
- [AbsentMotion GpuCheck.kt](https://github.com/Comett1225/AbsentMotion/blob/main/android/src/main/kotlin/app/absentmotion/engine/GpuCheck.kt)
- [AbsentMotion PreviewCache.kt](https://github.com/Comett1225/AbsentMotion/blob/main/shared/kotlin/app/absentmotion/editor/PreviewCache.kt)
- [Flutter-Frame Android bootstrap](../tool/bootstrap_android.sh)
- [Flutter-Frame Android bridge](../tool/android/AndroidFrameBridge.kt)
- [Flutter-Frame persistent playback controller](../lib/engine/persistent_preview_playback_controller.dart)


## 18. P6.1 implementation record — 2026-12-31

### Delivered source

- `tool/android/cpp/cpu_reference_renderer.h/.cpp` implements a deterministic bounded RGBA8888 CPU reference frame compositor. It deliberately renders a simple test marker and returns a stable checksum; it is not a production effect renderer.
- `tool/android/cpp/native_renderer_jni.cpp` exposes create/destroy/render/diagnostic/version calls through JNI. The native registry returns monotonically allocated opaque IDs, validates every lookup, and stores shared engine state behind a registry mutex; raw native pointers are never exposed to Kotlin.
- `tool/android/NativeRendererJni.kt`, `NativeRendererHost.kt`, and `NativeRendererControlBridge.kt` establish the JNI declarations, single HandlerThread lifecycle owner, and low-frequency diagnostic channel.
- `lib/engine/native_renderer_diagnostics.dart` exposes the native CPU self-test and diagnostics to Dart without transferring pixel arrays. Unit tests cover method routing and empty-response handling.
- `tool/android/native_renderer.gradle` and `tool/bootstrap_android.sh` integrate the tracked CMake target into the generated Android app. `tool/test_native_renderer.sh` builds and runs the dependency-free host tests.

### Explicit non-goals / not yet delivered

- Production Preview continues to use MediaCodec/JPEG. The P6.1 CPU output is diagnostic/test data and is not sent over MethodChannel.
- No OpenGL ES/Vulkan/Skia backend, Flutter external texture, HardwareBuffer import, GPU resource manager, fence, cache policy, or device-loss recovery is included.
- No Debug/Profile APK or physical-device test is claimed from this commit. Android Gradle/NDK integration, JNI lifecycle on device, and Activity teardown/recreation are the next acceptance checks.

### Validation evidence

- `bash tool/test_native_renderer.sh`: passed 1/1 CTest suite (3 assertions: repeatability, frame identity, invalid dimensions).
- JNI C++ source passed a host JDK JNI-header syntax check with warnings treated as errors.
- Kotlin renderer templates and MainActivity passed a local `kotlinc` syntax check using minimal Android/Flutter API stubs. This checks Kotlin syntax and call shapes only; it is not an Android Gradle build.

This was the P6.1 closeout note. CI run #386 subsequently completed successfully, including the original CMake suite, Flutter analyze/test, and Android Debug/Profile builds. The consolidated P6.2–P6.6 implementation record below supersedes this next-slice plan; the physical-device gates remain outstanding.

## 19. P6.2–P6.6 implementation record — 2026-12-31

### Delivered in the consolidated source changeset

- tool/android/cpp/gles_renderer.*: OpenGL ES 3/EGL context and window-surface owner, deterministic diagnostic clear-frame render, GPU completion wait via EGL_KHR_fence_sync where available and bounded glFinish fallback otherwise.
- tool/android/NativeRendererHost.kt: dedicated HandlerThread owns EGL/JNI work; Flutter SurfaceProducer lifecycle callbacks drive detach/reattach; the host exposes an opt-in output texture and diagnostic controls without changing the editor's JPEG provider.
- lib/engine/native_renderer_texture.dart: Dart MethodChannel controller plus a Flutter Texture widget for the native texture. This is a bring-up surface, not yet wired into the editor's production Preview widget.
- tool/android/cpp/native_renderer_jni.cpp: generation-aware lifecycle state, opaque imported-resource IDs, an RGBA8-only AHardwareBuffer-to-EGLImage-to-GL_TEXTURE_2D importer, explicit native buffer reference acquisition, and a resource release callback that drops texture/EGLImage/buffer ownership.
- tool/android/cpp/gpu_resource_manager.h: memory budget enforcement, LRU eviction, pin/unpin, deferred release, trim, and accounting counters. Kotlin derives an initial budget from Android memory class and low-RAM status; it is a starting policy, not a measured performance limit.
- tool/android/cpp/tests/gpu_resource_manager_test.cpp: tests eviction order, pinned-resource protection, deferred release and over-budget rejection. CMake runs this beside the CPU reference suite.
- tool/android/native_renderer.gradle: configures CMake and enforces minSdk 26 for the NDK HardwareBuffer APIs. MainActivity forwards memory pressure to Flutter's texture registry and the native resource manager.

### Explicit limits (do not mark these as passed)

- The HardwareBuffer importer is a native primitive. The current MediaCodec playback sessions still emit JPEG; there is no ImageReader/MediaCodec Surface decoder connected to this importer yet.
- Imported GL textures are registered and lifetime-managed, but the GPU diagnostic currently clears a test color. It does not yet sample imported media or composite actual project layers, transforms, alpha, animation or Phase 5 effects.
- RGBA8 is the only accepted imported format. Unsupported format/extension/budget returns a rejected resource so the existing JPEG route remains available. No zero-copy performance claim is made.
- EGL fence completion is used when the extension is available. A glFinish fallback is deliberately slower and bounded; actual behavior must be measured on target GPUs.
- SurfaceProducer recreation is event-driven and serialized; this source work is not proof of recovery from every driver/context-loss mode.
- P6.6 remains **OPEN** until the Xiaomi 12 and at least one lower-memory Android device pass the visual, playback/import, surface lifecycle, memory trim, disposal and recovery checklist.

### CI #387 finding and correction — 2026-12-31

- Flutter formatting, analysis, and all 129 tests passed. The Debug APK build reached the Android NDK C++ compile and stopped only at native_renderer_jni.cpp: `PFNGLEGLIMAGETARGETTEXTURE2DOESPROC` was undefined because the source included GLES3/gl3.h but not the GLES extension declaration header.
- Include GLES2/gl2ext.h, which declares the GL_OES_EGL_image function-pointer type. The same extension header is already used by gles_renderer.cpp, which compiled successfully in that run.
- The correction is source-level; it is not called build-fixed until a new CI run passes the Android NDK Debug and Profile builds.

### Validation to run for this changeset

- bash tool/test_native_renderer.sh now runs two host CTest executables: the CPU reference renderer and GPU resource manager tests.
- GitHub Actions must confirm CMake tests, Flutter format/analyze/test, Android NDK build, and Debug/Profile APK packaging for this full tree.
- Physical-device checks are intentionally separate; CI success alone cannot accept P6.6.


## 2026-12-31 — P6.7 HardwareBuffer transport and GLES video-layer presenter

P6.7 adds a distinct native media transport above the initial P6.1–P6.5 source foundations. The Android path is MediaCodec → GPU-sampled ImageReader → HardwareBuffer → EGLImage/GL_TEXTURE_2D → GLES textured quad → Flutter SurfaceProducer texture. The Kotlin bridge is bounded to a single active session and one outstanding pull. JNI owns the native AHardwareBuffer reference; the renderer pins the imported resource through draw completion and releases it after the render fence, while the Image owner remains alive through the import/presentation callback.

Flutter receives a texture ID and exact MediaCodec PTS, not encoded image bytes. The editor uses that texture for the active video media layer while the normal Flutter composition continues to handle transforms and non-video visual layers. This is not yet a full native project compositor or overlapping-video renderer. JPEG persistent playback and random-access Preview remain compatibility/fallback routes. No output/export quality code was changed.

Validation remains open: native decoder output format support, import compatibility, crop/orientation/color, surface recreation, memory pressure, codec lifecycle, CI, Android packaging, and Xiaomi 12 acceptance.
