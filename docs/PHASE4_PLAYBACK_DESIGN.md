# Phase 4 — Playback and Frame Scheduling Design

> **Status:** **COMPLETE for the agreed single-active-video scope.** Phase 4.7 integrated persistent MediaCodec → rational scheduler → Preview passed the user-reported **41/41 Xiaomi 12 checklist, 0 failed, 0 skipped**. The user confirmed CI/build closeout; CI #381 completed successfully, including automated tests and Debug/Profile APK builds. Documentation-sync runs #382–#384 were intentionally cancelled by the user to conserve usage, not because of failures. Optional VFR coverage, directional prefetch, and multi-video overlap remain deferred follow-ups. Phase 3 remains open by explicit user direction.
> **Phase 3:** The user explicitly instructed that Phase 3 must remain open for future editor work. Do not close Phase 3.

> **2026-12-31 playback UI rollout:** Editor Play is now enabled and routes active video clips through the persistent MediaCodec controller, with a frame-clock path for gaps/generated-only compositions and random-access Preview fallback on persistent-session errors. The implementation has not been tested in this update and still needs CI plus Xiaomi 12 verification. Phase 4's earlier 41/41 acceptance is historical evidence for the prior integrated single-active-video test scope; it does not certify this newly enabled production UI path. Audio mixing remains Phase 7; simultaneous overlapping video playback remains deferred.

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
- `lib/editor/editor_screen.dart`: the existing Timeline scroll maps to `_playheadFrame`; Editor Play remains disabled. The editor schedules `PreviewFrameController` synchronization after layout updates.
- `lib/engine/preview_frame_controller.dart`: evaluates active video clips, maps source frames through rational project FPS, owns latest-wins requests, rejects stale completions, keeps the last valid frame during a replacement seek, and releases frames when source/layer identity changes.
- `lib/engine/android_frame_provider.dart` and `tool/android/MediaCodecFrameDecoder.kt`: provide actual output PTS, JPEG bytes, and source rotation metadata. Preview currently displays decoded video frames and still-image layers, with stored video thumbnails as transient fallbacks.

**Consequence:** the deterministic 4.1 control plane and 4.2 Android decoder are connected for seek/scrub Preview. This is not continuous playback: a monotonic frame callback driver and sustained-load decoder coordination remain necessary before Editor Play can be enabled.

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
**Accepted for this checkpoint.** The user reported 19/20 Phase 4.2b Android checks passed with no bug notes and confirmed CI #165 was green. Optional VFR coverage remains pending until a suitable sample is available; it is not a failure.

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
- **Portrait/landscape test — not tested in the 4.2a baseline:** this is a source-media orientation check, not a project-creation mode choice. The later 4.2b device checklist reported portrait and landscape processing passed.
- **Visual frame correspondence — deferred in the 4.2a build:** that revision's Preview was not connected to `AndroidFrameProvider`, so the imported filename did not demonstrate decoded output. Phase 4.3 now adds seek/scrub presentation; verify visual correspondence on the new APK.
- The two 4.2a gaps were tracked as untested/deferred rather than confirmed decoder bugs. The later 4.2b device checklist separately validated the native decoder, reporting 19/20 passed with no bug notes; optional VFR remains pending.

#### 4.2b — MediaExtractor/MediaCodec PTS-aware extraction
- Added `tool/android/MediaCodecFrameDecoder.kt`. The decoder selects the video track, seeks to the previous sync sample, feeds MediaCodec on the bounded native worker, and decodes forward until it can compare the nearest output frame on either side of the requested source time.
- The selected timestamp comes from `MediaCodec.BufferInfo.presentationTimeUs`; the bridge returns it as `timestampUs` with `timestampIsExact=true`. This means the reported PTS is the decoder's actual output PTS, not that every requested microsecond necessarily has a corresponding frame.
- Output uses Android's flexible YUV image planes, converts YUV_420_888 to a bounded JPEG frame only for the selected nearest-PTS candidate, and reports source rotation metadata separately. Unsupported image layouts/codecs return a controlled error; there is no silent fallback to approximate MediaMetadataRetriever timestamps.
- The extractor-provided `MediaFormat` includes codec-specific data such as `csd-0`/`csd-1`, which MediaCodec submits after `start()`; ordinary compressed input samples are queued without extra key-frame flags.
- Native decode has a 15-second wall-clock budget, a 1,200 decoded-frame limit, a maximum eight-request queue, and cooperative cancellation checked during decode. Dart cancellation now signals the active native request by ID.
- `tool/bootstrap_android.sh` installs the new decoder template into the generated Android host used by CI and local builds.
- Added Dart contract coverage for actual PTS reporting, rotation metadata, and cancellation while a native request is in flight.

