# Phase 4 — Playback and Frame Scheduling Design

> **Status:** Active. Phase 4.1 scheduler/contracts passed CI/build validation and the user-reported Android checklist 23/23. Phase 4.2a passed CI #161 and received a partial 19/21 device report. Phase 4.2b now implements MediaExtractor/MediaCodec decoding, actual output PTS reporting, nearest-frame selection, bounded decode work, and cooperative native cancellation; this revision still requires CI and physical-device validation. Preview handoff remains Phase 4.3.
> **Phase 3:** Passed for the current checkpoint, not a final/permanent sign-off. It remains reopenable for evidence-backed regressions or acceptance findings.
> **Reference:** [Comett1225/AbsentMotion](https://github.com/Comett1225/AbsentMotion), studied for architecture and engineering patterns only. Flutter-Frame remains an independent implementation.

## 1. Purpose and boundaries

Build a reliable Android-first playback pipeline that turns the canonical project-frame playhead into correct, timely Preview frames. Keep editor widgets thin: UI sends commands and displays state; playback scheduling, media decode coordination, frame ownership, and rendering are separate services.

Phase 4 includes playback clock/state, deterministic frame scheduling, request identity, cancellation/stale-result protection, Android video-frame decoding, Preview handoff, bounded prefetch, metrics, and device acceptance.

Not included here: keyframe interpolation/effect-graph evaluation (Phase 5), a custom C++/GPU renderer and GPU resource manager (Phase 6), audio mixing/export (Phase 7), or final performance certification (Phase 8). Audio may later be used as a playback clock source, but a full audio engine is not part of Phase 4.

## 2. AbsentMotion architecture study — findings

The study followed the Android execution path rather than treating the repository as a black-box player.

### 2.1 Playback clock and editor state

- `shared/kotlin/app/absentmotion/ui/editor/EditorScreen.kt` contains `PlaybackLoop`. It advances from Compose frame callbacks (`withFrameNanos`) and derives frame position from a monotonic-time anchor, start frame, rational project FPS, and playback speed. It does not accumulate a rounded frame duration over and over.
- The loop handles pause/resume, forward/reverse shuttle, looping, composition bounds, and optional audio-position synchronization. `EditorState` holds editor playhead/play state; the loop is the clock-driving part.
- `shared/kotlin/app/absentmotion/ui/editor/Preview.kt` observes renderer activity and adapts preview quality according to measured render time. Playback clock and image decoding/rendering are therefore not conflated.

### 2.2 Media decode coordination

- `android/src/main/kotlin/app/absentmotion/media/VideoLibrary.kt` owns a conflated request channel, reconciles active video layers, and manages a separate `Session` for each visible video layer.
- Each session has a conflated work queue and decoder lock. It rejects obsolete requests, avoids piling up old playhead positions, pools reusable decoders, and releases sessions no longer needed.
- `shared/kotlin/app/absentmotion/media/VideoDecoder.kt` indexes presentation timestamps and sync samples. It chooses whether to continue, join/skip, or seek based on decoder position, sync points, lateness, and codec capabilities. It preserves bounded nearby frames for reverse/nearby access and disposes superseded decoded frames.
- Android `MediaCodec` decodes into an `ImageReader`/surface path. `shared/kotlin/app/absentmotion/media/DecodedFrames.kt` wraps images and `HardwareBuffer` with explicit close/release semantics; `shared/cpp/ndk_images.cpp` implements the NDK image-reader bridge and waits for in-flight image operations before closing.
- `shared/kotlin/app/absentmotion/media/MediaBackend.kt` provides an abstraction between Android system media readers and an optional FFamp backend, with fallback/rescue paths. It is a backend choice, not part of the editor UI.

### 2.3 Engine thread and render path

- `android/src/main/kotlin/app/absentmotion/engine/EngineThread.kt` owns a dedicated Android `HandlerThread` for native engine operations. Scene/view changes are coalesced, and `requestRender` uses an atomic posted flag so many invalidations do not enqueue unlimited render callbacks.
- Video decode completion notifies the engine thread; render waits when the active video frame is not ready, then renders the current scene rather than displaying an arbitrary late frame.
- `android/src/main/kotlin/app/absentmotion/engine/NativeEngine.kt` is the Kotlin/JNI boundary. Decoded `HardwareBuffer` frames are passed into the native engine with timestamps, crop, and color information.
- `shared/cpp/engine.cpp` imports frame buffers as Skia images and manages GPU textures/resources. `shared/cpp/preview.cpp` composes the active scene, layer order, transforms, effects, guides, and selection overlay into the Preview surface.
- The native engine supports Skia Graphite/Vulkan and Ganesh/OpenGL paths, GPU checks/fallback, memory monitoring, deferred texture release, and persistent pipeline caches. Those are advanced native-renderer concerns, not prerequisites for the first Dart scheduler.

### 2.4 Cache and handoff

- `shared/kotlin/app/absentmotion/editor/PreviewCache.kt` contains bounded frame storage and a separate cache-frame decoder/player. It uses a worker thread, latest desired frame, a small ahead window, a decoded-image reuse pool, cache budgets, eviction, and generation/epoch checks.
- `shared/kotlin/app/absentmotion/ui/editor/RenderPreview.kt` uses `LiveHandoff` to avoid a visual gap when switching between cached frames and the live renderer. The last valid cached frame can remain visible until the live surface reports a sufficiently new render.
- This is an optional optimization layer. Flutter-Frame should first establish correctness and measure real device decode/render times before implementing a pre-render cache or choosing prefetch sizes.

### 2.5 Principles to adapt (not source to copy)

1. A monotonic playback clock owns timeline progression; decoder completion time must not become the playhead clock.
2. Timeline positions are integer frames and project FPS stays rational. Convert to timestamps at system boundaries, not as the canonical position.
3. Requests are latest-wins per clip/layer stream. Conflate obsolete work instead of building an unbounded queue.
4. Each async result carries project/session generation and request sequence. Reject stale completions even when underlying decoder cancellation is unavailable.
5. Keep one reusable decoder session per active source where practical; bound active work and every cache/resource pool.
6. Decode off the UI isolate. Use an explicit platform boundary and document frame/buffer ownership.
7. Keep composition/rendering separate from video decode. A decoded frame is an input to scene composition, not itself the whole project Preview.
8. Handle lifecycle, project changes, resource pressure, GPU/decoder failure, and disposal explicitly.
9. Measure Flutter-Frame on its target Android devices. Do not copy AbsentMotion's decoder limits, cache sizes, backend stack, or timing constants.

## 3. Flutter-Frame source audit

Audited source files on 2026-12-30:

- `lib/domain/project_model.dart`: `FrameTime` and rational frame-rate fields already provide an integer-frame timebase. `EditorProject.evaluateAtFrame` resolves visible active clips in deterministic track/clip order and maps timeline frame to source frame using `sourceInFrame + frame - startFrame`.
- `AssetReference` already stores imported URI, kind, duration, dimensions, MIME type, frame rate, codec, and audio metadata. `TimelineClip` stores timeline start/duration and source in-point.
- `lib/data/media_import_service.dart`: source media is copied to app-private project storage; metadata and thumbnails are recorded in the project model. This gives the later decoder a stable app-owned path to open.
- `lib/editor/editor_screen.dart`: `_playheadFrame` is currently UI-owned. The transport Play button is disabled and explicitly says playback is not implemented. Timeline scroll currently maps its center offset directly to the playhead. There is no playback controller, monotonic clock, frame scheduler, frame-provider contract, decoder session, cancellation gate, frame metrics, or decoded-frame Preview integration in the repository.
- `pubspec.yaml`: there is no video playback/decoding dependency. Phase 4.2 must choose a platform decoder strategy after checking Android API support and frame access needs, rather than quietly coupling the domain scheduler to a package.

**Consequence:** Phase 4.1 should establish the deterministic Dart control plane and test its invariants. It must not pretend that fake/test frames are real video playback. Phase 4.2 will implement the Android frame-provider adapter; Phase 4.3 will connect it to composition evaluation and the live Preview.

## 4. Architecture proposed for Flutter-Frame

- **PlaybackScheduler:** pure Dart state machine for stopped/paused/playing, seek, rational speed, boundary handling, and monotonic clock anchoring. It calculates every position from the anchor instead of accumulating rounded deltas.
- **MonotonicClock:** injectable time source. Production uses a stopwatch-backed clock; tests use a manually advanced clock.
- **FrameRequest / FrameTicket:** immutable identity containing project, clip, asset, timeline frame, source frame, session generation, and request sequence; ticket carries cooperative cancellation.
- **FrameRequestGate:** latest-wins validity gate per clip stream. A seek, project switch, stop, or disposal invalidates the previous generation. A provider may finish late, but the consumer must not publish an obsolete result.
- **FrameProvider / FrameResult / DecodedVideoFrame:** async boundary for platform decoders. Requests can carry a resolved source timestamp; decoded results expose estimated memory size, explicit disposal ownership, and whether the reported presentation timestamp is exact or approximate.
- **PlaybackMetrics:** bounded counters and latency samples for requests, presentations, drops, stale/cancelled results, and decode latency.

These are independent contracts, not an assumption that Flutter-Frame should reproduce AbsentMotion's Kotlin class names or C++ engine.

## 5. Implementation order and status

### 4.1 — Deterministic scheduler and contracts
**Current implementation slice.**
- Playback state machine with monotonic clock injection and rational frame-rate/speed math.
- Exact seek/pause/resume/stop/end-of-composition rules.
- Request identity, per-clip latest-wins gate, cooperative cancellation, and generation invalidation.
- Async frame-provider/resource ownership interface and bounded playback metrics.
- Deterministic unit tests with a fake clock and fake frame resources.
- No UI Play enablement and no real decoding in this sub-phase.

### 4.2 — Android frame provider
**Active. 4.2a baseline passed CI #161 and has a partial 19/21 device report; 4.2b MediaCodec implementation is committed and awaiting CI and physical-device validation.**

#### 4.2a — MediaMetadataRetriever extraction baseline
- `tool/android/AndroidFrameBridge.kt` is installed into the generated Android host by `tool/bootstrap_android.sh`; `MainActivity` exposes it through `com.flutterframe/media_frames`.
- `lib/engine/android_frame_provider.dart` implements the Dart `FrameProvider` contract, resolves app-private asset paths, opens and reuses per-asset retriever sessions, forwards explicit source timestamps, and owns the returned JPEG byte buffer until `dispose()`.
- Native frame extraction runs off the platform UI thread with a one-worker executor and an eight-request bounded queue. Output size is bounded by provider width/height settings and native validation.
- The initial adapter uses `OPTION_CLOSEST`, returns the requested/clamped time as a target-time label, and sets `hasExactPresentationTimestamp=false`. Android's API documentation explicitly states that a nearby representative frame may be returned when no exact frame exists at the requested timestamp; therefore this path is a seek/extraction baseline, not exact PTS reporting or realtime playback.
- `FrameRequest.sourceTimeMicroseconds` is optional in the general contract; the Android adapter rejects requests where the upstream source-time mapping has not been supplied. This keeps CFR/VFR timebase mapping out of the native bridge.
- Automated Dart tests cover method-channel behavior through a fake bridge, path-session reuse, cancellation, accuracy labeling, and disposal.
- **CI:** [run #161](https://github.com/whyuu19/Flutter-Frame/actions/runs/52708156026) passed format, analysis, automated tests, Debug/Profile APK builds, and artifact uploads.

#### 4.2a physical-device report (2026-12-30)
- The user reported 19/21 checklist items marked passed.
- **Portrait/landscape test — not tested:** this is a source-media orientation check, not a project-creation mode choice. Validate with separate portrait-recorded and landscape-recorded source videos when available.
- **Visual frame correspondence — deferred/not observable in current UI:** the editor Preview is not connected to `AndroidFrameProvider` yet. The filename-only Preview is expected at this stage and does not display decoded output. The provider returns JPEG bytes to its caller; a diagnostic harness or Phase 4.3 Preview handoff is needed to compare multiple source-time requests visually.
- The two items are tracked as untested/deferred, not as confirmed decoder bugs. The user marked extraction and byte readability as passed; those assertions count as device evidence only if observed through a separate diagnostic/log/test route, not from the media filename label alone.

#### 4.2b — MediaExtractor/MediaCodec PTS-aware extraction
- Added `tool/android/MediaCodecFrameDecoder.kt`. The decoder selects the video track, seeks to the previous sync sample, feeds MediaCodec on the bounded native worker, and decodes forward until it can compare the nearest output frame on either side of the requested source time.
- The selected timestamp comes from `MediaCodec.BufferInfo.presentationTimeUs`; the bridge returns it as `timestampUs` with `timestampIsExact=true`. This means the reported PTS is the decoder's actual output PTS, not that every requested microsecond necessarily has a corresponding frame.
- Output uses Android's flexible YUV image planes, converts YUV_420_888 to a bounded JPEG frame only for the selected nearest-PTS candidate, and reports source rotation metadata separately. Unsupported image layouts/codecs return a controlled error; there is no silent fallback to approximate MediaMetadataRetriever timestamps.
- The extractor-provided `MediaFormat` includes codec-specific data such as `csd-0`/`csd-1`, which MediaCodec submits after `start()`; ordinary compressed input samples are queued without extra key-frame flags.
- Native decode has a 15-second wall-clock budget, a 1,200 decoded-frame limit, a maximum eight-request queue, and cooperative cancellation checked during decode. Dart cancellation now signals the active native request by ID.
- `tool/bootstrap_android.sh` installs the new decoder template into the generated Android host used by CI and local builds.
- Added Dart contract coverage for actual PTS reporting, rotation metadata, and cancellation while a native request is in flight.

**Validation gate:** CI #164 passed format, analysis, and unit tests; Debug APK packaging was in progress at the last status check. This follow-up triggers another CI run. Physical-device decoding remains pending. This implementation is a random-access frame extraction baseline, not realtime playback. Test PTS selection, portrait/landscape rotation, codec behavior, cancellation, memory, and repeated open/close on real imported media before accepting 4.2b. Preview integration remains Phase 4.3.

### 4.3 — Playback-to-Preview integration
- Drive the editor playhead from `PlaybackScheduler`, not independent widget timers.
- Resolve active clips through `EditorProject.evaluateAtFrame`; issue one current frame request per active video clip.
- Submit decoded frame results to a composition/preview boundary; keep still images/text/shapes in the same layer ordering.
- Keep last valid Preview frame during transient decode delay; never show future/out-of-order frames.
- Connect play/pause/seek and timeline scrub without disturbing Phase 3 layout and gestures.

### 4.4 — Prefetch, memory, and observability
- Add a small bounded directional prefetch policy only after measured decode latency is known.
- Bound decoder count, pending requests, decoded frames, and byte budget; evict/release explicitly.
- Record decode latency, presentation lateness, dropped/stale/cancelled frames, queue depth, and estimated resident bytes.
- Consider pre-render/cache handoff only if target-device measurements justify the complexity.

### 4.5 — Android acceptance
- Test imported video playback, pause/resume, exact seek, continuous and rapid scrub, end/loop behavior, multiple video layers, missing/corrupt media, project switch, app background/foreground, repeated editor open/close, and cleanup.
- Confirm UI responsiveness and memory stability on the actual target Android device.

## 6. Core invariants and test matrix

- [ ] Every playback position is derived from a monotonic anchor and rational frame rate; no accumulated per-frame rounding drift.
- [ ] Cover rational frame rates including 24/1, 25/1, 30/1, 60/1, and 30000/1001.
- [ ] Playback state transitions are deterministic; play/pause/stop/seek/dispose are idempotent where appropriate.
- [ ] End-of-composition pauses on the last valid frame (durationFrames - 1); restarting at an ended boundary starts from the appropriate edge.
- [ ] Changing speed re-anchors without a time jump; forward and reverse boundaries are clamped.
- [ ] Each clip stream has at most one current request identity; a newer request invalidates the earlier completion for that same clip.
- [ ] A project/session generation change invalidates every outstanding ticket and signals cooperative cancellation.
- [ ] Separate clip streams for the same composition frame remain independently valid.
- [ ] A stale decoded resource is disposed rather than presented.
- [ ] Provider contracts specify asynchronous work and explicit frame/resource disposal.
- [ ] Metrics counters are monotonic and latency sample storage is bounded.
- [ ] Format, static analysis, automated tests, Debug/Profile APK builds pass.
- [ ] Real Android device acceptance is completed before calling Phase 4 complete.

## 7. Explicit non-goals

- Do not enable the Editor Play button while the active Android provider only returns approximate MediaMetadataRetriever frames; require PTS-aware decoding and Preview integration first.
- Do not use a test fake as evidence of media decoding or Preview playback.
- Do not add an unbounded frame queue, speculative prefetch, or arbitrary cache constants.
- Do not add a custom C++/Skia/Vulkan renderer in Phase 4; Phase 6 owns that.
- Do not implement keyframe/effect evaluation, audio mixing, or export here.

## 8. Decision log

- **2026-12-30:** Phase 3 accepted for the current checkpoint, not final/permanently closed. Phase 4 kickoff authorized.
- **2026-12-30:** Completed a source-level architecture study of AbsentMotion's playback loop, per-layer VideoLibrary sessions, PTS-aware VideoDecoder, ImageReader/HardwareBuffer handoff, dedicated EngineThread, JNI/C++/Skia composition, GPU recovery/resource management, and bounded PreviewCache/LiveHandoff. Adapt the separation, latest-wins requests, generation checks, explicit ownership, and measurement-first optimization; do not copy its implementation or performance constants.
- **2026-12-30:** Flutter-Frame audit confirmed the canonical frame/project/media foundations already exist. Implemented Phase 4.1 scheduler/contracts, then closed its Android acceptance gate after the user reported 23/23 checks passed; CI/build runs #155 and #156 completed all steps successfully. Began Phase 4.2a with a native `MediaMetadataRetriever` adapter, Dart provider, bounded worker queue, explicit source timestamp input, approximate-timestamp marker, and Dart tests. CI #161 passed format/analyze/test and Debug/Profile APK build/upload. The first device report recorded 19/21 passed; portrait/landscape coverage is untested and visual frame correspondence is deferred pending diagnostic/Preview presentation. MediaCodec/MediaExtractor PTS-aware decode and Preview integration remain outstanding.
