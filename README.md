# Flutter Frame

A mobile-first video and motion editor built with Flutter.

## Product direction

**Workspace and UX:** CapCut-inspired mobile editing workflow: preview, multi-track timeline, media library/import, effects, text, animation/keyframe controls, adjustments, and export.

**Rendering engine:** independently implemented AbsentMotion-inspired architecture. Study general engineering patterns such as frame scheduling, effect graphs, GPU resource management, caching, and preview/export separation; do not copy proprietary source code, assets, or branding.

Use one shared project model for editing, preview, and export. Keep interactive preview responsive and apply a separate quality/resource policy to final export.

## Non-negotiable product direction: AbsentMotion architecture + CapCut experience

This is the established product direction, not a new proposal:

**Flutter-Frame combines the architectural approach of AbsentMotion with the visual design and editing experience of CapCut. These references have different jobs and must never be conflated.**

### 1. AbsentMotion is the engineering/architecture reference

Study AbsentMotion (https://github.com/Comett1225/AbsentMotion) for engineering patterns and system organization, including:

- Clear boundaries between presentation, editor state, project/scene data, media services, and rendering responsibilities.
- A structured timeline/scene model that can be evaluated independently of widgets and screen layout.
- Dedicated media-import and media-library workflows rather than putting file I/O and metadata work inside UI components.
- Asynchronous, controlled work for media processing, project persistence, and other expensive operations.
- A native rendering direction, including a deliberate boundary between the Flutter/Dart application layer and native C++/GPU work where appropriate.
- Rendering concepts such as deterministic frame scheduling, effect/dependency graphs, resource lifetime management, caching, and explicit preview-versus-export policies.
- Testable domain logic and replaceable services so platform I/O does not make core behavior difficult to test.

These are architectural references and learning targets. They do **not** mean Flutter-Frame must reproduce AbsentMotion's exact module names, implementation, language choices, internal APIs, dependencies, or platform structure. Choose the implementation that fits Flutter-Frame's own requirements and validate it with tests and device measurements.

### 2. CapCut is the visual/product-experience reference

Study CapCut for how the user sees and operates the editor, including:

- The overall mobile editing workspace and its visual hierarchy.
- Preview canvas, timeline placement, track/layer presentation, and media-library access.
- Contextual toolbars and editing controls that respond to the selected item.
- Direct manipulation: selecting, dragging, trimming, splitting, zooming, and arranging timeline content.
- Text, effects, transitions, keyframe, audio, and adjustment workflows as they are implemented over time.
- Clear touch targets, compact use of screen space, understandable feedback, and a coherent editing flow.

CapCut is a UX/design reference, not an instruction to copy its proprietary assets, branding, source code, or pixel-for-pixel interface. Flutter-Frame must have its own identity and implementation.

### 3. How the two references fit together

The architecture is the foundation underneath the experience:

| Concern | Guiding reference | Flutter-Frame rule |
|---|---|---|
| Screen layout and editing workflow | CapCut | Build a familiar, mobile-first editing experience with original UI implementation |
| Timeline and project data | AbsentMotion architecture | Keep canonical project/scene data independent from widget state |
| Media import/library | AbsentMotion architecture | Use dedicated services, app-private asset management, metadata handling, and recoverable references |
| Editing interactions | CapCut experience + independent domain logic | Make interactions feel direct while all edits update the shared project model |
| Playback/frame scheduling | AbsentMotion architecture | Use controlled frame requests, cancellation, stale-result handling, and bounded work |
| Effects and animation | AbsentMotion architecture + CapCut workflows | Build a typed, testable effect/keyframe model and expose it through contextual UX |
| Native rendering/GPU resources | AbsentMotion architecture | Develop our own native boundary, renderer, resource lifecycle, and fallback strategy |
| Preview and export | Both: architecture underneath, UX above | Share one project definition but use distinct responsiveness and quality/resource policies |

### 4. Non-negotiable engineering rules

1. **Do not let the UI become the engine.** Widgets present state and dispatch intent; domain/application services own editing operations and workflows.
2. **Keep one canonical project model.** Timeline edits, preview evaluation, save/load, and export must describe the same project rather than maintain conflicting copies.
3. **Keep expensive work off the UI thread.** Import, metadata extraction, decoding, rendering, and export must be asynchronous and bounded.
4. **Separate services by responsibility.** Media import, media-library management, project storage/save queue, playback, rendering, and export should have clear contracts and replaceable implementations.
5. **Design preview and export separately.** Preview prioritizes responsiveness; export prioritizes output quality and correctness. Both consume the same project/effect definitions.
6. **Make time deterministic.** Use the project's canonical frame/timebase for timeline operations, frame scheduling, keyframes, and export timestamps.
7. **Manage resources explicitly.** Textures, frames, decoded media, caches, and native resources need bounded lifetimes, cleanup, and memory-pressure handling.
8. **Test boundaries independently.** Unit-test domain logic; test services with fakes; test widgets for interaction; and verify real Android picker, keyboard, media, playback, and performance behavior on-device.
9. **Measure before optimizing.** Do not copy performance claims, cache sizes, or device assumptions from AbsentMotion. Benchmark Flutter-Frame on its actual target devices.
10. **Preserve originality.** Reimplement ideas and general engineering patterns; do not copy proprietary source, artwork, branding, or protected UI assets.

### 5. How this governs the roadmap

- **Phases 0–3:** Establish the project model, persistence, media workflow, and CapCut-inspired editing workspace while keeping UI, domain, and data responsibilities separated.
- **Phase 4:** Build playback and frame scheduling as an engine subsystem, not as ad-hoc timers or decoding inside widgets.
- **Phase 5:** Clip-local transform keyframes are authored from the Timeline and Inspector, interpolated deterministically, and applied to Preview transforms. Effect/filter graphs can target clips or full-scene adjustment layers; effect, filter, and font presets have local preview thumbnails. Implementation is complete for this scope; CI and Xiaomi 12 acceptance remain release gates. See docs/PHASE5_ANIMATION_EFFECT_GRAPH.md.
- **Phase 6:** Develop the independent native renderer and GPU resource manager behind a clear interface; P6.2–P6.5 now have source-level GLES3/Flutter SurfaceProducer, HardwareBuffer/EGLImage import primitives, pinned-resource budgeting/eviction, and surface lifecycle handling. P6.6 automated CI/build verification is the next gate; physical Xiaomi 12 and lower-memory device acceptance, decoder-to-HardwareBuffer integration, full scene composition, and production Preview switchover remain pending. The existing JPEG Preview remains the production compatibility route.
- **Phase 7:** Build audio and export as controlled pipelines using the same project/effect definitions as preview.
- **Phase 8:** Validate the complete architecture and CapCut-inspired workflow with device benchmarks, lifecycle tests, recovery tests, and usability checks.

**Priority rule:** Phase 3 remains OPEN and is expanded under the 2026-12-31 Editor Workspace Upgrade scope in [docs/PHASE3_EDITOR_WORKSPACE_SCOPE.md](docs/PHASE3_EDITOR_WORKSPACE_SCOPE.md). The latest Timeline rule supersedes the earlier fully non-magnetic behavior: a soft, user-toggleable Playhead magnet may attract either the start or end edge of a dragged clip; ruler ticks and neighbouring clips remain non-magnetic, and scrubbing itself never snaps. Keep same-lane overlap prevention and project-duration boundaries as independent domain constraints. Visual stacking order is independent of Group Lane/category membership; audio is excluded from the visual stack. Preserve accepted work and do not close Phase 3 until its implementation, CI, and device acceptance gates are met.



- **2026-12-31 — Phase 4.7 integrated persistent Preview playback:** connected the persistent Android MediaCodec pull session to `PlaybackScheduler`/`PlaybackFrameDriver` and `PreviewFrameController` through a one-in-flight-pull, one-pending-frame controller. Added a Debug/Profile-only **Persistent Preview playback test** panel with same-session +1s seek, pull FPS, Flutter Preview post-frame publication FPS, PTS-gap, lateness/drop/out-of-order and latency metrics. The user subsequently reported **41/41 Xiaomi 12 integrated playback checks passed, 0 failed, 0 skipped**, covering Preview integration, PTS/order, seek/stop/restart, sustained performance, lifecycle/resource cleanup, and device observations. This accepts the Phase 4.7 device gate for the tested single-video path; Preview publish FPS remains distinct from physical screen scanout FPS. The user confirmed CI/build closeout, so Phase 4 is now **Complete for this agreed scope**. Optional VFR coverage, directional prefetch, and multi-video overlap remain deferred follow-ups. Keep Phase 3 open.
- **2026-12-31 — Persistent-session diagnostic device acceptance:** the user completed the Xiaomi 12 checklist and reported **22/22 passed, 0 failed, 0 untested**: panel/video/session opening, first and sequential frames, increasing PTS, same-session +1s seek, stop/restart, EOS, cancellation, background/foreground, panel disposal, repeated open/close, observed frame-arrival FPS, pull latency, PTS delta, CPU/RAM, temperature, and visual frame changes. This accepts the persistent-session diagnostic harness and its tested lifecycle/measurement paths on the device. It does **not** establish displayed-frame FPS, frame-drop/lateness behavior, sustained production Preview presentation, or full playback readiness. Keep Editor Play disabled; Phase 4 remains active and Phase 3 remains open.

## Direction-change log

- **2026-12-31 — Phase 5 implementation completed for the agreed scope:** functional clip-local transform keyframes now have Timeline authoring, visible keyframe markers, Inspector controls, deterministic interpolation, and keyframe-aware Preview transforms. Effect and filter adjustment layers apply to the composited Preview. Shape/Effects/Filter categories, contextual toolbar actions, and locally generated effect/filter/font thumbnails are corrected. Speed, Slow Motion, and Speed Curve remain grouped inside one clearly labelled UI-preview panel until retiming is implemented. Third-party asset policy and Material Icons Apache 2.0 provenance are documented in THIRD_PARTY_NOTICES.md. CI and Xiaomi 12 acceptance are still required before formal closeout.


- **2026-12-31 — Phase 6.2–6.6 implementation summit (single changeset):** added an opt-in OpenGL ES 3/EGL backend with Flutter SurfaceProducer output texture, native surface attach/resize/cleanup, a constrained RGBA8 HardwareBuffer-to-EGLImage/GL texture import primitive with explicit native reference ownership and GPU completion wait, a render-thread-owned resource manager with memory-class-derived budget, LRU eviction, pin/deferred release and memory-pressure trim, plus failure diagnostics and event-driven surface recreation. The ordinary MediaCodec/JPEG Preview remains untouched. This is source implementation, not Phase 6 acceptance: the imported buffer is not yet connected to MediaCodec/ImageReader or scene sampling; production composition, automated native lifecycle instrumentation, Xiaomi 12/lower-RAM visual and stress tests remain open. CI #387 passed formatting, analysis, and all 129 Flutter tests but exposed an Android NDK compile error: native_renderer_jni.cpp lacked GLES2/gl2ext.h for the GL_OES_EGL_image function-pointer typedef. The missing extension header is corrected in the follow-up commit; full NDK Debug/Profile CI remains pending.

- **2026-12-31 — Phase 6.1 native host foundation implemented:** added a tracked CMake/NDK library template, a deterministic C++ CPU reference renderer, JNI opaque-handle registry, serialized Kotlin lifecycle host, and feature-gated diagnostics control channel with a Dart wrapper. The production JPEG Preview path is unchanged; no GPU backend, external texture, decoded-buffer import, or production renderer switch is included. Host CMake tests passed 1/1 suite (3 assertions); Kotlin source syntax and JNI C++ syntax were checked locally, but Android Gradle/NDK Debug/Profile builds and physical-device lifecycle validation remain pending. Phase 6 is ACTIVE at P6.1; Phase 5 remains ACTIVE/unaccepted and Phase 3 remains OPEN.
- **2026-12-31 — Phase 6 design authorized; Phase 5 manual device tests deferred:** the user chose to skip the current manual Phase 5 device checklist for now and authorized Phase 6 planning. Phase 5 remains ACTIVE and is not marked accepted or complete. A fresh read-only AbsentMotion source audit and Flutter-Frame baseline inspection produced [docs/PHASE6_NATIVE_RENDERER_DESIGN.md](docs/PHASE6_NATIVE_RENDERER_DESIGN.md). This one-commit change updates design documentation only: no C++/JNI renderer, GPU dependency, native backend, or production Preview switch is included. Phase 3 remains OPEN.

- **2026-12-31 — Phase 4 closed; Phase 5 opened in one commit:** the user confirmed the CI/build closeout after 41/41 Xiaomi 12 integrated playback acceptance. CI run #381 completed successfully, including tests and Debug/Profile APK build steps. Later documentation-sync runs #382–#384 were intentionally cancelled by the user to conserve usage; they are not CI failures. Phase 4 is complete for the tested single-active-video scope. Optional VFR coverage, directional prefetch, and multi-video overlap remain explicitly deferred. Phase 5 starts with typed clip-local keyframes, deterministic scalar interpolation, a validated effect-graph DAG, schema-v4 persistence, and domain tests. This commit skips CI intentionally to conserve usage; tests are added but not claimed as run. Phase 3 remains open.


- **2026-12-31 — Phase 3 remains open; Phase 4 playback work resumes:** the user confirmed the latest installed APK passed their current checks, but explicitly instructed that Phase 3 must not be closed because later editor revisions are expected. Phase 4 is active in parallel. Added a Debug/Profile-only `Playback diagnostics` entry under the editor's More actions menu. The diagnostic sheet opens one persistent MediaCodec session for a selected imported video, performs sequential non-overlapping pulls on display callbacks, allows a +1s seek in the same session, previews the returned frame, and reports frame count, observed arrival FPS, pull latency, actual PTS/PTS delta, EOS/errors, and session stop/release. This is a diagnostic harness only: it is not connected to production Preview playback or the normal Play button. Physical-device results are still pending; keep Editor Play disabled.

- **2026-12-31 — Timeline drag correction:** horizontal clip movement follows the pointer directly, and Timeline scrubbing follows the scroll position directly. No Timeline magnet is active: clips and the fixed playhead do not snap to clip edges, ruler ticks, or neighbouring clips. Canonical project-duration and same-lane overlap validation remain in force; these are domain constraints rather than magnets. Removed transient pale-white alignment guides during clip dragging. Pointer tracking uses global screen coordinates so category-lane movement remains stable across lane rebuilds or category focus changes, and the drag-axis lock uses 2px slop instead of 12px. Regression tests cover free movement from a non-Main-Video clip and free scrubbing close to a clip edge.

- **2026-12-31 — Timeline precision and alignment refinement:** Main Video stays the first Timeline row, but its height is reduced by 40% from 78px to **47px**; category rows remain 33px, with the divider beneath Main Video. All category lanes must support long-press horizontal clip movement and compatible vertical lane movement. Same-lane move, start/end trim, and direct insertion operations reject or clamp overlaps so neighbouring clips remain edge-to-edge without covering each other. Timeline clip movement and playhead scrubbing are fully non-magnetic: neither snaps to clip edges, the playhead, ruler divisions, or neighbouring clips, and no Timeline alignment guide appears. Ruler baseline/ticks/labels are pure white, with 0.5px hairline baseline and ticks. Preview object translation retains its separate centre-alignment behavior, with centre guides and a CENTER marker while aligned. Widget/domain regression coverage has been added. CI and Xiaomi 12 acceptance remain pending.

- **2026-12-31 — Timeline row-order and density correction:** supersedes the earlier interpretation that Main Video belongs at the bottom of the Timeline. Main Video is the **top row** in the Timeline, followed by category lanes, with a clear divider between them. Category lanes are reduced from 66px to **33px** (half height); the Main Video row remains 78px. Vertical clip-to-lane drag uses the same 33px row extent. This changes Timeline presentation only: Preview still composites Main Video first, keeping it as the bottom/background visual layer beneath overlays, adjustments, effects and text. Widget regression now checks row order, row heights and divider placement. CI #312 has passed Format, Analyze and Test; APK packaging and Xiaomi 12 device verification remain pending.

- **2026-12-30 — Phase 3 stacked-lane refinement:** the primary video is the bottom/base lane, never above overlays. Preview composition order is now explicit and independent of project insertion order: main video first, then overlay media, then adjustment/effect/text layers. New Text, Captions, Effects, Filters and imported media search for a time interval that does not collide with existing clips before creating another lane. Clips can be long-pressed and dragged vertically to another lane inside the same category; horizontal movement remains a separate axis. Reparenting preserves clip transform data. Still-image right trims may extend the composition even when source metadata has a nominal duration. The main-video lane stores transitions as separate objects, distinct from clip animations. Lane spacing and the resize strip were adjusted while the keyframe position and major/minor ruler lines were retained. CI and Xiaomi 12 acceptance are still required.


- **2026-12-30 — Phase 3 timeline model corrected after reference review:** the previous `New layer` action and vertical clip-to-new-track behavior were the wrong interpretation and are removed. The intended editor has a primary video row at the bottom and grouped Overlay, Audio, Text, Effects, Captions and Filter rows below it. The bottom main toolbar selects one category; its subtoolbar shows category-specific actions. A focused non-video category displays the primary video row plus all tracks from that category, while selecting the main video keeps the full overview. Track-gutter icons navigate categories; clips move horizontally within their own lanes rather than being dragged between category rows. Phase 3 is reopened for CI and Xiaomi 12 acceptance of this architecture.


- **2026-12-30 — Independent timeline clip layers:** moving one split clip vertically now creates an adjacent lane for only that clip; its sibling stays on the source track. The contextual toolbar also exposes New layer for the selected visual clip. The clip gesture keeps its identity while being reparented so the active long-press can complete and remain undoable. Remove the duplicate track-name drag grip; retain one lane reorder handle. CI and Xiaomi 12 device acceptance are still required.


- **2026-12-30 — Direct Preview manipulation:** all active media/text/shape clips in the Preview can be hit-tested even when they are not selected in the timeline. Touch selects the exact object and routes one-finger movement and two-finger scale/rotation to that clip. The visible transform marker is smaller while preserving its larger touch target. This remains under Phase 3 device acceptance until tested on Xiaomi 12.


- **2026-12-30 — Home and project setup UX:** correct the home hero headline; project creation now collects name, canvas preset (landscape, portrait, square, HD, or 4K), and frame rate (24/25/30/50/60 FPS). Replace the stock editor overflow popup with a custom project action sheet. Media import uses the Android system document picker and app-private copies; `file_picker` v13 returns a list and multi-select is enabled by default, so broad all-files permission is not requested. Direct Preview manipulation and split-clip lane separation remain part of the same open Phase 3 UX repair checkpoint.


- **2026-12-30 — Phase 3 Preview composition and lane-reorder clarification:** screenshots showed that the empty canvas must stay black/blank rather than displaying “YOUR NEXT FRAME STARTS HERE”; active text clips must remain visible after selection is cleared; and the prior reorder fix only worked from the track header. Preview must composite every active visual layer (video, image, text, shape) at the playhead in track order, independently of selection. Audio and adjustment tracks must not draw fake labels or objects as standalone visual layers. Track reorder must be accessible from the timeline lane itself, including after horizontal scrolling, while preserving horizontal scrolling, clip movement, and trimming.

- **2026-12-30 — Phase 3 targeted repair checkpoint reopened:** user supplied four screenshots and identified Preview behavior when a track/clip is selected outside its active timeline range, the empty-state prompt overlaying an active media Preview after deselection, loss of vertical track reordering after horizontal timeline gestures were introduced, and the missing Delete Track operation. Preserve prior Phase 3 acceptance; fix these scoped regressions, restore a dedicated visible vertical reorder handle while retaining horizontal scroll/clip gestures, and add confirmed track deletion that preserves imported assets in Project Assets. Phase 4 persistent-session diagnostic work is held until this repair checkpoint passes CI and target-device regression.

- **2026-12-30 — Phase 4.5 Xiaomi 12 regression acceptance:** the user marked all **33/33 checklist items passed, 0 failed, 0 untested** after in-depth testing. The six groups covered startup/integration, Timeline/Preview, editor interactions, app lifecycle, device stability, and confirmation that production Editor Play remains locked. This accepts the baseline editor/device regression only; the persistent MediaCodec session API was not exercised through a diagnostic harness, sustained frame cadence/FPS was not measured, and continuous playback remains unaccepted. Keep Editor Play disabled.

- **2026-12-30 — Phase 4.4 device regression report:** the user marked all **22/22 checks passed** across startup/integration, Timeline/Preview, editor interactions, app lifecycle, and locked playback controls. This validates the first frame-clock/editor integration regression only; it is not evidence of continuous decoder throughput or enabled playback.
- **2026-12-30 — Bounded decode pipeline, first implementation slice:** added `FrameDecodeQueue` with one active decode and at most eight pending requests in the Preview controller, per-clip pending coalescing, cancellation cleanup, visible-frame priority over future directional-prefetch work, and queue diagnostics. `PreviewFrameController` now routes requests through the queue, retains frames in LRU order under a configurable resident-byte budget (32 MiB default), and records resident/peak bytes and evictions. Disposal cancels pending/active work and defers provider teardown until the active decode settles. Added tests for serialization, priority under pressure, coalescing, disposal, stale-result handling, and memory-budget eviction.
- **2026-12-30 — Phase 4.4 bounded decode queue/cache device acceptance:** the user reported **29/29 checks passed, 0 failed, 0 untested** across startup/integration, decode queue behavior, retained-frame memory/cache cleanup, lifecycle/cancellation, editor regression (Split/Delete/Undo/Redo/timeline zoom/audio-video Preview sync), and locked Play-state. This accepts the bounded queue + LRU cache first slice on the target device. It does not prove continuous playback; Play remains locked until a persistent decoder session and sustained frame presentation pass separate acceptance.
- **2026-12-30 — Persistent MediaCodec session backend, first slice:** added `MediaCodecPlaybackSession`, which keeps one `MediaExtractor`/`MediaCodec` pair alive across sequential frame pulls. The Android bridge now exposes start/next-frame/seek/close operations, permits at most two live playback sessions, rejects overlapping next-frame pulls for one session, uses the existing bounded native worker queue, and supports cancellation and deterministic cleanup. The first output after open/seek skips decoded frames earlier than the requested PTS. Dart `AndroidFrameProvider` exposes the matching API; contract tests cover sequential pulls without restarting the session, seek, cancellation, close, and provider disposal. **This is a backend bring-up only:** frames still travel as JPEG over MethodChannel, the API is not yet connected to `PlaybackFrameDriver`/`PreviewFrameController`, sustained FPS has not been measured, and Editor Play remains locked.
- **Playback limitation remains:** the persistent MediaCodec API now has a Debug/Profile diagnostic sheet for sequential pull, same-session seek, returned-frame preview, observed FPS, pull latency and output PTS. It is still a JPEG-over-MethodChannel pull path and is not integrated with the production scheduler/Preview stream. Directional prefetch, presentation-lateness/drop metrics, sustained throughput and Xiaomi 12 diagnostic acceptance remain open. Keep Editor Play disabled.

- **2026-12-30 — Phase 4.2b accepted:** the user reported 19/20 Android checks passed with no bug notes; the sole unchecked case was optional VFR coverage when a suitable sample is available. The user confirmed Phase 4.2b CI #165 was green.
- **2026-12-30 — Phase 4.3 started:** introduced `PreviewFrameController` to evaluate active video clips from the canonical playhead frame, convert source frames through the rational project timebase, issue latest-wins cancellable decoder requests, reject stale results, and release obsolete frame resources. Editor Preview now displays decoded video frames, source rotation, imported image layers, and thumbnail fallback during a seek. This first slice supports seek/scrub only; Editor Play remains disabled pending a continuous frame driver.
- **2026-12-30 — Phase 4.3 Android acceptance completed:** the user completed the full 25-item device checklist and reported **25/25 passed, 0 failed, 0 untested**. This includes seeking to the middle/end, repeated forward/back scrubbing, rapid scrubbing, and confirmation that stale decode results do not overwrite the latest Preview frame. The earlier CI #180 report (21/25, 2 failures, 2 untested) is retained as historical evidence; the user later clarified that the apparent mid/end seek failures were due to a mistaken test interpretation and confirmed those seeks work. Phase 4.3 seek/scrub acceptance is therefore passed. This does not establish continuous playback readiness: keep Editor Play disabled until a monotonic frame driver and sustained playback acceptance are complete.
- **2026-12-30 — Phase 4.3 diagnostic instrumentation validated:** Dart and native Android traces cover Timeline/playhead synchronization, Preview requests and notifications, MediaCodec request/PTS/latency, cancellation, stale-result rejection, and decoder errors. CI #184 passed the Timeline-to-source-timestamp widget integration test and Debug/Profile APK packaging; the later diagnostic build was validated through the user's 25/25 on-device acceptance report. The logs do not expose imported media paths or contents.

- **2026-12-30 — Continuous frame-clock driver implemented (first slice):** added `PlaybackFrameDriver` to sample the existing monotonic/rational `PlaybackScheduler` once per external vsync callback and publish only frame/status changes. Editor now owns a Flutter `Ticker`, follows driver snapshots into the centered playhead and synchronized ruler/track scroll, and pauses the clock during manual timeline interaction, edits, and app lifecycle transitions. Deterministic tests cover irregular callbacks, 30000/1001 FPS, no-change callbacks, pause, end boundaries, seek, speed, restart, and disposal. **Editor Play remains locked** because a frame clock does not prove the one-shot MediaCodec seek path can sustain continuous preview; CI #200 initially failed because the editor's Flutter `Ticker` type lacked an explicit scheduler import. The import was added in commit `a71be341`; CI #204 has passed format, analyze, and tests, with Debug/Profile APK packaging still in progress.

- **2026-12-30 — Phase transition:** Phase 3 is accepted as **passed for this checkpoint**, not declared final or permanently closed. Phase 4 playback and frame scheduling is now active. A source-level study of AbsentMotion and audit of Flutter-Frame have been recorded in `docs/PHASE4_PLAYBACK_DESIGN.md`; implementation begins with deterministic 4.1 scheduler/contracts, not real decoding.

- **2026-12-30:** Continued Phase 3 implementation: unified one-/two-finger object gestures, persisted video thumbnail references, independent Preview zoom controls, compact app bar, and contextual track-aware editing tools. CI run `52634565056` passed format, analysis, tests, Debug APK build/upload, and Profile APK build/upload for the preceding revision. User-cancelled Actions runs are intentional and are not investigated or rerun.
- **2026-12-30:** Began Phase 3 refinement with contextual Split/Delete, empty-area deselection, Timeline sizing, aspect-ratio-safe transforms, cosmetic speed panels, compact track headers, and Preview pan lock. The newest correction supersedes the earlier hide-on-deselect and draggable-toolbar behavior.
- **2026-12-30:** Consolidated Phase 3 feedback: CapCut-inspired Preview; fixed, persistent track-adaptive contextual toolbar; keyframe entry in its own centered slot directly above the Timeline ruler, aligned with the fixed playhead; smooth continuous Timeline resizing; video thumbnails; independent Preview and object gestures; and clear track selection/visibility separation. Functional playback/retiming remains later-phase work; keyframe engine remains Phase 5.

- **2026-12-30:** User correction for Phase 3: Preview should use a clean CapCut-inspired centered canvas; the contextual toolbar stays fixed at its original bottom position (no dragging, no hide-on-deselect) and adapts tools to the selected track; keyframe entry belongs directly above the centered Timeline ruler, aligned with the fixed playhead; keep transport buttons separate; Timeline height uses smooth bounded pixel resizing rather than coarse flex steps.
Record every meaningful product-direction change or clarification in this README in the same commit as the implementation/documentation change.

- **2026-12-30:** Investigated CI run `52679213867`: format and analysis passed, but widget tests failed 3/43. Root causes were a redundant Clip inspector assertion/action after Trim became the inspector entry point, legacy tests expecting exact Split/Delete tooltips, and toolbar anchoring being coupled to the body Column. Corrective revision removes the duplicate inspector control, restores stable action tooltip labels, pins the toolbar through Scaffold's `bottomNavigationBar`, and updates regression tests. The corrective revision is pending CI validation; no APK artifact is claimed from the failed run.
- **2026-12-30:** Follow-up CI run `52679594554` failed before tests, during `flutter analyze`: one `unused_local_variable` warning for `selected` in `_timeline()` (the remaining 76 diagnostics were informational). Removed the unused local in the latest corrective commit. Tests, Debug/Profile APK builds, and device acceptance are still unverified; no artifact is claimed.

- **2026-12-29:** CapCut-inspired workspace/UX with an independently implemented AbsentMotion-inspired rendering architecture; preview responsiveness and high-quality final export are separate operating modes over the same project model.
- **2026-12-29:** The app opens to a dedicated Home Screen with project creation and recent-project reopening. The supplied purple FL/play logo is used for the launcher icon and Home identity.
- **2026-12-29:** The launcher icon was re-encoded as a validated PNG derived from the user's re-uploaded artwork.
- **2026-12-30:** Phase 3 began ahead of Phase 2 completion using a model-driven placeholder timeline. Track reorder and continuous pinch zoom were added and covered by CI.
- **2026-12-30:** Phase 3 editing-workspace backlog clarified: keep a thin playhead fixed at the timeline viewport center (aligned with the transport Play button) while the ruler and track content scroll together beneath it; do not enlarge or drag the playhead line. Add direct clip-edge trim/extend handles, preview-canvas zoom/pan, and direct selected-object transforms. The complete ordered backlog is listed in the Phase 3 refinement section below.
- **2026-12-30:** User-requested visual refinement: remove the enclosing card frames and side margins around the preview and timeline sections so both stretch to the left and right screen edges; retain only necessary internal padding for controls and content.
- **2026-12-30:** Phase 3 implementation pass adds centered synchronized timeline scrolling, clip-edge trim/extend, preview viewport zoom/pan, selected-object transform interactions, editable text persistence, and top app-bar overflow actions. Automated and real-device verification remain open.
- **2026-12-30:** Phase 3 follow-up narrows the track-name gutter to 64px, adds a direct preview rotation handle, and makes the bottom toolbar switch to an audio-specific action for audio selections. Widget tests cover edge-to-edge layout, rotation persistence, and selection-aware toolbar behavior; CI and device acceptance are still pending.
- **2026-12-30:** User explicitly directed that Phase 2 must be completed before continuing Phase 3 refinement. Phase 3 UX feedback remains preserved as backlog. The media picker now supports multiple selections in one session, and schema-v1 migration plus imported-metadata persistence have dedicated tests.
- **2026-12-30:** Reconfirmed and expanded the non-negotiable product direction: AbsentMotion is the architecture/engineering reference; CapCut is the visual design and editing-experience reference. These roles are separate, and the detailed rules and phase mapping are documented in the dedicated section below.
- **2026-12-30:** User directed strict sequential phase execution: complete each phase's documented scope and exit criteria before starting the next; later-phase work stays deferred, and CI success does not replace required device acceptance.
- **2026-12-30:** Resume Phase 2 before expanding Phase 3: import video, image, and audio into an app-private project media library, persist metadata/thumbnail references, and make imported assets placeable on the model-driven timeline. Keep the Phase 3 UX backlog intact; do not treat it as Phase 2 scope.

- **2026-12-30:** Profile APK device performance check passed all 8 tested interactions (startup, navigation, editor, Media Library, scrolling, multi-select, timeline insertion, and UI response). User reported it was much smoother than the prior Debug APK. This indicates build mode likely contributes substantially to perceived lag; it does not prove all performance bottlenecks are gone. Profile APK is diagnostic and is not a substitute for a Release build or broader performance benchmarks.
- **2026-12-30:** Phase 2 Android device checklist reported by the user as 7/7 passed: video import, image import, audio import, multi-select, add to timeline, persistence, and picker cancellation. The user confirmed that persistence testing included an explicit Android force-stop followed by relaunch, and that the project and imported media remained available.

## Phase 3 refinement backlog (preserved; reopen only when needed)

The following consolidated backlog records the user's latest on-device feedback. Preserve it as the Phase 3 follow-up backlog. The current checkpoint is passed; reopen targeted items only when new device feedback, regression evidence, or explicit user direction requires it. Optimize for a compact mobile workspace: reclaim vertical and horizontal space, avoid duplicate controls, keep touch targets usable, and prefer collapsible/contextual UI over permanently visible panels.

### A. Timeline and tracks
1. Synchronize ruler labels and major/minor ticks with timeline zoom; at close zoom, draw individual per-frame ticks and emphasize five-frame/one-second marks.
2. Keep a thin playhead fixed at the timeline viewport center, aligned with the Play control; ruler and tracks scroll beneath it.
3. Support direct track-row reordering with haptic feedback at drag start.
4. Make the track header compact and optionally hideable.
5. Selecting a track must not hide unrelated tracks; selection and visibility are separate concepts.
6. Tapping empty workspace clears the current track/clip/object selection.
7. Show recognizable video frame thumbnails/filmstrip imagery inside video clips instead of plain color blocks. Reuse persisted thumbnails and use bounded/asynchronous extraction and caching; do not build playback as a prerequisite.
8. Trim/extend clips by dragging their edges while respecting source bounds and minimum duration. A normal horizontal swipe over a clip scrolls the Timeline; move a clip only after a deliberate long-press drag.
9. Add a wide, easy-to-grab `=`-style divider that continuously resizes Timeline height with minimum and maximum bounds.
10. Keep Timeline and Preview edge-to-edge without outer cards or side gutters; retain only essential internal padding.

### B. Preview and transforms
11. Use a clean, centered CapCut-inspired Preview stage: dark neutral workspace, project-aspect-ratio canvas, uncluttered surface, and no decorative debug overlays. Keep the viewport locked against unintended movement or rotation while transforming an object.
12. Unify object move, scale, and rotation under one clear gesture-aware transform control.
13. Make the transform affordance visually quiet/translucent, uncluttered, sufficiently touchable, and separated from the Preview zoom control.
14. Keep Preview viewport zoom/pan independent from object transforms.
15. Make object movement geometrically accurate and straight; preserve aspect ratio during scaling unless free-distort mode is explicitly selected.
16. Support direct manipulation of selected objects in Preview and persist transforms in the shared project model.
17. Provide real text creation/editing and render the text in Preview.

### C. Contextual editing toolbar
18. Keep the bottom toolbar permanently visible at its fixed original position, including when selection is cleared.
19. Adapt available toolbar actions to the selected track type and clip state (video, image, audio, text, shape, or adjustment).
20. Keep the toolbar fixed; remove drag grips, offsets, and user repositioning.
21. Move Split Clip and Delete Clip actions into the contextual toolbar.
22. Audit all toolbar actions for duplicates, misleading labels, and overlapping behavior. Clarify Trim (clip boundaries) versus Transform (object geometry); remove redundant Trim/generic scissors duplicates while retaining one clear entry point per action.
23. Preserve the currently accepted contextual-toolbar behavior while refining its contents and interaction.

### D. Speed and slow-motion presentation
24. Add a Speed UI entry and settings presentation.
25. Add a Static Slow Motion UI flow for constant-speed slow motion.
26. Add a Speed Curve UI with a visual curve/control presentation.
27. Phase 3 requires presentation and cosmetic interaction only for these speed tools. Functional retiming, curve evaluation, playback, and rendering belong to later engine work.

### E. Compact layout and remaining controls
28. Fix crowded/overlapping top app-bar controls.
29. Reduce wasted vertical space in the top area and prioritize usable Preview/Timeline workspace.
30. Place the Keyframe control in its own compact row directly above the Timeline ruler, centered exactly on the fixed playhead line. Keep the transport row separate with Go to Start, Play, and Go to End in that order, centered as a group. The keyframe engine/interpolation remains Phase 5.
31. Keep all controls discoverable without permanently consuming workspace; use contextual or collapsible presentation where appropriate.
32. Group Preview pan/lock and zoom in a collapsible smart tools panel anchored at the lower-right of the Preview workspace.
33. Keep the selected-object transform affordance attached just outside the selected object's top edge, while remaining inside the Preview canvas; it must never be moved outside the Preview workspace.
34. Add optional 3×3 composition grid, center guides, and safe-area overlay to the smart panel. Guides render over the canvas without intercepting object gestures.
35. Keep the panel collapsed by default so the canvas remains clean; expose tools only when requested.

**Workspace-efficiency rule:** keep the fixed bottom toolbar compact and persistent, adapt its actions to the active track instead of hiding/repositioning it, keep the Preview stage uncluttered, and make Timeline resizing smooth. Do not shrink essential touch targets or compromise accessibility to save space.

**Phase boundary:** video thumbnail presentation and its supporting bounded thumbnail extraction/cache are in Phase 3. Playback/frame scheduling is Phase 4; keyframe engine is Phase 5. Speed/slow-motion/curve UI may be cosmetic in Phase 3; functional retiming and rendered output are deferred to the appropriate engine phases.

**Checkpoint status (2026-12-30):** Phase 3 passed its current checkpoint after CI #154. This is not final/permanent; reopen it for later regression or acceptance findings. The fixed toolbar is now anchored through Scaffold's bottom-navigation slot, isolated from Preview/Timeline height changes; it remains persistent and adapts actions by selected track. The duplicate Timeline-header Clip inspector action is removed because Trim opens that inspector. Split/Delete retain stable action tooltips. The newest corrected Preview refinement keeps the smaller transform affordance inside the canvas but outside the selected object, moves Pan/Lock and Zoom into a collapsible smart panel at Preview's lower-right, and adds optional 3×3 grid, center guides, and safe-area overlays. Keyframe sits in a separate centered slot immediately above the Timeline ruler, aligned with the fixed playhead; the transport row contains only Go to Start, Play, and Go to End, centered in that order. The Transform handle is smaller and sits at the selected object's lower-right corner inside Preview, with a 56px invisible touch target centered 24px inside the selected object's lower-right corner, while the 14px expand/resize glyph is visually centered on the corner. Drag diagonally outward/inward to increase/decrease uniform scale; drag horizontally to rotate (leftward drag rotates counter-clockwise). It does not translate the object. Ordinary horizontal swipes over clips scroll the Timeline; clip moves require a long press. Tapping empty track space only clears selection and must not seek the playhead or jump the synchronized Timeline. Ruler ticks become per-frame at sufficiently close zoom. Widget regression checks cover these interactions. CI run `52695228152` (#148) passed formatting and analysis and 47/48 tests; the remaining Transform-handle test exposed that a visually overflowing negative-positioned handle sat outside its parent Stack's hit-test bounds. The correction expands the Stack with symmetric 40px interaction padding and separates the visible 14px corner glyph from its 56px invisible touch target. The hit target is centered 24px inside the object's lower-right corner, while the glyph is visually offset back onto the corner; regression geometry assertions verify both positions. The misleading four-way move glyph is replaced with the expand/resize icon, and handle gestures are asserted to leave object x/y unchanged. A clearly horizontal gesture is also classified as Rotate even for wide objects. Full CI and device acceptance remain pending; do not mark Phase 3 complete.

Terminology: a **track** is the horizontal lane; a **clip** is the media/object block within it. Trimming changes clip source/time boundaries; transforming changes object geometry.

## Strict phase-by-phase execution policy

**The project normally follows the roadmap phases in order. A scoped exception is active: the user deferred Phase 5 manual device testing and explicitly authorized Phase 6 to proceed. Phase 5 remains ACTIVE and unaccepted while Phase 6 implementation proceeds; this does not waive any Phase 6 build, test, or device gates. Phase 3 remains OPEN.

For every phase:
1. Review its documented scope, dependencies, and exit criteria before implementation.
2. Audit the existing code and tests to identify what is implemented, partial, mocked, missing, or broken.
3. Implement only work within the active phase; fix regressions in their originating phase.
4. Run formatting, static analysis, automated tests, and Android build checks.
5. Perform the required real-device acceptance checks where specified.
6. Update this README and `docs/ROADMAP.md` with evidence and remaining gaps.
7. Advance only after every exit criterion for the active phase is demonstrated. CI success alone does not replace device acceptance.

Current execution gate: Phase 1 and Phase 2 acceptance are confirmed. Phase 3 remains OPEN by explicit user direction. Phase 4 is COMPLETE for the agreed single-active-video playback scope (41/41 user-reported Xiaomi 12 checks; CI #381 tests and Debug/Profile APK builds passed); optional VFR coverage, directional prefetch, and multi-video overlap remain deferred. Phase 5 is ACTIVE and unaccepted: its typed keyframe/effect-graph foundation is committed, but manual device acceptance was deferred. Phase 6 is ACTIVE at P6.1: the native host, JNI handle registry, CPU reference renderer, build template, and diagnostics boundary are now in source. Host CMake tests pass 1/1 suite; Android Gradle/NDK Debug/Profile builds and physical-device lifecycle checks remain pending. The JPEG Preview path remains unchanged; no GPU backend or external texture is active.
## Current phase

**Phase 0 — Build foundation:** complete. CI format/analyze/test/debug APK/artifact flow is in place.

**Phase 1 — Project model and timebase:** implementation complete; target-device process-restart persistence check confirmed passed by the user.

**Phase 2 — Media library and import:** implementation is present and the user-reported Android device checklist passed **7/7** on 2026-12-30: import video, image, and audio; multi-select; add to timeline; persistence; and cancel selection. The user confirmed the persistence test included an explicit Android force-stop/relaunch, with project and imported media still available afterward. Code inspection confirms imports are copied under `getApplicationDocumentsDirectory()` into per-project app-private storage, metadata/thumbnail references are stored in the project model, and import batches roll back on failure. CI run #73 had passed format, analyze, and test; APK packaging was still running during this audit.

**Phase 1 — Project model and timebase:** implementation complete; target-device persistence acceptance is confirmed by the user. The user reports saving project/media state, force-stopping the app, relaunching it, and verifying the project and imported media remained available.

**Next execution gate:** run the consolidated P6.2–P6.6 source through CI (CMake host tests, Flutter analyze/test, Android NDK Debug/Profile builds), then validate the opt-in texture/import/recovery path on Xiaomi 12 and a lower-memory Android device. Keep Phase 3 OPEN, Phase 5 ACTIVE/unaccepted, and the JPEG Preview as the production route until physical-device acceptance passes.

**Phase 3 — Editing workspace:** **OPEN — intentionally not closed.** The user installed the latest APK and reports the current tests are safe, but explicitly wants Phase 3 kept available because more editor revisions will follow. Preserve its accepted work and the open Timeline/Preview backlog; future changes may return to this phase.

**Phase 4 — Playback and frame scheduling:** **COMPLETE for the agreed single-active-video scope.** The user reported 41/41 Xiaomi 12 integrated playback checks passed, and CI #381 passed tests plus Debug/Profile APK builds. Optional VFR coverage, directional prefetch, and multi-video overlap remain deferred follow-ups. See [Phase 4 playback design](docs/PHASE4_PLAYBACK_DESIGN.md).

**Phase 5 — Animation and effect graph:** **ACTIVE — not accepted or complete.** The typed clip-local keyframe and effect-graph domain foundation is committed; manual APK/device testing was explicitly deferred.

**Phase 6 — Native renderer and GPU resource management:** **ACTIVE — P6.2–P6.5 source foundations implemented; P6.6 acceptance pending.** The opt-in GLES3/EGL backend, Flutter output texture, constrained HardwareBuffer import, resource manager, and surface lifecycle/failure diagnostics are present. The importer is not yet wired to MediaCodec/ImageReader or actual scene sampling, and the editor still uses JPEG Preview. Android CI and physical-device validation remain the acceptance gates.

## Initial architecture

- **Presentation:** Flutter UI for preview, timeline, track/layer controls, media library, and tool panels.
- **Domain:** versioned project, track, clip, asset-reference, transform, and integer-frame timebase models.
- **Data:** filesystem project repository plus app-private imported media storage.
- **Rendering (later phase):** isolated renderer interface so preview and export backends can evolve independently.
- **Export (later phase):** background rendering, progress reporting, and device capability checks.

See [the AbsentMotion architecture audit](docs/ABSENTMOTION_ARCHITECTURE_AUDIT.md) for research notes and verification caveats.

## Development

Requires Flutter stable and Dart 3.11 or newer.

```sh
flutter pub get
flutter analyze
flutter test
flutter run

# Optional host-side C++ reference-renderer tests
bash tool/test_native_renderer.sh
```

## Roadmap

See [docs/ROADMAP.md](docs/ROADMAP.md) for phase goals, exit criteria, current status, and dependencies. A phase is not complete until its exit criteria are demonstrated.

## Legal and privacy documents

Before using Flutter Frame, review the following documents:
- [Terms of Service](TERMS_OF_SERVICE.md)
- [Privacy Policy](PRIVACY.md)
- [Legal Disclaimer](DISCLAIMER.md)

**Developer:** Fluttershy (Independent / Solo Developer)  
**Contact:** fluttershygithub@gmail.com  
**GitHub:** https://github.com/whyuu19

## Roadmap at a glance

Flutter-Frame has **9 phases total (Phase 0 through Phase 8)**:

| Phase | Focus | Current status |
|---|---|---|
| 0 | Repository and build baseline | Complete |
| 1 | Project model and timebase | Implementation and target-device restart acceptance passed |
| 2 | Media library and import | Device checklist 7/7 passed, including confirmed force-stop/relaunch persistence |
| 3 | CapCut-inspired editing workspace | Reopened — free clip dragging and free Timeline scrubbing across category lanes; all Timeline magnets removed; CI/device checks pending |
| 4 | Playback and frame scheduling | Complete for agreed single-active-video scope — 41/41 Xiaomi 12 checks; CI #381 tests + Debug/Profile APK builds passed; optional follow-ups deferred |
| 5 | Animation and effect graph | Active — typed domain foundation committed; manual device acceptance deferred; not accepted/complete |
| 6 | Native renderer and GPU resource management | Active — P6.2–P6.5 source foundations implemented; P6.6 CI/device acceptance pending; JPEG Preview unchanged |
| 7 | Audio and export pipeline | Not started |
| 8 | Stabilization and performance | Not started |

**Current execution order:** Phase 3 remains OPEN by explicit direction; retain the corrected non-magnetic Timeline behavior and its refinement backlog. Phase 4 is complete for the accepted single-active-video Xiaomi 12 scope. Phase 5 remains ACTIVE/unaccepted with manual device testing deferred. Phase 6 has source foundations for P6.2–P6.5: GLES3/EGL, Flutter texture output, the constrained native buffer importer, resource budget/pin/eviction, and surface recovery hooks. P6.6 device acceptance remains pending; the native texture is opt-in and the existing JPEG Preview remains the production path.
### Non-magnetic Timeline interaction — 2026-12-31

- Keep the fixed center playhead directly beneath the Keyframe control and preserve existing ruler tick geometry.
- Timeline clips follow the pointer and Timeline scrubbing follows the scroll position; neither uses magnetic snapping to clip edges, ruler ticks, the playhead, or neighbouring clips.
- Keep project-duration and same-lane overlap validation as domain constraints, not visual magnets.
- Do not show transient white alignment guides during Timeline clip movement.
- Track clip pointer movement in global coordinates and reduce axis-lock slop to 2px so category-lane clips respond without the previous dead zone.
- Preview center alignment remains a separate 5px-per-axis behavior. Automated CI and Xiaomi 12 verification are pending.

### Current keyboard responsiveness investigation

A shared project-name dialog now manages its FocusNode explicitly and requests focus after its first frame, replacing implicit autofocus in the Home Screen Create Project and Editor New Composition flows. A widget assertion checks that the field receives focus. This is an initial, unverified responsiveness improvement: CI and real Android keyboard timing/position behavior must be checked before calling the issue fixed. It does not change the overall Phase 2 priority.

### Preview Transform handle — latest interaction model

Flutter-Frame uses an independently implemented, CapCut-inspired corner control. A single drag measures pointer radius from the selected object's fixed screen-space center for uniform scaling, and pointer-angle change for rotation. Both values update together, so radial movement resizes, movement around the center rotates, and mixed movement does both. There is no horizontal-versus-diagonal gesture classifier. The 56px touch target is centered on the same point as the 36px visible circular control (22px icon), so its full visible surface is inside the hit region. Both are offset 4px beyond the object's lower-right corner for a slightly more external placement. Object position must remain unchanged while this handle is used.

- **2026-12-30:** Reworked the Preview corner Transform handle after device feedback: one-finger drag now computes uniform scale from pointer radius and rotation from normalized angular delta around the selected object's fixed screen-space center. Scale and rotation update together; the old horizontal-versus-diagonal mode guess is removed. The 56px hit target is centered directly on the lower-right object corner, with a 36px circular visual and 22px icon. Widget coverage now checks radial resize, inward shrink, orbit rotation, combined scale/rotation, unchanged object position, and visible handle sizing. CI/device validation pending.

- **2026-12-30:** CI #152 passed the new radial/angular Transform behavior and its dedicated resize/shrink/orbit/combined-gesture tests; its sole failure was a stale Preview geometry assertion expecting the old sub-16px glyph and old tooltip. Restored the intended separation: 56px hit region centered 24px inside the object's lower-right corner, with the 36px visible control translated outward 24px so its center aligns exactly with the object's corner. Updated the geometry test to assert the new 36px visual and current tooltip. Gesture math is unchanged. CI and device validation pending.

- **2026-12-30:** Refined the Transform handle's reach after device feedback: the 56×56 Listener is now centered on the 36×36 visible control instead of 24px inward, guaranteeing the complete visible icon surface is within its hit region. The shared center is offset 4px beyond the object's lower-right corner to move the icon slightly outward. Added geometry assertions that both visual corners remain within the hit region and both centers match. Radial/angular gesture math is unchanged. CI and device validation pending.

- **2026-12-31 — User correction: disable Timeline magnets entirely:** remove the playhead-to-clip-edge snap as well as any clip snap. Timeline clips must move freely, and scrubbing must map directly to the user's scroll position. Keep same-lane overlap prevention, project-duration validation, the existing ruler appearance, and the separate Preview alignment behavior. The new widget regression explicitly stops just inside the former snap radius and verifies that the remaining gap is preserved.

- **2026-12-31 — Phase 4.7 Xiaomi 12 acceptance:** user-reported **41/41 passed, 0 failed, 0 skipped** (A1–F6). All integrated persistent Preview playback checks passed on Xiaomi 12, including sustained motion, synchronization, seek, stop/restart, lifecycle, CPU/RAM/temperature observation, and visual stability. This is acceptance of the tested single-active-video path, not closure of all Phase 4 scope or Phase 5 start.


- **2026-12-31 — Phase 7 initial foundation summit (single commit):** audited canonical project/timebase, typed effects, media metadata, and Android playback/rendering boundaries. Added validated export profiles, rational-FPS timestamp/duration calculations, clip-local audio gain/mute/fade semantics, bounded deterministic PCM mixing, and export plan/cancellation contracts with tests. Phase 7 remains ACTIVE, not complete: project-schema persistence, Android audio decode/resampling, Preview audio sync, native scene rendering, MediaCodec/AAC encoding, MP4 muxing, export UI, output validation, and device acceptance remain pending. See docs/PHASE7_AUDIO_EXPORT_DESIGN.md.

- **2026-12-31 — Phase 7 CI correction:** CI #390 identified an off-by-one fade-out envelope and exact Float32 test comparisons. The fade envelope was corrected so the final requested fade frame/sample reaches zero, and PCM regression assertions now use a small floating-point tolerance. This records a correctness fix only; it does not expand production audio/export integration.

- **2026-12-31 — Phase 3 Editor Workspace Upgrade authorized:** the user approved one consolidated scope update covering (1) soft, optional Playhead snapping for either edge of a dragged clip, while ruler/neighbor snapping stays off and scrubbing remains exact; (2) a visual compositing stack whose ordering is independent of Group Lane/category and excludes audio; (3) a more complete clip-aware Quick Toolbar plus Advanced Inspector; and (4) a declarative, offline-capable Content Bundle Manager for effects, animations, transitions, filters, text, shapes, and overlays. Also add multi-selection, copy/paste attributes, favorites/recent presets, lock/visibility, and undo/redo consistency. This is a documentation/scope authorization only: no feature implementation or device acceptance is claimed. Detailed boundaries and acceptance criteria are in docs/PHASE3_EDITOR_WORKSPACE_SCOPE.md. Phase 3 remains OPEN.


## Phase 3 implementation checkpoint — 2026-12-31

The first Phase 3 code slice adds a persisted back-to-front Visual Stack independent of Timeline Group Lane order. Legacy projects resolve a deterministic Main-Video-first order; audio and adjustment tracks are excluded. Track/clip visibility and lock state are independent persisted fields. The Layer panel exposes stack ordering and visibility/lock actions. Timeline Snap On/Off attracts either clip edge to the fixed playhead within an 8-logical-pixel zoom-aware threshold during horizontal clip movement only; scrubbing remains exact.

This is a foundation slice, not Phase 3 completion. The Bundle Manager, broader Advanced Inspector, multi-selection, Copy/Paste Attributes, stable preset favorites/recents, deeper toolbar adaptation, CI and Xiaomi 12 acceptance remain open. See the Phase 3 implementation checkpoint in docs/ROADMAP.md.


- **2026-12-31 — Phase 3 CI repair in progress:** the first implementation run failed at `flutter analyze` because the new Layer Panel had four redundant non-null assertions. The repair removes those warnings and hardens Visual Stack persistence when splitting or deleting visual clips/tracks; Bundle Manager and other Phase 3 follow-ups remain paused until CI passes.


- **2026-12-31 — Home Screen and contextual Inspector implementation slice:** Home Screen now reports saved-project, track, and clip totals; searches drafts by project name or canvas size; and shows canvas/FPS/track/clip metadata on recent-project cards. Text clips persist font family, size, weight, color, alignment, letter spacing, and italic state in project schema v6; Preview renders the same stored properties. The Inspector adapts with text typography controls, video/image/shape opacity adjustments, and an audio-track mute-state control. Mute is persisted, but audible Preview/export routing remains part of the production audio pipeline. Phase 3 remains open.

- **2026-12-31 — Timeline interaction correction reaffirmed:** remove Timeline magnets entirely. Clip movement does not snap to Playhead, ruler ticks, or neighbouring clips; scrubbing stays exact. Preview centre alignment remains a separate interaction. This supersedes the earlier soft-magnet proposal and stale Snap On/Off UI.

- **2026-12-31 — CI #396 analyzer repair:** the Home Screen metric label used an unavailable `Colors.white45` constant. Replaced it with supported `Colors.white54`; no behavior or layout changed. The feature slice remains pending a fresh full CI run and Xiaomi 12 regression.

- **2026-12-31 — CI #397 widget-test repair:** adding searchable Home Screen fields moved the empty-state widget below the initial ListView viewport and introduced a second TextField. Updated the empty-state test to scroll into view and the create-project test to target the dialog's last TextField; added regression coverage for name/canvas-size search. No test assertions were weakened.


## Phase 3 consolidated workspace tools — 2026-12-31

Implemented in one changeset: a local declarative Content Bundle Manager for seven bundle families, JSON manifest preview/import, schema/dependency validation, bounded app-private offline install/uninstall, clip multi-selection with batch duplicate/delete, compatible style-only Copy/Paste Attributes, stable Favorites/Recent clip presets, persisted Shape geometry/fill/stroke styling, and Preview-applied blur/brightness/opacity effects. Attribute transfer deliberately preserves clip identity, timing, source offsets and text content. Bundle packages reject executable scripts, plugins and native payloads. The Home Screen search test now scrolls lazy content into view before asserting results. CI and Xiaomi 12 device acceptance remain required before Phase 3 closeout.


## Preset artwork and third-party licensing

Effect and filter thumbnails are painted at runtime with Flutter CustomPaint and built-in image/color filters. Font previews use platform font-family tokens; no downloaded font files, stock photos, or third-party preset image packs are bundled. The editor uses Material Icons through Flutter's bundled Material icon font. Upstream Google Material Design Icons project material is released under Apache License 2.0; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for provenance and license links.


- **2026-12-31 — Indonesian-first workspace, floating Clip Inspector, project setup, and Editor Play rollout (one commit):** converted the Clip Inspector from a modal bottom sheet into a floating editor panel that sits above the fixed subtoolbar; the toolbar stays reachable while inspector controls are open. The Home, project setup, editor, preset/bundle, and playback UI use Indonesian labels/tooltips, while user-authored text, project/media names, and filenames are preserved. New projects default to portrait Full HD (1080×1920), with Portrait listed first; an empty project-name field now creates the default name **Proyek Tanpa Nama**. Editor Play is connected to the persistent Android MediaCodec stream for the active video clip, advances between sequential video clips, and uses the monotonic frame driver in gaps or for non-video compositions. Persistent-decoder errors fall back to the existing random-access Preview path. This rollout is source implementation only: no tests were run in this commit at the user's request, and Xiaomi 12 acceptance is pending. Audio mixing/monitoring remains a Phase 7 responsibility; simultaneous overlapping video decoder streams remain deferred.


- **2026-12-31 — Editor Play playback correction:** corrected a Preview starvation condition that discarded every sequential frame arriving more than one nominal frame interval late. The latest monotonic PTS frame is now published and lateness remains diagnostic; out-of-order frames are still rejected. Continuous playback has its own 720×1280 / JPEG quality 82 output profile, leaving seek/scrub quality unchanged. Android now downsamples YUV planes before JPEG encoding to avoid a full-size JPEG plus Bitmap scale/re-encode cycle. Automated coverage was updated; this source change still requires CI and Xiaomi 12 playback verification.


## 2026-12-31 — AbsentMotion-inspired HardwareBuffer decoder foundation

Added an Android decoder-side implementation using persistent MediaCodec output to an API 29+ GPU-sampled ImageReader, with explicit HardwareBuffer frame ownership and exact PTS/crop/rotation metadata. This new seam avoids JPEG encoding internally.

**Boundary:** it is not yet connected to AndroidFrameBridge, NativeRendererHost, JNI, or production Editor Play. The current JPEG path remains production. Full decoder → HardwareBuffer import → textured native composition → Flutter texture presentation remains Phase 6 work. See docs/PHASE6_HARDWARE_BUFFER_PIPELINE.md. No tests/build/device validation were run.


## 2026-12-31 — Native HardwareBuffer Preview integration

The Android Editor Play path now prefers the native-first decoder route: MediaCodec decodes to a GPU-sampled ImageReader, JNI imports the HardwareBuffer through EGLImage, the GLES textured-quad renderer presents it to a Flutter SurfaceProducer texture, and Flutter displays that texture as the active video layer. GPU resources are held through the native render fence and released immediately after it completes to keep the decoded-frame budget bounded. The existing persistent JPEG path remains the startup compatibility fallback; a later native frame failure returns playback to the existing JPEG/random-access Preview fallback.

This is a single-active-video path. The native renderer does not yet compose multiple videos, Flutter overlays, effects, keyframes, or audio into a complete native scene; those responsibilities remain separate. Export code and output quality settings were not changed. Implementation and bootstrap wiring are committed, but CI, Android NDK/Debug/Profile builds, and Xiaomi 12 device acceptance have not been run for this integration. See docs/PHASE6_HARDWARE_BUFFER_PIPELINE.md.