**Validation evidence:** the user confirmed CI #165 was green and reported **19/20 device checks passed** with no bug notes. The one unchecked test—VFR when a suitable source is available—remains optional/pending. The decoder is accepted as a random-access frame provider, not as a realtime playback loop.

### 4.3 — Playback-to-Preview integration
**Accepted for this checkpoint — user-reported Android device acceptance 25/25 passed, 0 failed, 0 untested.**

Current implementation:
- `PreviewFrameController` evaluates active video clips from `EditorProject.evaluateAtFrame` at the canonical integer timeline playhead.
- It maps source frames to microseconds with rational project FPS, then submits requests to the MediaCodec provider.
- Latest-wins request identity, cancellation, generation checks, stale-result disposal, previous-frame retention during decode, and source-aware frame cleanup protect seeks and project/source changes.
- Editor Preview displays decoded JPEG video frames with source rotation metadata and imported still-image layers. Stored video thumbnails provide a transient fallback while a new frame is decoded.
- Timeline scrub/playhead changes drive this random-access Preview. No continuous playback clock or frame callback driver is connected yet; Editor Play stays disabled.

### Phase 4.3 Android device acceptance report
The user completed the full 25-item device checklist and reported **25/25 passed, 0 failed, 0 untested**. The passing checks include seek to the middle and end of a clip, repeated forward/back scrubbing, rapid scrubbing in both directions, final Preview correspondence, and rejection of stale decode results. The earlier CI #180 report (21/25 passed, 2 failed, 2 untested) is retained as historical context. The user later clarified that the apparent middle/end seek failures were a mistaken test interpretation and confirmed that seeking works. Phase 4.3 random-access seek/scrub Preview integration is accepted for this checkpoint.

**Scope boundary:** this acceptance covers random-access seek/scrub, not continuous playback. Keep Editor Play disabled until a monotonic frame callback driver, sustained decoder/Preview synchronization, and separate on-device playback acceptance are complete.

### Phase 4.3 diagnostic instrumentation

**Committed and exercised on-device.** CI #184 passed formatting, static analysis, the complete widget/unit test suite, and Debug/Profile APK packaging after adding a method-channel integration test that verifies Timeline swipes request increasing source timestamps. The subsequent diagnostic build was exercised in the user's complete 25/25 device acceptance.

The diagnostic trace is split across the handoff:
- [FlutterFrameTimeline]: synchronized Timeline offset and canonical playhead frame.
- [FlutterFramePreviewUI]: Preview synchronization for a project/playhead and listener notification after controller state changes.
- [FlutterFramePreview]: request identity, project/clip/asset IDs, timeline frame, source frame, requested source timestamp, returned decoder PTS, PTS delta, request latency, decoded dimensions/rotation, accepted presentation, stale-result disposal, cancellation, and Dart-side errors.
- Native Android tag FlutterFrameMedia: request arrival and queue depth, queue wait, requested timestamp, actual MediaCodec PTS and delta, worker/decode duration, returned dimensions/rotation, queue rejection, cancellation, and full decoder exceptions.

No imported file path or media bytes are written to logs. For one physical-device reproduction, clear logcat, open the same project/video, reproduce a seek to the middle and end, then collect the trace from Termux:

```sh
adb logcat -c
# Reproduce the two failed seeks in Flutter-Frame.
adb logcat -d -v time | grep -E 'FlutterFrameMedia|FlutterFrameTimeline|FlutterFramePreview'
```

Interpretation:
- No FlutterFrameTimeline frame change means Timeline scroll/playhead mapping did not run.
- Timeline change without a FlutterFramePreview request means Preview synchronization/controller target evaluation did not issue a decode.
- Request without native decode_request points to the Dart source resolver/open/method-channel boundary.
- Native request followed by decode_failed or decode_cancelled identifies native decoding/queue/cancellation behavior.
- decode_complete with target/actual PTS and low latency, but no frame_accepted, points to Dart validation or request-generation handling.
- frame_accepted and controller_notified without a visual Preview update isolates the remaining issue to Preview layer selection/rebuild/painting.

These remain useful diagnostic branches for future regressions. The reported Phase 4.3 seek/scrub acceptance issue is closed for this checkpoint based on the user's 25/25 on-device result.

Remaining work:
- Complete text, shape, and adjustment-layer composition and verify mixed visual-track ordering/transforms.
- Add widget/integration tests for actual Preview updates, rapid scrubs, multiple video layers, source replacement, project switching, and stale-result rejection.
- **Frame-clock driver implemented:** `PlaybackFrameDriver` samples `PlaybackScheduler` from the editor's Flutter `Ticker` and updates playhead/Timeline position. This is not a decoder integration and does not authorize production Play.
- Device-validate orientation, source-frame correspondence, rapid seeks, background/foreground, repeated editor lifecycle, unsupported/missing files, and memory cleanup.

### Continuous frame-clock driver — first implementation slice

**Implemented; CI #204 validation in progress.** The first CI attempt (#200) exposed a missing explicit Flutter scheduler import for `Ticker`; commit `a71be341` fixes it. CI #204 has passed formatting, static analysis, and automated tests; Debug/Profile APK packaging is still running. `lib/engine/playback_frame_driver.dart` wraps the deterministic `PlaybackScheduler` and accepts one `onVsync()` call per display callback. It samples the monotonic clock rather than accumulating frame deltas, emits only when the frame/status/generation changes, and stops requesting callbacks when the scheduler reaches an end boundary or pauses. The editor owns the Flutter `Ticker`, maps published snapshots to the fixed-center playhead and synchronized ruler/track offsets, and pauses on manual timeline scrolling, timeline edits, or app deactivation. The `PlaybackFrameDriver` unit tests cover irregular callback cadence, rational 30000/1001 FPS, pause/resume, boundary stop, seek, speed changes, restart, and disposal. A widget regression asserts that the Play button remains disabled.

**Important limitation:** the driver currently provides a deterministic frame clock and timeline synchronization only. The connected MediaCodec service remains random-access: every preview target is a timestamped decode request, not a sustained surface/decoder playback stream. Rapidly requesting every frame could cancel work before it completes or overload the one-shot decode path. Therefore Editor Play remains intentionally locked; do not treat the presence of a Ticker or a passing scheduler test as proof of continuous video playback.

Next engineering gate:
- Complete CI #200 format, analysis, tests, and Debug/Profile APK packaging.
- Measure and bound the decode-request handoff under consecutive target frames; avoid an unbounded queue and preserve latest-wins stale-result rejection.
- Only after sustained decode/presentation is demonstrated should a Debug-only device playback experiment be exposed. Then complete target-device playback acceptance before unlocking normal Play/Pause.

### 4.4 — Prefetch, memory, and observability

**First bounded handoff/cache slice implemented; not yet a completed playback pipeline.**
- `FrameDecodeQueue` is the Dart-side admission boundary for platform decoding. It allows one active decode and up to eight pending requests in the Preview controller, coalesces cancelled/superseded requests by clip stream, cancels work dropped by capacity pressure, and prioritizes visible-frame requests ahead of any future directional-prefetch request.
- `PreviewFrameController` now routes random-access seek/scrub work through the queue. Its retained-frame map is LRU ordered and bounded by a configurable estimated-byte budget (32 MiB by default, based on the current provider's maximum 1280×1280 output estimate). Evicted frames are disposed immediately.
- Diagnostics include queue active/pending/peak depth, started/completed/replaced/capacity-dropped/cancelled-before-start counts, bounded decode-latency samples, current/peak resident-frame estimates, and eviction counts.
- Automated tests exercise serialized execution, prioritization under bounded capacity, cancellation/coalescing, disposal, stale result disposal, retained-frame lifetime, and memory-budget eviction.

**Target-device acceptance (2026-12-30):** user-reported **29/29 passed, 0 failed, 0 untested**. Coverage included queue behavior under forward/reverse/rapid scrubbing, latest-result handling, multi-clip navigation, memory/cache stability and eviction, lifecycle/cancellation, Split/Delete/Undo/Redo, timeline zoom, audio/video Preview synchronization, and locked Play-state. This accepts the bounded queue/cache first implementation slice only.

- **Still open:** the queue currently receives visible Preview requests only; directional prefetch remains gated on real device latency measurements. The random-access seek/scrub API still performs a fresh MediaCodec operation per request. A separate persistent MediaCodec pull-session backend is now present, but it is not connected to `PlaybackFrameDriver` or `PreviewFrameController`; no sustained frame cadence or end-to-end Preview stream exists yet. Presentation-lateness/continuous-drop metrics must be added with the integrated playback stream, not inferred from seek/scrub samples.

### Persistent MediaCodec session backend — first bring-up slice

- **2026-12-30 — Persistent MediaCodec session backend, first slice:** added `MediaCodecPlaybackSession`, which keeps one `MediaExtractor`/`MediaCodec` pair alive across sequential frame pulls. The Android bridge now exposes start/next-frame/seek/close operations, permits at most two live playback sessions, rejects overlapping next-frame pulls for one session, uses the existing bounded native worker queue, and supports cancellation and deterministic cleanup. The first output after open/seek skips decoded frames earlier than the requested PTS. Dart `AndroidFrameProvider` exposes the matching API; contract tests cover sequential pulls without restarting the session, seek, cancellation, close, and provider disposal. **This is a backend bring-up only:** frames still travel as JPEG over MethodChannel, the API is not yet connected to `PlaybackFrameDriver`/`PreviewFrameController`, sustained FPS has not been measured, and Editor Play remains locked.
- The native bridge limits the process to two active playback decoder sessions and rejects a second concurrent frame pull for the same session. Calls run on the existing single native worker with its bounded queue.
- `nextPlaybackFrame` returns one JPEG frame with the actual output PTS, `null` for cancellation, or an explicit end-of-stream map. `seekPlaybackSession` flushes and repositions the same session; decoded frames before the requested seek PTS are discarded.
- The implementation intentionally shares the YUV-to-JPEG encoder with random-access Preview. This preserves a known payload contract for bring-up but still incurs per-frame conversion, allocation, platform-channel transfer, and Flutter image decode. A surface/HardwareBuffer-backed presentation transport may be required if measurements show JPEG cannot sustain the target cadence.
- **Validation boundary:** Dart fake-channel tests validate API sequencing and lifecycle only. CI must pass native compilation and all Dart tests. Physical-device frame sequence, cancellation responsiveness, session resource cleanup, CPU/memory, latency, and sustained output must be measured after a diagnostic integration is available. Do not unlock Editor Play from this backend-only milestone.

### 4.5 — Xiaomi 12 Android regression acceptance (passed)

**User-reported device acceptance (2026-12-30): 33/33 checklist items passed, 0 failed, 0 untested.** The six groups covered startup/integration, Timeline/Preview, editor interactions, application lifecycle, device stability, and locked playback-state regression.

This acceptance verifies the existing editor and random-access Preview/seek-scrub baseline on the user's Xiaomi 12. It does **not** test the persistent MediaCodec playback-session API, sequential decoder pulls, continuous Preview presentation, sustained FPS, or frame pacing. It is not authorization to unlock Editor Play.

### Persistent-session diagnostic sheet — first implementation slice (2026-12-31)

**Implemented in `lib/editor/persistent_playback_diagnostics_sheet.dart`; CI and physical-device verification remain pending.** In Debug/Profile builds, open **Editor → More actions → Playback diagnostics** after importing a video.

The diagnostic sheet:
- Opens one persistent `MediaExtractor`/`MediaCodec` session for the selected imported video.
- Uses a Flutter `Ticker` to request one next frame only after the previous pull has completed; per-session pulls do not overlap.
- Presents the latest returned JPEG frame and reports total frame count, observed frame-arrival FPS over a bounded 60-sample window, last pull latency, actual output PTS, PTS delta, in-flight state, EOS, and errors.
- Offers a +1 second seek on the same session and Stop/Release, with cancellation of an active pull and deterministic close.
- Closes the session on inactive/background lifecycle or when the sheet is disposed. It reuses the editor's existing `AndroidFrameProvider`.

**Important boundary:** the sheet is not connected to production `PlaybackFrameDriver`, `PreviewFrameController`, or normal Editor Play. It is an isolated device diagnostic, not continuous editor playback. It currently does not measure displayed-frame drops/lateness or total presentation throughput; the FPS shown is based on sequential pull-arrival timestamps, not confirmed screen presentation FPS.

#### Pending physical-device acceptance
- [ ] Start the same test video repeatedly and confirm the persistent session opens/closes without resource leakage.
- [ ] Pull sequential frames and confirm output PTS advances monotonically (allowing source-specific timestamp gaps).
- [ ] Seek +1 second while the session is active and verify the following PTS is at/after the requested position without reopening the session.
- [ ] Confirm EOS, native error, and cancellation paths leave the sheet usable and release the session.
- [ ] Background/foreground the app, close/reopen the editor, switch projects, and verify session cleanup/reopen behavior.
- [ ] Record observed pull FPS/cadence, pull latency, PTS deltas, CPU/RAM and device temperature; compare with visible frame update cadence.
- [ ] Inspect JPEG-over-MethodChannel cost before selecting a texture/Surface/HardwareBuffer-backed transport.

Only after this gate and sustained presentation integration pass should the normal Editor Play path be considered for device acceptance.

### Phase 4.7 — Persistent Playback Integration & Presentation (ACCEPTED — 41/41 Xiaomi 12)

**Debug/Profile entry:** Editor → More actions → Persistent Preview playback test. The user must position the playhead within exactly one active video clip. This initial integration intentionally rejects multi-video overlap; multi-stream coordination is not yet part of the gate.

#### Integrated path
- `PersistentPlaybackFrameSource` abstracts the persistent session API exposed by `AndroidFrameProvider`.
- `PersistentPreviewPlaybackController` joins the persistent decoder pulls to `PlaybackScheduler` and `PlaybackFrameDriver`, while using the existing Flutter Ticker as the vsync callback.
- `PreviewFrameController` owns the currently displayed persistent frame for the selected clip and suppresses random-access decoding for that clip while the stream owns it. Releasing the stream returns the clip to the ordinary seek/scrub path.
- Backpressure is bounded to one in-flight native pull and one pending decoded frame. Superseded, cancelled, late, or out-of-order frames are disposed rather than retained.
- The test panel includes same-session +1 second seek. It cancels and awaits an outstanding pull before requesting native seek, then resumes the scheduler only if playback was active.

#### Metrics and interpretation
- **Pull FPS:** rate of decoded frame arrivals from the persistent source.
- **Preview publish FPS:** rate of Preview frame updates that pass a Flutter post-frame callback. This is not a measurement of physical display scanout or confirmed panel-presented FPS.
- **Lateness/drop:** frames arriving more than one nominal frame interval behind the scheduler target are dropped; smaller positive lateness is counted separately.
- **PTS:** last decoder PTS, PTS delta, large-gap events, and out-of-order frame count are reported. The values are diagnostic and must be interpreted against the source's actual PTS behavior.
- **Latency:** the last persistent pull duration and maximum/average observed presentation lateness are reported. Sample windows are bounded.

#### Automated and Xiaomi 12 acceptance
- [x] CI format, static analysis, unit/widget tests, Debug APK and Profile APK all pass for the integrated revision.
- [x] Open the Debug/Profile panel on a single active video and verify the first decoded frame appears in the editor Preview.
- [x] Confirm the playhead advances from the same scheduler that chooses Preview frames; compare continuous visible motion with Preview publish FPS.
- [x] Confirm same-session +1 second seek changes output PTS without reopening the MediaCodec session.
- [x] Run sustained playback and record observed pull FPS, Preview publish FPS, pull latency, PTS deltas/gaps, late frames, dropped frames and out-of-order frames. Do not substitute frame-arrival rate for physical display FPS.
- [x] Test short and long clips, clip-end behavior, EOS, decoder error, rapid stop/restart, cancellation while a pull is active, sheet close, app background/foreground and editor disposal; verify native session release.
- [x] Record CPU, memory, device temperature and visible stutter on Xiaomi 12. Do not invent numeric acceptance thresholds before collecting the baseline.
- [x] The integrated test path is accepted; the normal Editor Play control remains unchanged and locked in this commit. Production UI rollout is a separate decision.

**Accepted state:** integration code and automated tests are present; the user-reported Xiaomi 12 integrated playback gate passed **41/41, 0 failed, 0 skipped** for the tested single-active-video scenario. CI #381 passed the workflow's automated tests and Debug/Profile APK build steps. This closes Phase 4 at the agreed scope and opens Phase 5; optional VFR coverage, directional prefetch, and multi-video overlap remain deferred.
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

- Do not enable the Editor Play button until a continuous monotonic frame driver, sustained decode/Preview synchronization, and target-device playback acceptance are complete. PTS-aware decoding and seek/scrub Preview integration alone do not prove realtime playback.
- Do not use a test fake as evidence of media decoding or Preview playback.
- Do not add an unbounded frame queue, speculative prefetch, or arbitrary cache constants.
- Do not add a custom C++/Skia/Vulkan renderer in Phase 4; Phase 6 owns that.
- Do not implement keyframe/effect evaluation, audio mixing, or export here.

## 8. Decision log

- **2026-12-31 — Phase 4 closeout / Phase 5 handoff:** user confirmed the CI/build closeout after 41/41 Xiaomi 12 integrated playback checks. CI #381 passed automated tests and Debug/Profile APK build steps. Documentation-sync runs #382–#384 were intentionally cancelled by the user to conserve usage and are not CI failures. Phase 4 is complete for the accepted single-active-video scenario; VFR coverage, directional prefetch, and multi-video overlap are deferred. Phase 5 begins separately with typed clip-local animation and an acyclic effect-graph model. Phase 3 remains open.

- **2026-12-31:** Phase 3 stays open by explicit user direction after latest APK checks were reported safe. Phase 4 work resumes in parallel; the Debug/Profile persistent-session diagnostic sheet is implemented but awaits CI and Xiaomi 12 acceptance. Editor Play stays locked.
- **2026-12-30:** Completed a source-level architecture study of AbsentMotion's playback loop, per-layer VideoLibrary sessions, PTS-aware VideoDecoder, ImageReader/HardwareBuffer handoff, dedicated EngineThread, JNI/C++/Skia composition, GPU recovery/resource management, and bounded PreviewCache/LiveHandoff. Adapt the separation, latest-wins requests, generation checks, explicit ownership, and measurement-first optimization; do not copy its implementation or performance constants.
- **2026-12-30:** Flutter-Frame audit confirmed the canonical frame/project/media foundations already exist. Implemented Phase 4.1 scheduler/contracts, then closed its Android acceptance gate after the user reported 23/23 checks passed; CI/build runs #155 and #156 completed all steps successfully. Began Phase 4.2a with a native `MediaMetadataRetriever` baseline; CI #161 passed and the first device report was 19/21. Later replaced the approximate extraction path with PTS-aware MediaExtractor/MediaCodec decoding in Phase 4.2b; the user reported 19/20 device checks passed with no bug notes and confirmed CI #165 green. Began Phase 4.3 by connecting the decoder to Preview for random-access timeline seek/scrub. Continuous playback remains deferred.


- **2026-12-30 — Phase 4.4 device regression:** user-reported 22/22 checks passed for editor startup/integration, Timeline/Preview, editor interactions, lifecycle, and locked Play-state regression. This does not validate continuous playback.
- **2026-12-30 — Bounded decode pipeline first slice:** added a serial Dart admission queue (one active + up to eight pending in the Preview controller), per-clip cancellation/coalescing, visible-frame priority, bounded LRU frame retention (32 MiB default), and queue/memory diagnostics with automated tests. Persistent native decode sessions, measured directional prefetch, sustained Preview presentation, and device playback acceptance remain blocked.

### Xiaomi 12 diagnostic acceptance — 2026-12-31

The user reports **22/22 listed checks passed, 0 failed, 0 untested** for the persistent MediaCodec diagnostic sheet. Coverage includes panel/video/session startup, first and sequential frames, monotonic PTS progression, same-session +1 second seek, stop/restart, EOS, cancellation, background/foreground, sheet disposal, repeated lifecycle, observed frame-arrival FPS, pull latency, PTS delta, CPU/RAM, temperature, and visible frame changes.

**Accepted:** the diagnostic harness and exercised persistent decoder/session lifecycle on the target device.

**Not yet accepted:** sustained production Preview presentation, displayed-frame FPS, frame-drop/lateness metrics, and normal Editor Play. Arrival FPS must not be presented as screen FPS. Keep Editor Play disabled pending integration and a separate sustained-presentation acceptance gate.



### Xiaomi 12 integrated playback acceptance — 2026-12-31

**User-reported result: 41/41 passed, 0 failed, 0 skipped.**

- **A. Preview integration (7/7):** panel open, single active clip, playback start, first/subsequent frames, scheduler playhead progression and continuous visible motion.
- **B. Frame/time synchronization (6/6):** monotonic PTS, correct PTS delta, no out-of-order Preview frames, late-frame detection/handling and bounded frame accumulation.
- **C. Seek and controls (7/7):** +1s same-session seek, playback resume, Stop, restart, Stop during seek and clip-end playhead boundary.
- **D. Sustained performance (8/8):** pull FPS, Preview publish FPS, pull latency, average/maximum presentation lateness, frame-drop count, PTS-gap count, no disruptive stutter and no abnormal sustained degradation.
- **E. Lifecycle/stability (7/7):** EOS, safe decoder-error handling, active-pull cancellation, session release on panel close, background/foreground, repeated start/stop and native-resource release on editor disposal.
- **F. Xiaomi 12 observations (6/6):** CPU, RAM and temperature observed; memory did not continuously increase; no freeze/crash; visible motion stable.

**Acceptance boundary:** this closes Phase 4 for the integrated single-active-video persistent playback path tested on Xiaomi 12. The user supplied pass/fail results but no numeric measurements, so do not invent FPS, latency, CPU, RAM or temperature figures. Preview publish FPS remains a Flutter post-frame publication metric, not physical display scanout FPS. Optional VFR coverage, directional prefetch, and multi-video overlap are deferred follow-ups. The normal Editor Play control is unchanged by this closeout; production UI rollout is not implied by the Debug/Profile test panel. Phase 3 remains open and Phase 5 is active.


## 4.8 — Editor Play UI rollout (2026-12-31)

The normal Editor Play button is enabled and connected to the existing playback subsystems:

- When a video clip is active on Android, the editor opens one persistent MediaCodec session for that clip and advances its sequential frame pulls against the rational-FPS monotonic scheduler.
- At a clip boundary the session is closed and the next active video clip is opened; timeline gaps and compositions containing only generated visual layers use the monotonic frame driver.
- If opening or pulling a persistent video session reports an error, the editor returns to the existing random-access Preview decoder for that clip instead of leaving Play locked.
- Play/Pause, the fixed playhead, ruler/track scrolling, app lifecycle pause, and persistent decoder cleanup share the existing editor state and controller ownership.
- This is a single-active-video sequential playback path. It does not claim simultaneous overlapping video decode/compositing, real-time audio monitoring/mixing, full export audio, or production GPU renderer integration. Audio decode/mixing/export remains Phase 7 work.
- The user requested this source update without running tests. No test suite or APK build was run for this rollout. CI and physical Xiaomi 12 acceptance are required before reporting the newly enabled path as verified.



### 4.9 — Normal Play frame starvation and decode-cost correction (2026-12-31)

- Persistent Preview now publishes the newest monotonic decoder frame even when it arrives more than one nominal frame interval late. Lateness remains measured; frames that are genuinely out of PTS order are still rejected. This avoids a starvation loop where every sequential JPEG frame is discarded because the scheduler has advanced during decode.
- Continuous playback uses a dedicated output profile (720×1280 maximum, JPEG quality 82 by default) while random-access seek/scrub retains its higher-quality profile.
- Android now downsamples the YUV 4:2:0 planes directly into the bounded NV21 output before JPEG encoding. It no longer creates a full-resolution JPEG, decodes that JPEG into a Bitmap, scales it, and encodes it a second time.
- Automated coverage now expects a delayed but monotonic frame to be presented and checks the playback-only output profile. These changes reduce a known starvation/per-frame CPU cost path; they do not certify a target FPS or replace physical-device validation.

**Validation boundary:** CI and source-level verification remain required for this commit. No new Xiaomi 12 playback measurement is claimed here.


## 2026-12-31 — Native HardwareBuffer transport rollout

The persistent Editor Play source now prefers a separate Android API 29+ HardwareBuffer path: MediaCodec writes to a GPU-sampled ImageReader, JNI imports and samples the buffer through an EGLImage-backed GLES texture, and the native renderer presents the active video frame to a Flutter SurfaceProducer texture. This transport sends frame metadata through MethodChannel, not pixel byte arrays. The existing JPEG persistent decoder is used when native startup or texture setup fails; a later native frame/render failure exits the accelerated route and returns the editor to its JPEG random-access Preview clock path.

The native texture is the video media layer only. Flutter still evaluates the canonical project/timebase, runs the playback clock, applies the current clip transform/effect wrappers, and composes non-video UI layers. Multiple overlapping video layers, native full-scene composition, audio preview, and export remain outside this integration. This source rollout has not yet passed CI, Android NDK/Debug/Profile packaging, or Xiaomi 12 device acceptance.
