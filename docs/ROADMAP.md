> Status: Phase 1 restart acceptance and Phase 2's user-reported 7/7 device checklist are confirmed passed. Phase 3 remains **OPEN by explicit user direction** and its backlog must be preserved. Phase 4 is **COMPLETE for the agreed single-active-video playback scope**: the user reported 41/41 Xiaomi 12 integrated playback checks passed, CI #381 completed successfully including tests and Debug/Profile APK builds, and the user confirmed closeout. CI runs #382–#384 were intentionally cancelled by the user to conserve usage and are not failures. Optional VFR coverage, directional prefetch, and multi-video overlap are deferred follow-ups. Phase 5 is **IMPLEMENTATION COMPLETE FOR THIS SCOPE — CI/device acceptance pending**: typed clip-local keyframes, Timeline authoring controls, Inspector add/update/remove actions, deterministic interpolation, keyframe-aware Preview transforms, clip-level effect graphs, global adjustment-layer effects, filter/effect thumbnails, font previews, and toolbar mapping cleanup are implemented in the 2026-12-31 consolidated update. Automated CI and Xiaomi 12 acceptance remain release gates; see docs/PHASE5_ANIMATION_EFFECT_GRAPH.md. Phase 6 is **ACTIVE — P6.2–P6.5 source foundations implemented in one consolidated changeset** after a user-authorized sequencing exception. The opt-in GLES3/EGL backend and Flutter SurfaceProducer texture, constrained RGBA8 HardwareBuffer/EGLImage importer with native reference ownership and completion wait, memory-class-derived resource budget with LRU/pinning/deferred release/trim, and event-driven surface lifecycle/recreation hooks are present. The P6.7 source integration now connects MediaCodec/ImageReader HardwareBuffer output through JNI/EGL and a GLES textured quad into a Flutter SurfaceProducer texture for single-active-video Editor Play. Full-scene composition and P6.8 acceptance remain pending; JPEG remains the compatibility fallback. CI #387 passed Flutter format/analyze and 129 tests but failed the Android NDK compile because native_renderer_jni.cpp did not include GLES2/gl2ext.h; the missing extension declaration is fixed in the follow-up commit and CI must be rerun.
> Last updated: 2026-12-31 — Phase 3 Editor Workspace Upgrade scope authorized

> **Phase 3 UX repair scope (2026-12-30):** add project name/resolution/FPS setup; replace the stock editor overflow popup; enable direct Preview object selection/transforms; support moving a single split clip into its own track; remove duplicate track drag affordances; clarify Android multi-file import without broad storage permission. Acceptance remains open pending CI and Xiaomi 12 regression.

## Latest Timeline interaction update — 2026-12-31

The previous fully non-magnetic rule is superseded by the 2026-12-31 Phase 3 Editor Workspace Upgrade: while dragging a clip, a soft and user-toggleable magnet may align either the clip start or end edge to the fixed Playhead within a zoom-aware screen-space threshold. Attraction must be subtle and easy to break away; ruler ticks and neighbouring clips remain non-magnetic, and scrubbing the Playhead itself never snaps. Preserve same-lane overlap and project-duration checks as independent safety constraints, keep transient pale-white drag guides removed unless a minimal snap-state cue is needed, and retain Preview centre alignment as a separate behavior. Category clips remain draggable from any point inside the clip, with global pointer-coordinate tracking and 2px axis-lock slop. Phase 3 remains open.


## Phase 3 — Editor Workspace Upgrade (2026-12-31)

**Status: AUTHORIZED SCOPE — OPEN; documentation only in this changeset.** The user approved the consolidated plan. This commit records requirements and phase boundaries; it does not claim that any listed feature is implemented, tested, or accepted.

The detailed specification and acceptance matrix live in [docs/PHASE3_EDITOR_WORKSPACE_SCOPE.md](PHASE3_EDITOR_WORKSPACE_SCOPE.md).

### 1. Soft Magnetic Playhead
- During deliberate horizontal clip movement, allow either the clip's start edge or end edge to attract gently to the fixed Timeline Playhead.
- Use a zoom-aware threshold expressed in screen-space distance so behavior feels consistent across Timeline zoom levels.
- Attraction must be subtle, reversible, and easy to pull away from; do not make the clip feel locked to the Playhead.
- Provide an explicit Snap On/Off control with a clear state.
- Do not add ruler-tick or neighbouring-clip snapping. Do not snap Playhead scrubbing; the user must retain exact scrub positioning.
- Preserve 2px axis-lock slop, global pointer tracking, all-point clip drag hit testing, overlap validation, and project-duration bounds.

### 2. Independent Visual Stack
- Keep Group Lane/category membership unchanged: Main Video, Overlay, Audio/Music, Text, Shape, Effects, Captions, Filters/Adjustments, and other categories continue to organize editing content by type.
- Add a separate visual compositing order for renderable visual clips/layers. Reordering visual stack entries must never move a clip to another Group Lane or alter its timing, source, or category.
- Provide Bring to Front, Send to Back, Move Forward, and Move Backward operations, with deterministic tie-breaking and persistence in the canonical project model.
- Audio/Music entries are not visual-stack entries. They remain in their audio Group Lane and are mixed by the audio pipeline.
- Effects/filters that modify other visual content must retain explicit target/scope semantics; do not pretend every effect is a standalone drawable layer. Main Video remains the default base visual layer unless a deliberate supported operation changes visual compositing order.
- Keep track visibility, clip visibility, track lock, and clip lock distinct from selection. Hidden/locked state must not be confused with moving or reordering.

### 3. Professional clip-aware editing tools
- Keep the fixed bottom Quick Toolbar compact and contextual; its actions must match selected clip kind and state.
- Add an Advanced Inspector for detailed parameters without permanently consuming Preview/Timeline space.
- Organize tool families: Basic (split/delete/duplicate/copy/paste), Transform (position/scale/rotation/crop/flip), Video (speed/freeze/opacity/blend where supported), Text (font/size/alignment/spacing/stroke/shadow), Shape (fill/stroke/border/opacity), Effects (parameters/intensity), Animation (in/out/loop/presets/easing), Audio (volume/fade/mute), and Layer (order/lock/visibility).
- Only expose operations that are implemented and connected to the canonical project model. UI-only placeholders must be clearly marked or withheld; do not present non-functional professional controls as working features.
- Add multi-selection where operations are valid, Copy/Paste Attributes for supported properties, and consistent Undo/Redo coverage for edits and layer ordering.
- Add Favorites and Recent Presets for faster access; preserve preset identity and compatibility.
- Existing Split/Delete contextual actions and accepted toolbar placement must be preserved rather than redesigned unnecessarily.

### 4. Content Bundle Manager
- Add a catalog/manager for Effects, Animations, Transitions, Filters, Text styles/templates, Shapes, and Overlays.
- Bundle manifests must be declarative and versioned, describing stable asset IDs, package version, supported app/schema versions, dependencies, asset paths, metadata, preview references, and licensing/provenance.
- Support preview-before-install, size information, install/update/uninstall, installed/available/update status, and offline use after installation.
- Installation must be integrity-checked, bounded, recoverable/atomic, and stored in app-private storage; project references must remain stable across app restart and bundle updates. Define safe behavior when a referenced bundle is missing or incompatible.
- No downloaded bundle may execute arbitrary code, scripts, native libraries, or dynamic plugins. Bundles supply validated declarative data/assets only.
- Keep bundle download/network work asynchronous and cancellable; avoid blocking the editor UI. Define storage-budget and cleanup behavior before large catalogs are introduced.

### Phase boundaries and dependencies
- Phase 3 owns Timeline interaction, stack-order UX/model persistence, editing toolbar/inspector workflows, bundle catalog/installation/storage, and their UI/domain contracts.
- Phase 5 owns reusable keyframe evaluation and effect-graph semantics. Phase 3 may expose animation/effect controls and preset selection, but must not duplicate the engine or claim unsupported rendering.
- Phase 6 owns native rendering and GPU execution. Bundle assets must use renderer-independent declarative contracts until the renderer supports them.
- Phase 7 owns audio decode/mix/preview/export. Audio controls may be surfaced in Phase 3, but production audio behavior belongs to Phase 7.
- All operations must preserve the canonical project model, deterministic frame/timebase rules, async bounded work, and Undo/Redo semantics.

### Acceptance gates
- Soft snap independently aligns clip start and end to Playhead, has a stable zoom-aware threshold, can be disabled, is easy to break away from, and never affects scrubbing/ruler/neighbor behavior.
- Visual stack reordering changes Preview compositing order without changing Group Lane, clip timing/source, or audio placement; save/reopen preserves order.
- Audio is excluded from visual stacking; effect target/scope semantics remain explicit; hidden and locked states behave independently from selection.
- Quick Toolbar and Advanced Inspector show only relevant, functional controls for each clip type; multi-select and Copy/Paste Attributes respect supported property types.
- Preset favorites/recent entries resolve stable preset identities; Undo/Redo restores all supported operations.
- Bundle install/update/uninstall, integrity/version checks, offline reopening, missing/incompatible references, cancellation, and cleanup are covered by automated tests.
- Existing Preview, Timeline, trim, drag, track reorder, selection, persistence, playback seek/scrub, and lifecycle regressions remain green.
- Run format, analysis, unit/widget tests, Android Debug/Profile builds, then Xiaomi 12 device acceptance. Phase 3 remains OPEN until required gates are demonstrated.

## Overall phase tracker

There are **9 phases in total: Phase 0–Phase 8**. Completion is based on demonstrated exit criteria, not merely the presence of starter code.

| Phase | Name | Status |
|---|---|---|
| 0 | Repository and build baseline | **Complete** |
| 1 | Project model and timebase | **Implementation and target-device restart acceptance passed** |
| 2 | Media library and import | **User-reported device checklist 7/7 passed; CI closeout separate** |
| 3 | Editing workspace | **OPEN by user direction — latest APK installed and current checks reported safe; retain backlog and do not close Phase 3** |
| 4 | Playback and frame scheduling | **COMPLETE — 41/41 Xiaomi 12 integrated single-video acceptance; CI #381 tests + Debug/Profile APK builds passed; documented follow-ups deferred** |
| 5 | Animation and effect graph | **Implementation complete for agreed scope — CI + Xiaomi 12 acceptance pending** |
| 6 | Native renderer and GPU resource management | **ACTIVE — P6.2–P6.5 source foundations implemented; P6.6 CI/device acceptance pending; JPEG Preview unchanged** |
| 7 | Audio and export pipeline | **Not started** |
| 8 | Stabilization and performance | **Not started** |

Execution order: Phase 1 and Phase 2 acceptance remain confirmed. Phase 3 stays OPEN by explicit direction. Phase 4 is complete for the accepted single-active-video Xiaomi 12 scope (41/41 device checks; CI #381 tests and Debug/Profile packaging passed), with VFR, directional prefetch, and multi-video overlap deferred. Phase 5 implementation is complete for the agreed keyframe/effect/toolbar scope; automated CI and Xiaomi 12 acceptance remain pending. Phase 6 has P6.2–P6.5 native source foundations in place; consolidated CI and physical-device acceptance remain pending, and the JPEG Preview route is unchanged. No later-phase acceptance is implied.
## Product north star
- **Workspace/UX:** CapCut-inspired mobile editing workflow.
- **Engine:** independently implemented AbsentMotion-inspired architecture: deterministic frame scheduling, scene evaluation, effect dependency graph, GPU resource lifecycle, caching, and separate preview/export policies.
- **Target:** reliable Android-first editor, built incrementally and benchmarked on real devices.
- **Boundary:** learn general architectural patterns; do not copy proprietary source, assets, or branding.

## Product direction — detailed and binding

**The product is intentionally a combination of two distinct references: AbsentMotion for architecture, and CapCut for visual design and editing experience.** This is an established decision, not an optional future direction.

### AbsentMotion = architecture and engineering reference

Reference repository: https://github.com/Comett1225/AbsentMotion

Use it to study the organization and engineering patterns behind a serious editor: separation of UI/editor state from project and scene data; dedicated media/import and persistence services; asynchronous handling of expensive work; a structured timeline model; a deliberate application-to-native rendering boundary; frame scheduling; effect dependency graphs; GPU/resource lifecycle; caching; and preview/export policy separation.

Flutter-Frame is not required to clone AbsentMotion's exact source structure, module names, programming languages, APIs, dependencies, or platform layout. The implementation must be independently designed for this project's Flutter/Dart application, Android-first delivery, and measured device constraints.

### CapCut = visual design and editing-experience reference

Use CapCut to guide the user-facing workflow: mobile editing workspace, preview canvas, timeline and track presentation, media-library access, contextual toolbar, direct manipulation, touch interactions, text/effect/transition/keyframe/audio workflows, and clear visual feedback.

CapCut is not a source-code, asset, branding, or pixel-perfect copying target. Flutter-Frame must implement its own UI and identity while delivering a familiar and coherent editing experience.

### Architecture-to-experience mapping

| Area | Reference | Required Flutter-Frame approach |
|---|---|---|
| Workspace layout and interaction | CapCut | Original mobile-first editing UI and direct touch workflows |
| Project/scene/timeline model | AbsentMotion architecture | Canonical model independent from widget tree |
| Media import and library | AbsentMotion architecture | Dedicated services, app-private storage, metadata and thumbnail lifecycle |
| Editing tools | CapCut experience | Contextual controls that dispatch operations into domain logic |
| Playback and frame scheduling | AbsentMotion architecture | Deterministic, asynchronous, cancellable frame pipeline |
| Animation/effect graph | AbsentMotion architecture; CapCut workflows | Typed reusable data/evaluation with accessible editing controls |
| Native renderer/GPU management | AbsentMotion architecture | Independently implemented native boundary and explicit resource lifecycle |
| Preview/export | Shared project model; distinct policies | Responsive preview and quality-focused export over the same project/effect definitions |

### Binding engineering rules

1. Widgets display state and dispatch user intent; they must not become the rendering or media-processing engine.
2. One canonical project model must drive editing, save/load, preview evaluation, and export.
3. Import, metadata extraction, decoding, rendering, and export must be asynchronous and bounded; expensive work must not block the UI thread.
4. Media import, library management, project storage/save queue, playback, rendering, and export need clear service boundaries and testable contracts.
5. Preview prioritizes responsiveness; export prioritizes quality and correctness. They share project/effect definitions but may use different resource and quality policies.
6. Integer frame positions and the project's rational frame rate remain the canonical timebase for timeline, scheduling, keyframes, and export.
7. Native frames, textures, decoded media, caches, and buffers require explicit ownership, bounded lifetimes, cleanup, and memory-pressure handling.
8. Test domain logic, services, widgets, and real-device platform workflows separately. Fakes must not be mistaken for Android integration verification.
9. Benchmark Flutter-Frame on target devices before selecting cache sizes, quality levels, or optimization strategies. Do not assume AbsentMotion's performance characteristics transfer.
10. Reimplement general ideas independently. Do not copy proprietary code, assets, branding, or protected UI artwork.

### Roadmap implications

- **Phases 0–3:** Build the project foundation, persistence, media workflow, and CapCut-inspired editing workspace while maintaining clean UI/domain/data boundaries.
- **Phase 4:** Implement playback and frame scheduling as a dedicated engine subsystem, with cancellation, stale-frame rejection, bounded prefetch, and metrics.
- **Phase 5:** Implement reusable keyframe and effect-graph data/evaluation, surfaced through contextual CapCut-inspired controls.
- **Phase 6:** Build an independently implemented native renderer and GPU resource manager behind a stable interface.
- **Phase 7:** Build audio and export pipelines that consume the same project/effect definitions as preview.
- **Phase 8:** Verify architecture and user experience with recovery, lifecycle, device-performance, and workflow testing.

This direction preserves the documented phase order. Phase 3's earlier checkpoint remains historical; its current Timeline/Preview repair checkpoint is open and must pass CI/device regression before the Phase 4 persistent-session diagnostic harness resumes. Phase 4 is complete for the accepted single-active-video path. The normal Editor Play control remains unchanged/locked in this commit; production UI rollout is not implied by the Debug/Profile integration test.

- **2026-12-30:** Profile APK device performance check passed 8/8: startup, page navigation, entering Editor, opening Media Library, scrolling media, multi-select, adding media to timeline, and button/animation response. User reported the Profile APK was much smoother than the previous APK. Build mode is therefore a strong contributing factor to perceived lag, but this does not establish that every bottleneck is resolved. Profile mode is diagnostic; Release-mode benchmarking remains separate.

## Phase 4 source/design note
The detailed initial architecture, request lifecycle, scheduler invariants, decoding boundary, metrics, and test matrix are tracked in [docs/PHASE4_PLAYBACK_DESIGN.md](PHASE4_PLAYBACK_DESIGN.md). Keep that design synchronized with implementation decisions.

## Strict phase-by-phase execution gate

Work normally proceeds in numerical phase order. Do not silently mark an unfinished phase complete or claim later-phase acceptance without its own evidence. **Scoped user-authorized exception (2026-12-31):** the user explicitly deferred Phase 5 manual device testing and authorized Phase 6 to proceed. Phase 5 therefore remains ACTIVE/unaccepted while Phase 6 design and subsequent implementation may proceed. This exception is limited to the Phase 5 → Phase 6 transition; it does not waive Phase 6 implementation, CI, lifecycle, or real-device acceptance gates.

A phase may advance only after:
1. Its scope and dependencies have been reviewed.
2. Existing code has been audited and implemented/partial/mock/missing states distinguished.
3. Its required implementation and regression fixes are complete.
4. Formatting, analysis, automated tests, and Android build checks pass.
5. All required real-device acceptance criteria are demonstrated.
6. README and this roadmap record the evidence and remaining limitations.

CI green is necessary where specified, but is not a substitute for device acceptance. Phase 1 restart and Phase 2 7/7 device acceptance are confirmed passed. Phase 3's CI #154 checkpoint is historical; Phase 3 is currently reopened for the Timeline/Preview repairs described at the top of this document. Phase 4.1 scheduler/contracts is active. Keep the same verification gate for every later phase.

## Delivery rules
1. Keep this roadmap and README synchronized whenever product direction changes.
2. Update phase status only when exit criteria are demonstrated.
3. Distinguish implemented, partial, mocked, and not-started features.
4. Prefer small vertical slices that can be built and tested on Android.
5. Measure before tuning; do not copy reference cache sizes or performance claims.
6. Preserve older projects with explicit schema migrations when serialized model fields change.

## Phase 0 — Repository and build baseline
**Status: COMPLETE.** CI run [52568855888](https://github.com/whyuu19/Flutter-Frame/actions/runs/52568855888) passed formatting, analysis, tests, Android debug APK build, and artifact upload.

## Phase 1 — Project model and timebase
**Status: IMPLEMENTATION AND TARGET-DEVICE RESTART ACCEPTANCE PASSED.**

Implemented:
- Schema-versioned serializable project, track, clip, asset-reference, and transform models.
- Integer frame positions as canonical time; rational frame rate stored as numerator/denominator.
- Filesystem project repository with JSON save/load/list/delete, validation, and temporary-file replacement.
- Home Screen, new-project flow, recent-project listing, and project reopening.
- Automated tests for model evaluation, serialization, repository behavior, and editor persistence flows.

Remaining:
- Run the generated APK on the target Android device, save edits, force-stop/relaunch, and verify project recovery.

Schema policy: schema v1 projects migrate forward to v2 with defaults for newly introduced asset metadata fields. Unknown future versions remain rejected.

## Phase 2 — Media library and import
**Status: IMPLEMENTATION AND USER-REPORTED DEVICE CHECKLIST PASSED 7/7, INCLUDING CONFIRMED FORCE-STOP/RELAUNCH PERSISTENCE. CI #154 passed the current full format/analyze/test/Debug/Profile workflow.**

Scope:
- Android system document picker for video, image, and audio, supporting multiple selections in one picker session.
- Copy imports into app-private per-project media storage so selected files do not depend on temporary picker/cache locations.
- Extract available metadata: duration, dimensions, file size, MIME type, frame rate, audio sample rate/channels, and codec where supported.
- Generate/persist video thumbnails and preserve available image/audio artwork.
- Store asset references in the shared project model and show an in-editor Media Library.
- Place selected imported assets onto the timeline with correct asset IDs, source durations, and automatic composition-length extension.
- Graceful fallback when a codec lacks metadata/thumbnail support, and visible missing-file handling.
- No broad shared-storage permission is added; selection is user-mediated through the OS document picker.

Exit criteria and evidence:
- Automated tests cover asset serialization/schema migration, media-library insertion, timeline placement, and composition extension. CI run #73 had passed formatting, analysis, and tests at the time of this audit; debug/profile APK packaging was still running. The documentation closeout commit will trigger another workflow run.
- User-reported Android device checklist on 2026-12-30: **7/7 passed** — video import, image import, audio import, multi-select, add to timeline, persistence, and picker cancellation.
- Code audit confirms source media is copied beneath `getApplicationDocumentsDirectory()/flutter_frame/media/<projectId>`, metadata and thumbnail references are included in `AssetReference`, and import batch rollback is implemented and tested.
- **Acceptance detail:** the user confirmed the persistence test included an explicit app force-stop followed by relaunch, and the project plus imported media remained available. The process-restart acceptance is therefore confirmed passed.

## Phase 3 — CapCut-inspired editing workspace
**Status: CHECKPOINT PASSED — NOT FINAL/PERMANENTLY CLOSED.** The user accepted the current Phase 3 checkpoint after CI #154 passed formatting, analysis, widget tests, and Debug/Profile APK builds. This is not a final sign-off: later regressions, usability findings, or outstanding device acceptance may reopen Phase 3. Preserve the implementation and backlog for targeted follow-up.

**Checkpoint evidence:** CI run [#154](https://github.com/whyuu19/Flutter-Frame/actions/runs/52701021238) completed successfully. Its workflow covered format, analyze, tests, Debug APK build/upload, and Profile APK build/upload. Do not infer physical-device acceptance from CI. Phase 1 and Phase 2 acceptance remain confirmed passed. Existing foundations include model-driven timeline edits, clip trim, track reorder, video thumbnail tiles, direct object transforms, Preview zoom/lock, speed UI, and compact app bar. The latest revision changes Preview to a clean centered CapCut-inspired stage, keeps the bottom toolbar fixed and persistent with tools adapted to the selected track, moves keyframe entry beside the active playhead timecode, and replaces coarse flex sizing with continuous bounded Timeline-height resizing. Toolbar dragging and hide-on-deselect are removed. CI run `52634565056` passed the preceding revision's full pipeline. The following CI run `52679213867` reached widget tests but failed 3/43; its corrective follow-up `52679594554` stopped in analysis due to one unused local variable in `_timeline()`, now removed. Tests, Debug/Profile APK builds, and Android device validation for the current revision remain pending. User-cancelled runs are intentional and are not investigated or rerun.

Implemented foundation:
- Shared model-driven timeline for clip selection/move/split/trim/delete.
- Add/rename/reorder tracks, inspector, undo/redo, and autosave.
- Toolbar zoom and continuous two-finger pinch zoom.
- Track reorder updates the shared project order and layer evaluation.

### User-requested Phase 3 refinement backlog — preserved and reopenable

This is the consolidated scope from the latest user device review. Preserve working implementation and refine incrementally. The workspace constraint is a clean Preview, fixed persistent track-adaptive toolbar, continuously resizable Timeline, and usable touch targets.

#### Timeline and tracks
1. Ruler labels and major/minor ticks synchronize with timeline zoom; draw one minor tick per frame once zoom provides at least 7 logical pixels per frame, with stronger marks at five-frame/one-second intervals.
2. Thin center playhead stays fixed and aligned with Play; ruler and tracks scroll underneath.
3. Direct track-row reordering with short haptic feedback at drag start.
4. Compact, optionally hideable track header.
5. Selecting a track must not hide other tracks; selection must not be conflated with visibility.
6. Tapping empty workspace clears selection.
7. Video clips display recognizable frame thumbnails/filmstrip imagery rather than plain color. Current implementation reuses the imported asset's stored thumbnail on video clip tiles; verify rendering on-device. Any future extraction/cache work must be asynchronous and bounded. Playback is not a prerequisite.
8. Drag clip edges to trim/extend within source bounds and minimum duration. A horizontal swipe over a clip scrolls the Timeline; moving a clip requires a deliberate long-press drag.
9. Add a wide draggable `=`-style divider for smooth, continuous Timeline-height resizing with minimum and maximum limits.
10. Preview follows a clean CapCut-inspired stage: centered project-aspect-ratio canvas on a neutral dark workspace, without decorative debug overlays. Preview and Timeline remain edge-to-edge, without outer frames/side gutters and with only essential internal padding.

#### Preview and transforms
11. Prevent unintended Preview canvas movement/rotation while manipulating an object. Preview is locked by default; an explicit Pan mode enables viewport movement only when requested. Gesture zoom remains disabled.
12. Consolidate object move, scale, and rotation into one gesture-aware transform control. The selected object now supports one-finger move and two-finger scale/rotate gestures through one recognizer.
13. Use a quiet/translucent, uncluttered affordance with adequate touch target, separated from viewport zoom. A compact translucent transform glyph identifies the selected-object gesture surface. Gesture tests cover one-finger movement and two-finger scaling/rotation using raw pointer positions and stable global coordinates. Gesture tests cover one-finger movement and two-finger scaling/rotation.
14. Preview viewport pan is available only through the explicit Pan mode; zoom remains on dedicated controls. Neither is conflated with object transforms.
15. Keep movement accurate/straight and preserve object aspect ratio unless free-distort is explicitly selected. Current unified gesture scales both axes uniformly.
16. Directly manipulate selected objects and persist geometry in the shared project model.
17. Real text creation/editing with text rendered in Preview.

#### Contextual toolbar
18. Keep the toolbar permanently visible at its fixed bottom position, even when no clip is selected.
19. Adapt the available toolbar actions to the selected track type and clip state (video, image, audio, text, shape, adjustment, or empty track).
20. Keep the toolbar fixed; remove drag grips, offsets, and user repositioning.
21. Move Split Clip and Delete Clip into the contextual toolbar.
22. Audit toolbar actions for duplicates, unclear labels, and overlap. Trim edits clip boundaries; Transform edits object geometry. Remove redundant Trim/scissors entry points while keeping one clear action per operation.
23. Preserve the accepted contextual-toolbar foundation; refine contents and interaction without unnecessary redesign.

#### Speed and slow-motion UI
24. Add Speed settings presentation.
25. Add Static Slow Motion presentation for constant speed.
26. Add Speed Curve presentation with visual curve controls.
27. These tools may be cosmetic in Phase 3. Functional retiming, curve evaluation, playback, and rendered output are deferred to later engine work.

#### Layout and controls
28. Resolve crowded/overlapping top app-bar actions. The app bar now uses compact action targets and a single-line title/project-name row; verify on narrow devices.
29. Reduce wasted top-area height to maximize usable Preview/Timeline space. App bar height has been reduced to 44 logical pixels.
30. Place Keyframe in its own compact row directly above the Timeline ruler, centered on the fixed playhead line. Restore the separate centered transport group to Go to Start, Play, Go to End in that order; keyframe evaluation/interpolation remains Phase 5.
31. Prefer contextual/collapsible controls over permanently visible panels; every control must justify its workspace cost.
32. Group Preview pan/lock and zoom controls in a collapsible smart tools panel anchored at the lower-right of the Preview workspace.
33. Keep a compact Transform handle at the selected object's lower-right corner inside Preview. Diagonal/radial drag scales uniformly outward/inward; horizontal drag rotates, with leftward drag rotating counter-clockwise. Do not translate the object from this handle. Use an expand/resize glyph rather than a four-way move icon, and use a 56px invisible touch target centered 24px inside the object while visually offsetting the small glyph onto the exact corner; keep the hit target within the Stack's actual hit-test bounds.
34. Offer optional 3×3 composition grid, center guides, and safe-area overlay in the smart panel. Guide overlays must not intercept object gestures.
35. Keep the smart panel collapsed by default; expand it only when requested so the canvas remains clear.

**Phase boundary:** thumbnail display and supporting bounded extraction/cache are Phase 3 presentation work. Playback/frame scheduling is Phase 4. Keyframe engine is Phase 5. Speed/slow-motion/curve controls may be UI-only in Phase 3.

**Implementation and validation status (2026-12-30):** The latest UI direction remains: CapCut-inspired centered Preview, fixed persistent track-adaptive bottom toolbar, a collapsible lower-right Preview smart panel for pan/lock, zoom, 3×3 grid, center guides, and safe-area overlay; a smaller object-transform affordance attached to the selected object's lower-right corner, with a 32px hit target inside the local Stack's actual hit-test bounds; centered Go to Start/Keyframe/Play/Go to End controls; horizontal Timeline swipes scroll through clips, deliberate long-press moves clips, and close zoom exposes per-frame ruler ticks, and continuous bounded Timeline resizing. CI run `52679213867` passed format and analysis but failed 3/43 widget tests due to a stale Clip inspector assertion, legacy Split/Delete tooltip expectations, and toolbar coupling to the body Column. The corrective revision removes the duplicate inspector header control, keeps the inspector available through Trim, restores stable tooltip labels, pins the toolbar in Scaffold's bottomNavigationBar slot, and updates widget tests. New CI validation and physical-device acceptance are pending.

Terminology: a **track** is the horizontal lane; a **clip** is the item inside it. Trim changes clip boundaries; Transform changes object geometry.


Terminology: a **track** is the horizontal lane; the colored rectangle inside it is a **clip**. Duration changes apply to the clip edges, not by stretching the track lane itself.

Still pending:
- Moving clips between tracks, waveforms, snapping, and required device workflow verification.
- Actual media decoding/playback, keyframe interpolation/effect graph, and export remain later-phase work.

All timeline edits must continue to mutate the shared project model. Placeholder starter clips remain editing fixtures only, not imported media.

## Phase 3 targeted repair checkpoint — REOPENED (2026-12-30)

The earlier Phase 3 checkpoint remains accepted as historical progress; this is a scoped reopen, not a phase reset. Preserve prior editor interactions and Phase 4 seek/scrub behavior.

### Repair scope
- **Blank Preview:** an empty project, empty track, deselected timeline, or playhead outside all visual clips leaves the canvas blank/black. Do not paint “YOUR NEXT FRAME STARTS HERE”, track names, or file names as fake visual content.
- **Selection-independent composition:** render all active visual clips returned by `evaluateAtFrame`, whether or not selected. Video and image use their media frame/image source. Text clips render their `clip.text` content throughout their active timeline range; selection adds only the outline and transform handle. Shape clips render their shape visual throughout their active range. A clip outside its active range is not rendered.
- **Layer order and track kinds:** the topmost timeline row is composited above lower visual rows. Audio and adjustment tracks do not create standalone text/name placeholders; audio remains non-visual in Preview, while adjustment behavior is deferred to the effect/renderer phases. Hidden tracks remain excluded.
- **Track reorder from timeline:** vertical reorder must be available in the timeline lane itself, not only the header. Provide a visible lane drag grip that stays reachable after horizontal scrolling and support delayed vertical drag from empty lane space. Preserve horizontal lane/ruler scrolling, long-press horizontal clip movement, and trim-edge gestures.
- **Delete Track:** selected-track action with confirmation. Remove the track and its timeline clips, retain imported media references in Project Assets, and support Undo/Redo.

### Repair acceptance gate
- [ ] Empty project Preview is black/blank; no generic “next frame” prompt appears over the canvas.
- [ ] Empty track header selection does not create a Preview object or track-name label.
- [ ] Active text stays visible after selection is cleared and disappears only when its clip range ends or its track is hidden.
- [ ] Active shape stays visible after selection is cleared.
- [ ] Video/image continue to render; a deselected text/shape layer composes above lower visual tracks according to track order.
- [ ] Audio and adjustment tracks do not paint fake labels/placeholders into Preview.
- [ ] A video/image/text/shape clip outside the playhead range is not rendered merely because its track/header is selected.
- [ ] Track rows can be vertically reordered using a grip inside the timeline lane after horizontal timeline movement.
- [ ] Vertical reorder from an empty lane area works; horizontal swipes still scroll ruler and lanes together.
- [ ] Long-press horizontal clip movement and edge trimming remain functional.
- [ ] Deleting a track requires confirmation, preserves Project Assets, and can be undone/redone.
- [ ] Existing editor, Preview seek/scrub, and lifecycle regression tests remain green.
- [ ] Build Debug/Profile APKs and complete Xiaomi 12 device regression before considering this repair checkpoint accepted.

**2026-12-31 user status:** the latest APK is installed and the user reports all current checks are safe. The user explicitly instructed that Phase 3 must remain open because additional editor work will return to this phase. Preserve its checklist and backlog; do not mark Phase 3 closed.

Phase 4 persistent-session work is authorized to continue in parallel. The diagnostic sheet is implemented, while its CI/device validation and production playback integration remain open.

## Phase 4 — Playback and frame scheduling
**Status: COMPLETE for the agreed single-active-video scope — Phase 4.7 passed 41/41 on Xiaomi 12 and CI #381 passed tests plus Debug/Profile APK builds.** AbsentMotion's architecture study and the Flutter-Frame source audit are recorded in [docs/PHASE4_PLAYBACK_DESIGN.md](PHASE4_PLAYBACK_DESIGN.md). Phase 3 remains intentionally open by user direction and can be revisited independently.

### AbsentMotion study — architecture findings (2026-12-30)
- `PlaybackLoop` in shared Compose editor code uses monotonic frame callbacks and an anchored start frame/time/FPS/speed model, with optional audio-position sync. It derives position instead of accumulating rounded frame durations.
- Android `VideoLibrary` owns a conflated latest-request channel and per-visible-video-layer `Session` objects. Sessions have conflated worker queues, decoder locks, obsolete-request checks, reusable decoder pooling, and explicit cleanup.
- `VideoDecoder` uses presentation timestamps and sync-sample indexes to choose continue/join/seek behavior; it bounds retained nearby frames and checks obsolescence during decode.
- Android `MediaCodec` feeds `ImageReader`/hardware-buffer frames with explicit ownership/release. A media-backend interface supports system/optional fallback readers.
- `EngineThread` serializes native scene/render operations on a dedicated HandlerThread and coalesces render invalidations. JNI passes timestamped hardware buffers into a C++/Skia scene compositor.
- The native side separates video frame import from scene composition and owns GPU backend selection/recovery, memory monitoring, texture lifetime, and persistent pipelines.
- Preview pre-render/cache uses bounded frame storage, a separate decoder/player worker, generation checks, and a live/cached handoff. It is an optimization, not the initial playback correctness mechanism.
- Adapt these principles independently; do not copy source, APIs, implementation, cache constants, or performance claims.

### Flutter-Frame source audit (2026-12-30)
- `lib/domain/project_model.dart` already provides integer `FrameTime`, rational project FPS, asset metadata, clip source-in offsets, and deterministic `EditorProject.evaluateAtFrame` mapping from timeline frame to source frame.
- `AssetReference` contains app-private imported-media URI, kind, duration, dimensions, MIME type, frame rate, codec, and audio metadata. `TimelineClip` supplies timeline start/duration and source-in.
- `lib/data/media_import_service.dart` copies media into app-private per-project storage and persists metadata/thumbnail references.
- `lib/editor/editor_screen.dart` still owns `_playheadFrame`; timeline navigation/scrubbing updates it, while Editor Play remains disabled. The editor schedules post-frame synchronization with `PreviewFrameController`.
- `lib/engine/preview_frame_controller.dart` evaluates active video clips, resolves source timestamps through rational project FPS, and owns latest-wins requests and decoded-frame lifetimes. `lib/engine/android_frame_provider.dart` supplies MediaCodec frames; Preview displays the latest decoded video frame, source rotation, imported images, and a stored thumbnail while a replacement frame is decoding.
- `PlaybackFrameDriver` and the editor-owned Flutter `Ticker` now tick `PlaybackScheduler` and synchronize the playhead/Timeline. This is only a monotonic editor clock; it does not prove realtime video presentation because the persistent MediaCodec session is not yet connected to the production Preview stream. Editor Play stays disabled.

### Component boundaries
1. **PlaybackScheduler + MonotonicClock:** deterministic stopped/paused/playing state, rational speed/FPS math, seek and composition boundaries. Production clock is stopwatch-backed; tests inject a manual clock.
2. **FrameRequest + FrameTicket:** immutable project/clip/asset/timeline/source identity, session generation, per-stream request sequence, and cooperative cancellation token.
3. **FrameRequestGate:** latest-wins validity per clip stream. Seek/project switch/stop/dispose invalidates old generations; separate clip streams remain independently valid.
4. **FrameProvider + FrameResult + DecodedVideoFrame:** asynchronous platform boundary with timestamp, memory estimate, and explicit release ownership.
5. **PlaybackMetrics:** bounded counters and latency samples; no unbounded diagnostic history.

### 4.1 — deterministic scheduler and contracts
**Status: ACCEPTED — CI/build and physical-device checklist passed.**

Implemented:
- `lib/engine/playback_scheduler.dart`: injectable monotonic clock; rational FPS and signed rational speed; stopped/paused/playing/disposed states; seek/re-anchor; reverse playback; frame-boundary pause; no cumulative rounded-frame drift.
- `lib/engine/frame_pipeline.dart`: per-clip latest-wins frame tickets; session generations; cooperative cancellation; async `FrameProvider`/`FrameResult` contracts; explicit decoded-frame disposal; bounded playback counters and latency samples.
- Tests in `test/engine/playback_scheduler_test.dart` and `test/engine/frame_pipeline_test.dart` cover rational 30000/1001 timing, ten-minute drift, transitions, speed changes, reverse/end boundaries, stale requests, cancellation, independent clip streams, resource disposal, and bounded metrics.

**CI evidence:** [run #155](https://github.com/whyuu19/Flutter-Frame/actions/runs/52704886981) and [run #156](https://github.com/whyuu19/Flutter-Frame/actions/runs/52705250635) completed all steps for Phase 4.1. The Editor Play button remains disabled because no playback-to-Preview integration exists.

### 4.2 — Android frame provider
**Historical baseline — superseded by the accepted Phase 4.2b MediaCodec decoder.** The 4.2a build had a partial 19/21 device report; its original test interpretation is retained below.

#### 4.2a — native extraction baseline
- Added `tool/android/MainActivity.kt` and `tool/android/AndroidFrameBridge.kt`. `tool/bootstrap_android.sh` applies these templates after generating the Flutter Android host project, so CI and local bootstrap retain the native bridge even though generated `android/` files are not stored in Git.
- Added `lib/engine/android_frame_provider.dart`, a replaceable Dart `FrameProvider` adapter with an injectable asset-path resolver and platform-channel boundary.
- Native extraction uses `MediaMetadataRetriever` on a bounded worker (one active worker, queue capacity eight), keeps one retriever session per imported asset, validates app-owned absolute file paths, limits output dimensions, returns JPEG bytes, and releases retrievers on asset/provider teardown.
- Frame requests now optionally carry `sourceTimeMicroseconds`; this initial Android provider requires it so timestamp conversion remains an upstream responsibility and can later account for variable-frame-rate media.
- `timestampIsExact` is always false for this adapter. Android documents `OPTION_CLOSEST` as returning a representative nearby frame and does not guarantee that a frame exists at the requested timestamp. This baseline must not be described as PTS-exact decoding or real-time playback. See the [Android MediaMetadataRetriever API](https://developer.android.com/reference/android/media/MediaMetadataRetriever).
- Dart tests cover asset session reuse, requested timestamp forwarding, cancellation before native work, timestamp-accuracy marking, explicit byte ownership, and idempotent disposal.
- **CI/device report:** [CI #161](https://github.com/whyuu19/Flutter-Frame/actions/runs/52708156026) passed format, analysis, automated tests, Debug/Profile APK builds, and artifact uploads. The first user-reported device checklist recorded 19/21 items as passed. No reproducible crash or resource leak was reported.

#### 4.2a physical-device checklist interpretation (2026-12-30)
- **Portrait/landscape coverage — NOT TESTED in the 4.2a baseline:** this is a source-media orientation check, not a project-creation mode selector. The later 4.2b device checklist reported portrait and landscape processing passed.
- **Different request positions produce visually corresponding frames — DEFERRED in the 4.2a build:** that revision's Preview was not connected to `AndroidFrameProvider`, so the imported filename did not demonstrate decoded output. Phase 4.3 now adds seek/scrub presentation; verify visual correspondence on the new APK rather than retroactively attributing it to 4.2a.
- The user marked frame extraction and byte readability as passed. Treat those as device-verified only to the extent they were observed through a separate diagnostic/log/test path; seeing only the imported filename in Preview is not evidence that a decoded frame was displayed.
- These two gaps were not recorded as decoder defects. The 4.2a baseline remains a historical partial report (19/21); the later 4.2b decoder was separately accepted with 19/20 device checks.

#### 4.2b — MediaExtractor/MediaCodec PTS-aware extraction
- Added `tool/android/MediaCodecFrameDecoder.kt`: select the video track, seek to the previous sync sample, decode forward with MediaCodec, and choose the closest actual output PTS before/after the requested source time.
- Return the selected `BufferInfo.presentationTimeUs` as the frame PTS; `timestampIsExact=true` means the PTS is an actual decoder timestamp, not that every requested microsecond is a present frame.
- Convert flexible YUV_420_888 output into a bounded JPEG only for the selected nearest-PTS candidate, preserve source rotation metadata, and return a controlled error when the decoder cannot expose supported image output. Do not silently fall back to approximate retriever timestamps.
- Use the extractor-provided `MediaFormat` CSD automatically at codec start; queue ordinary compressed samples without extra key-frame or codec-config flags.
- Bound decode wall time (15 seconds), decoded output count (1,200), and queued work (8). Add request-ID cooperative cancellation from Dart through the native bridge.
- Add Dart tests for PTS values, rotation, and in-flight cancellation.

**Validation evidence:** the user confirmed CI #165 was green and reported **19/20 Android device checks passed**, with no bug notes. The only unchecked item was optional VFR coverage when a suitable sample is available; record it as pending, not failed. The 4.2b decoder is accepted as a random-access frame-extraction provider, not as a realtime playback loop.

### 4.3 — playback and Preview integration
**Accepted for this checkpoint — user-reported Android device acceptance 25/25 passed, 0 failed, 0 untested.**

Implemented:
- `PreviewFrameController` evaluates active video clips with `EditorProject.evaluateAtFrame` at the canonical integer playhead frame.
- It converts source frames through rational project FPS at the decoder boundary, then requests the nearest actual MediaCodec output PTS.
- Per-clip latest-wins tickets, generation invalidation, cooperative cancellation, stale-result disposal, previous-frame retention during decode, and source-aware frame cleanup protect timeline scrubs and project/source changes.
- Editor Preview displays decoded JPEG video frames, imported still-image layers, source rotation metadata, and the stored video thumbnail while a new frame is decoding.
- Timeline scrub/playhead changes drive this random-access Preview. Continuous playback and Editor Play remain disabled.
- Diagnostic chain: [FlutterFrameTimeline] records scroll offset and canonical frame; [FlutterFramePreview] records target source frame/time, returned PTS, latency, controller errors, and stale/cancelled results; [FlutterFramePreviewUI] records Preview synchronization and listener notifications; native FlutterFrameMedia records request arrival, queue wait, actual PTS/delta, worker/decode duration, output geometry, cancellation, and exceptions. CI #184 passed the timestamp-handoff widget test and Debug/Profile packaging. The follow-up frame-driver/editor-ticker implementation is under CI #200.

- **2026-12-30 — Phase 4.3 Android acceptance completed:** the user completed all 25 device checks and reported **25/25 passed, 0 failed, 0 untested**. Mid/end seeking, repeated forward/back scrubbing, rapid scrubbing, final-frame correspondence, and stale-result rejection all passed. The earlier CI #180 report (21/25, 2 failed, 2 untested) remains historical; the user clarified that the apparent mid/end seek failures were a test misunderstanding and confirmed those seeks work. Phase 4.3 seek/scrub is accepted for this checkpoint. Continuous playback remains deferred; Editor Play stays disabled until a monotonic frame driver and sustained playback validation are complete.

- **2026-12-30 — Phase 4.3 diagnostic instrumentation validated:** Dart/native traces cover Timeline/playhead synchronization, Preview requests and notifications, MediaCodec request/PTS/latency, cancellation, stale-result rejection, and decoder errors. CI #184 passed the Timeline-to-source-timestamp widget integration test and Debug/Profile APK packaging; the diagnostic revision was subsequently exercised by the user's 25/25 on-device acceptance report. No media paths or file contents are logged.

Remaining 4.3 scope:
- Complete mixed-layer composition for text, shapes, and adjustment tracks, including ordering and transform behavior.
- Add widget/integration regressions for Preview correspondence, multiple video layers, clip/source replacement, and project switches.
- **Frame-clock driver first slice implemented:** `PlaybackFrameDriver` samples `PlaybackScheduler` from the editor's Flutter `Ticker`; frame snapshots keep the fixed playhead and synchronized timeline content aligned. Manual timeline interaction, edits, and app lifecycle changes pause the driver. Deterministic driver tests and an explicit locked-Play widget test are included. CI #200 caught a missing explicit `Ticker` import; commit `a71be341` fixes it, and CI #204 has passed format, analyze, and tests while APK packaging is still running.
- The driver is not yet evidence of realtime video playback. The current MediaCodec bridge is a random-access decode service. Keep Play/Pause disabled until continuous decode/presentation can sustain the project's frame cadence and is accepted on the target device.
- Validate background/foreground, repeated editor lifecycle, missing/corrupt sources, cancellation, and memory cleanup on the target Android device.

### 4.4 — prefetch, memory, and metrics

**Initial bounded decode-handoff slice implemented; the sub-phase is not complete.**

**Target-device acceptance for this first slice (2026-12-30): 29/29 passed, 0 failed, 0 untested.** The checklist covered startup/integration, forward/reverse and rapid decode-queue scrubbing, latest-result correctness, multi-clip navigation, memory/cache behavior, project/editor lifecycle and cancellation, editing regressions, audio/video Preview synchronization, and confirmation that Play remains locked. The bounded queue + LRU cache slice is accepted on-device; directional prefetch, persistent native decoder sessions, sustained presentation, and playback acceptance remain open.
- `FrameDecodeQueue` serializes platform decode work to one active request and at most eight pending requests in the Preview controller. It coalesces superseded work for the same clip, cancels discarded tickets, bounds the queue, and ranks visible-frame work ahead of future forward/reverse prefetch requests.
- `PreviewFrameController` now uses that queue and retains decoded frames in LRU order under a configurable resident-frame budget (32 MiB default, roughly five 1280×1280 RGBA estimates). Over-budget frames are explicitly disposed; current/peak estimated bytes and eviction counts are exposed through `PlaybackMetricsSnapshot`.
- Queue diagnostics expose active/pending depth, peak pending depth, starts/completions, replacements, capacity drops, and cancelled-before-start work. Recent decode-latency samples remain bounded.
- Unit tests cover single-worker serialization, priority under capacity pressure, pending cancellation/coalescing, disposal, stale-result rejection, previous-frame lifetime, and memory-budget eviction.
- **Still open:** actual directional prefetch is intentionally not scheduled until physical-device decode latency is measured. The random-access seek/scrub path still creates one decoder per request. The persistent MediaCodec pull-session backend now has a Debug/Profile diagnostic sheet, but is not connected to the production playback scheduler or Preview presentation. Frame lateness, sustained presentation metrics, and measured throughput remain outstanding. Keep Play locked.

### Persistent decoder backend — first implementation slice

- **2026-12-30 — Persistent MediaCodec session backend, first slice:** added `MediaCodecPlaybackSession`, which keeps one `MediaExtractor`/`MediaCodec` pair alive across sequential frame pulls. The Android bridge now exposes start/next-frame/seek/close operations, permits at most two live playback sessions, rejects overlapping next-frame pulls for one session, uses the existing bounded native worker queue, and supports cancellation and deterministic cleanup. The first output after open/seek skips decoded frames earlier than the requested PTS. Dart `AndroidFrameProvider` exposes the matching API; contract tests cover sequential pulls without restarting the session, seek, cancellation, close, and provider disposal. **This is a backend bring-up only:** frames still travel as JPEG over MethodChannel, the API is not yet connected to `PlaybackFrameDriver`/`PreviewFrameController`, sustained FPS has not been measured, and Editor Play remains locked.
- Native session cap: two concurrent sessions. Each session accepts only one in-flight `nextPlaybackFrame` pull at a time; session calls run on the existing single bounded native worker.
- Each pull emits one decoded JPEG frame carrying the actual MediaCodec output PTS, or an explicit end-of-stream result. Seek flushes/repositions the existing codec/extractor pair and skips earlier output frames until the requested PTS boundary is reached.
- The backend is not yet the final rendering transport. JPEG conversion and MethodChannel delivery remain potential throughput bottlenecks; this slice must not be described as 30/60 FPS playback.

### Persistent-session diagnostic sheet — first implementation slice (2026-12-31)

- Added `lib/editor/persistent_playback_diagnostics_sheet.dart`, available from **Editor → More actions → Playback diagnostics** only in Debug/Profile builds.
- The sheet selects an imported video, opens one persistent `MediaExtractor`/`MediaCodec` session, and pulls the next frame only after the previous pull finishes on a Flutter display callback. No overlapping pulls are intentionally queued by the diagnostic widget.
- It displays the most recent JPEG frame and reports total frames received, observed arrival FPS over a rolling bounded sample window, last pull latency, actual MediaCodec output PTS, PTS delta, in-flight state, EOS, and errors.
- It supports a +1 second seek within the same native session, stop/cancel, deterministic session release, and closes the session when the app enters an inactive/background lifecycle state or the sheet is disposed.
- The editor shares its existing `AndroidFrameProvider` with the sheet, but the diagnostic flow is deliberately separate from `PlaybackFrameDriver`, `PreviewFrameController`, and the normal Editor Play action. This is a diagnostic harness, not production playback.
- CI and Xiaomi 12 diagnostic acceptance are pending. No measured FPS, stable cadence, or throughput claim is made until the user runs this panel on the physical device. Editor Play remains locked.

### 4.5 — Xiaomi 12 Android regression acceptance (passed)

**User-reported device acceptance (2026-12-30): 33/33 checklist items passed, 0 failed, 0 untested.** The user marked every item in the issued checklist as passed after in-depth testing.

Coverage:
- Startup and integration: launch, existing project reopening, imported media visibility/selection, and editor responsiveness.
- Timeline and Preview: first-frame display, repeated/rapid forward and reverse scrubbing, start/middle/end seek, and responsiveness after repeated seeks.
- Editor interactions: clip selection, Split/Delete, contextual toolbar, and editor controls.
- Lifecycle: app switching, screen off/on, project reopening, and repeated editor open/close.
- Device stability: no abnormal heat, sustained RAM growth, app termination, prolonged freeze, or progressive performance degradation reported.
- Playback-state regression: Play remains locked; no simulated playback or unexpected state changes.

**Scope boundary:** this is acceptance of the existing editor, Preview/seek-scrub, lifecycle, and device-regression baseline on Xiaomi 12. It does **not** exercise the persistent MediaCodec session API through native start/next-frame/seek/close calls, prove sequential frame output on-device, measure sustained FPS/frame pacing, or validate continuous presentation. Keep Editor Play disabled.

**Next gate — physical-device diagnostic acceptance:** open an imported video in Editor → More actions → Playback diagnostics in a Debug/Profile build. Verify repeated session start/stop, sequential increasing output PTS, same-session +1s seek, EOS, cancellation, background/foreground cleanup, and repeated editor open/close. Record observed FPS/cadence, pull latency, PTS deltas, CPU/RAM/thermal behavior and visible frame updates on Xiaomi 12. The current sheet reports frame count/FPS/pull latency/PTS/EOS and previews the last frame; it does not yet count presentation drops/late frames. Decide whether JPEG-over-MethodChannel needs a texture/Surface/HardwareBuffer transport only after measuring it.

### Phase 4.7 — Persistent Playback Integration & Presentation (ACCEPTED — 41/41 Xiaomi 12)

The first integrated path is implemented behind a Debug/Profile-only editor action: **Editor → More actions → Persistent Preview playback test**. Put the playhead inside exactly one active video clip; the current test gate deliberately rejects overlapping/multi-video compositions until multi-stream scheduling is implemented.

- `PersistentPreviewPlaybackController` joins the existing rational-FPS `PlaybackScheduler`/`PlaybackFrameDriver`, persistent `MediaCodec` session API, and `PreviewFrameController`.
- Backpressure is bounded to one native pull in flight and one not-yet-due decoded frame. Stale/cancelled frames are disposed; only the selected clip is routed through the persistent Preview stream.
- The panel supports same-session +1 second seek and reports pull-arrival FPS, Preview post-frame publication FPS, received/published frames, PTS delta/gaps, late/dropped/out-of-order frames, pull latency, and lateness.
- Preview post-frame publication cadence is a Flutter UI presentation proxy, not confirmed physical display scanout FPS. Device validation must compare visible motion and measured cadence, not infer hardware presentation from this counter.
- Added automated coverage for scheduler/Preview handoff, frame cadence sampling, late-frame dropping, same-session seek, cancellation/stop and EOS. CI #381 completed successfully, including automated tests and Debug/Profile APK builds.
- **Xiaomi 12 acceptance: PASSED 41/41, 0 failed, 0 skipped**, covering continuous visible playback, synchronization, seek/stop/restart, sustained cadence/drop/lateness checks, EOS, cancellation, lifecycle/resource release, and device observations.
- The integrated test path is accepted, but this commit does not unlock or alter the normal Editor Play control. Production UI rollout is a separate decision. Phase 3 remains open; Phase 5 implementation is complete for the agreed scope, with CI and Xiaomi 12 acceptance pending.
### Phase 4 exit criteria
- [ ] Deterministic scheduler/state machine and generation/request-gate tests pass.
- [ ] Rational frame-rate math has long-duration drift and boundary coverage.
- [x] Real imported video frames decode and are presented in Preview on Xiaomi 12 for the tested single-active-video path.
- [ ] Out-of-order decode completion cannot overwrite a newer playhead frame.
- [x] Request queues, persistent decoder sessions, decoded-frame ownership, and caches are explicitly bounded; directional prefetch is deferred and non-blocking for this closure.
- [ ] App lifecycle, project switching, cancellation, and disposal are verified.
- [ ] Playback metrics are available and bounded.
- [x] CI #381 passed format, analysis, tests, Debug APK build, and Profile APK build (user-confirmed closeout).
- [x] Xiaomi 12 acceptance is recorded as 41/41; README/roadmap/design evidence is synchronized.

Phase 4 does not implement Phase 5 keyframe/effect evaluation, Phase 6 custom native/GPU renderer, Phase 7 full audio mixing/export, or Phase 8 final performance certification.

## Phase 5 — Animation and effect graph
**Status: ACTIVE — initial domain foundation committed in one changeset.** This first slice is domain-first: no Timeline UI, GPU effects, or native renderer dependency.

### First implementation slice (2026-12-31)
- Added lib/domain/animation_effect_model.dart with immutable clip-local AnimationKeyframeTrack and ScalarKeyframe data.
- Keyframe positions are integer frames local to their owning clip. Evaluation supports Hold, Linear, Ease In, Ease Out, and Ease In-Out; values outside the keyed range hold the nearest endpoint.
- Added a typed declarative EffectGraph with source, color-adjust, blur, opacity, blend, and output node kinds. Validation checks IDs, input references/arity, finite numeric parameters, selected output, and cycles. Topological order is deterministic and upstream-to-downstream.
- Integrated animation tracks and effect graphs into TimelineClip and canonical project JSON. Project schema v4 reads v1–v3 with empty defaults for new fields. Legacy untyped effects payloads remain readable until a separately tested migration.
- Added pure domain tests for interpolation, easing, keyframe validation/serialization, graph validation/order/serialization, and schema-v3 migration. CI is skipped to conserve usage; tests are added but not claimed as run.
- TimelineClip.evaluateAnimatedValuesAt(timelineFrame) exposes pure clip-local values without mutating project state. Preview rendering and editor controls are not wired yet.

### Phase 5 boundaries and next scope
1. Keep keyframe data clip-local and frame-based; never use wall-clock doubles as canonical timeline time.
2. Define typed property/value semantics and transform/property binding before expanding beyond scalar tracks.
3. Keep effect nodes declarative and serializable. Runtime execution and resource ownership remain separate.
4. Validate graph edits atomically; reject missing edges, duplicate IDs, invalid arity, non-finite parameters, and cycles.
5. Add deterministic caching/dirty propagation only after node identity, parameter versions, and upstream dependencies are stable.
6. Integrate evaluation with Preview through a bounded, cancellable evaluation boundary.
7. Expose keyframe/effect controls through contextual editing UX and preserve separate Preview/export quality policies.

**Not included in this first slice:** cubic Bezier custom handles, vector/color keyframe types, transitions, audio automation, effect execution, Preview/GPU integration, visual editing UI, undo/redo operations, and export.

## Phase 6 owns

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
- Optional cubic-curve handles, typed vector/color keyframes, richer property bindings, and expanded evaluator coverage remain future improvements; CI and Xiaomi 12 acceptance are still release gates for the current implementation.
- Audio mixing, audio synchronization, encoder/export workflow, or final export profiles; these remain Phase 7.
- Final product-wide performance certification; that remains Phase 8.
- A promise to copy AbsentMotion's source layout, Skia version, backend selection, memory numbers, or internal APIs.

## 3. Current Flutter-Frame baseline (verified in this repository)

The design is based on the current code, not on an assumed native renderer:

| Area | Current implementation | Phase 6 implication |
|---|---|---|
| Android host | `tool/bootstrap_android.sh` generates the Android host, copies the frame-provider and renderer Kotlin templates, and applies `tool/android/native_renderer.gradle` to enable the tracked CMake target | Keep generated `android/` files out of source control; bootstrap and CI must reproduce the JNI/native build |
| Platform bridge | `tool/android/MainActivity.kt` registers `AndroidFrameBridge` using a MethodChannel | Extend the control plane without putting pixel payloads on MethodChannel |
| Video decode | `MediaCodecPlaybackSession` configures a decoder without a render Surface and encodes each output to JPEG | Preserve this path as compatibility fallback while adding an accelerated frame transport |
| Dart frame ownership | `AndroidEncodedVideoFrame` owns JPEG bytes after the platform-channel response and exposes explicit disposal | Define a separate native/GPU resource handle contract; do not pretend JPEG bytes are GPU textures |
| Decode scheduling | Android bridge uses one worker, a bounded queue, and bounded playback sessions; the persistent playback controller keeps one pull in flight and at most one pending frame | Keep decode scheduling bounded and independent of the render queue |
| Stale work protection | Frame requests carry project/session generation and sequence identity with cooperative cancellation | Carry generation/revision identity across the native boundary too |
| Project model | Integer frame positions and rational frame-rate numerator/denominator are canonical; clips already carry transform, animation tracks, and a declarative effect graph | Native rendering consumes evaluated snapshots; it must not become a second project database |
| Native renderer | P6.1 adds a C++ CPU reference renderer, JNI opaque-handle registry, serialized Kotlin lifecycle host, and feature-gated diagnostics; no GPU resource manager or Flutter external-texture output exists | Keep CPU reference rendering separate from production Preview; P6.2 introduces a GPU backend and Flutter texture only after its build/device gates |

The current persistent MediaCodec session is deliberately a pull API and its output remains JPEG. It is not zero-copy and it does not establish GPU rendering throughput. P6.1's CPU renderer is a separate deterministic reference path; it does not yet consume decoded frames or publish Preview pixels. See `tool/android/MediaCodecPlaybackSession.kt`, `tool/android/AndroidFrameBridge.kt`, `lib/engine/android_frame_provider.dart`, and `lib/engine/persistent_preview_playback_controller.dart`.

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
| P6.2 — first GPU backend | Backend interface + first selected backend; Flutter output texture; resize/attach/detach and deterministic scene render | Golden scene matches CPU reference within declared tolerance; stale-frame and surface lifecycle tests pass |
| P6.3 — decoded-buffer import | HardwareBuffer/ImageReader or equivalent import, PTS/color/crop propagation, fences and explicit producer/consumer ownership | Repeated import/release under playback; no use-after-release; bounded in-flight buffers |
| P6.4 — resource manager | Runtime budgets, pinned-resource tracking, cache/eviction, memory-pressure trim | Budget/eviction tests; memory callbacks never evict in-flight resources |
| P6.5 — recovery/fallback | Device self-check, backend health record, bounded retry, context/surface recreation, JPEG compatibility route | Simulated and physical failures recover or report unsupported state without crash loops |
| P6.6 — device acceptance | Xiaomi 12 plus lower-memory device benchmarks and lifecycle stress | Repeated visual, playback, memory, surface, and recovery checks; limitations recorded |

P6.1 implementation record (2026-12-31): `tool/android/cpp/` now contains a dependency-free CPU RGBA reference renderer, a JNI shared-library entry point, and host-side CMake tests. The JNI registry exposes monotonically allocated opaque IDs rather than native pointers; the Kotlin `NativeRendererHost` serializes create/render/diagnostic/destroy work on one HandlerThread and destroys the handle from Activity teardown. The `com.flutterframe/native_renderer` control channel exposes `runCpuReferenceSelfTest` and `getDiagnostics`; `lib/engine/native_renderer_diagnostics.dart` is the Dart wrapper. The diagnostics only return status/checksum/metadata, never pixel arrays. `tool/bootstrap_android.sh` copies the Kotlin templates and applies the generated app Gradle integration to build the tracked CMake library. Production MediaCodec/JPEG Preview remains unchanged.

Validation record: `bash tool/test_native_renderer.sh` passed 1/1 CTest suite (3 assertions). JNI C++ syntax passed a host JDK-header compile check, and the Kotlin templates passed a local `kotlinc` syntax check with Android/Flutter API stubs. These checks are not substitutes for the generated Android Gradle/NDK Debug/Profile build or physical-device JNI lifecycle tests, which remain pending. No APK or GPU renderer is claimed by this source commit.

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
- CMake 3.22.1 is declared by the Android native-build template; the generated Flutter `ndkVersion`, NDK installation, supported ABI set, and full Gradle integration still require verification by the Android CI build.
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

## Phase 7 — Audio and export pipeline
Add audio timeline/gain/mute/sync, device-aware export profiles, timestamp-ordered frame rendering, encoding, progress/cancellation, cleanup, and output validation.

## Phase 8 — Stabilization and performance
Add repeatable benchmark fixtures, p50/p95 frame latency, dropped-frame/export/RAM/thermal metrics, lifecycle and permission tests, diagnostics, migration regression, and published device-specific limitations.

## Dependency map
```text
Phase 0 Build baseline
       |
Phase 1 Project model + timebase
       |
Phase 2 Media import ----+
       |                 |
Phase 3 Editing workspace|
       |                 |
Phase 4 Playback/scheduler
       |
Phase 5 Animation/effect graph
       |
Phase 6 Native renderer/GPU resources
       |
Phase 7 Audio + export
       |
Phase 8 Stabilization
```

- **2026-12-31 — Phase 3 remains open; Phase 4 work resumes:** the user installed the latest APK and reports the current checks are safe, but explicitly directed that Phase 3 must not be closed because the editor will be revisited later. Keep its backlog available. Phase 4 execution continues in parallel. A Debug/Profile-only persistent MediaCodec diagnostic sheet was added; it displays sequential frame output, observed FPS, pull latency, actual PTS/PTS delta, EOS/errors, and supports same-session seek and stop/release. This remains separate from production Editor Play/Preview and awaits CI plus Xiaomi 12 device validation.

- **2026-12-30:** Corrected the Preview layout after user clarification: the transform affordance follows the selected object and sits just outside its top edge, while remaining within the Preview canvas. Pan/lock and zoom now belong in a collapsible smart panel at Preview's lower-right, with optional 3×3 grid, center guides, safe-area overlay, and reset view. The panel is collapsed by default; guide overlays ignore pointer input. Added geometry, toggle, and gesture regression assertions. CI/device verification pending.
- **2026-12-30:** CI run #132 passed formatting and analysis but failed one Preview widget test because the new Pan row was still queried using its former toolbar tooltip. Added tooltips to smart-panel action rows and changed the test to use the stable Pan action key; CI run #134 will validate the correction.
- **2026-12-30:** CI run #133 passed formatting and analysis but the grid overlay widget assertion failed because the test attempted to interact with a scrollable panel row outside its visible viewport. Prioritized composition guides at the top of the panel, exposed a keyed scroll surface, and changed tests to ensure each action is visible before tapping. CI run #135 validates this follow-up.
- **2026-12-30:** Corrected the transform-handle widget hierarchy so its small visual handle is a sibling of the selected object in a local Stack. It follows the object's transform, sits just above its bounds, remains inside the Preview canvas, and ignores pointer input so direct object gestures are unaffected. CI validation pending.
- **2026-12-30:** Phase 3 interaction refinement: shrink the Transform handle and attach it just outside the selected object's lower-right corner inside Preview; tapping activates Transform mode and dragging the handle moves the object. Place Keyframe in a dedicated compact row immediately above the ruler, aligned to the center playhead; keep Go to Start, Play, and Go to End separate and centered in the transport row. Change clip body movement to long-press drag so ordinary horizontal swipes over clips scroll the Timeline; move track reorder initiation to the track header. Increase the Timeline zoom ceiling proportionally to project frame count/visible lane width and display per-frame ruler ticks at close zoom, with stronger five-frame and one-second marks. Add widget tests for handle interaction, transport placement, swipe-versus-move behavior, and frame ticks. CI verification pending.
- **2026-12-30:** CI run #138 stopped in Dart formatting because a duplicated `_timeline()` declaration remained at the boundary after replacing the transport method. Removed the duplicate declaration so the Timeline method closes the editor state normally; rerun CI to validate format, analysis, tests, and APK packaging.
- **2026-12-30:** CI run #139 passed formatting but stopped in static analysis because `Colors.white18` is not a Flutter `Colors` constant. Replaced the unsupported minor-tick color with an explicit white alpha color (`0x2EFFFFFF`); rerun full validation.
- **2026-12-30:** CI run #140 passed formatting and analysis. The widget suite exposed a Preview geometry assertion: placing the small Transform handle entirely outside both object edges could put its center outside the canvas on the test viewport. Refined the affordance to straddle the lower-right object corner (most of the icon remains inside the object's canvas bounds) while retaining a full drag hitbox and functional move gesture; update the widget assertion to verify the corner anchor remains visible. Timeline swipe, per-frame ruler and centered Keyframe tests passed in #140.
- **2026-12-30:** User correction: Keyframe does not belong in the transport group. Move its button to a dedicated compact row immediately above the Timeline ruler, centered exactly on the fixed center-playhead line. Restore transport order and spacing to Go to Start → Play → Go to End, with the group centered. Add widget geometry assertions for the Keyframe-to-ruler/playhead alignment and transport positions; CI verification pending.
- **2026-12-30:** Final Phase 3 interaction correction: the Preview Transform handle is a CapCut-style single-corner control, not a move handle. A diagonal/radial drag scales uniformly (outward enlarges, inward shrinks); a horizontal drag rotates (leftward drag rotates counter-clockwise). The handle does not translate the object. In the Timeline, tapping empty lane space only deselects; it no longer seeks the playhead or shifts synchronized scroll position. Horizontal swipes still scroll and clip move remains deliberate long-press. Widget tests cover scale direction, rotation direction, and no-jump deselection. CI verification pending.
- **2026-12-30:** Refined Transform handle gesture classification: choose Rotate when the drag aligns more strongly with the horizontal axis than the object's radial corner direction; otherwise choose Scale. This keeps diagonal scale behavior stable for wide or tall objects and locks one mode per gesture.
- **2026-12-30:** Follow-up for CI #143: the empty-track deselection/no-jump regression test passed. The new Transform handle test exposed that the drag-start handler could return without initializing when the selected object's render reference was unavailable at that exact gesture frame. Added a safe lower-right radial fallback while preferring the measured object center when available, so handle drags always initialize for a valid selected clip.
- **2026-12-30:** CI #144 showed the corner handle's `onPan` recognizer did not reliably receive the scale drag in the nested Preview/InteractiveViewer gesture arena. Changed the handle's manipulation path to raw pointer tracking with a tap recognizer retained for activation; this mirrors the existing working direct-object pointer path and preserves one-pointer gesture-mode locking. Rerun widget tests and APK build.
- **2026-12-30:** Simplified the Preview corner handle to a single raw `Listener` instead of nesting a `GestureDetector` pan recognizer around it. Pointer movement beyond tap slop performs the locked Scale/Rotate gesture; a short pointer down/up activates Transform mode. This avoids gesture-arena competition with the Preview viewport and makes the handle's interaction path deterministic.
- **2026-12-30:** CI #147 static analysis caught a PointerDownEvent API mismatch in the raw-pointer handle path (`position`, not `globalPosition`). Corrected the start-point read; format had passed, tests/build were blocked until analyze passes.
## Phase 3 follow-up — free Timeline interaction with no magnets (2026-12-31)

This is a targeted usability follow-up to the reopened Phase 3 workspace, not a change to the product direction or a Phase 4 playback task.

- The fixed vertical playhead remains centered in the Timeline viewport and aligned with the dedicated Keyframe control. Existing Major/Minor ruler ticks are unchanged.
- Horizontal clip drag follows the pointer directly; no clip-edge, playhead, ruler-tick, or neighbouring-clip magnet is active.
- Timeline scrubbing follows the requested scroll position directly; the fixed playhead does not magnetically align to clip starts or ends.
- No transient pale-white alignment guides are shown during Timeline clip movement. Timeline pointer tracking uses global coordinates so a row rebuild or category focus change does not shift the drag origin; axis-lock slop is 2px. Same-lane overlap and project-duration checks remain domain constraints.
- Preview center alignment remains a separate Preview behavior and is not part of Timeline snapping. Widget regressions cover category-lane horizontal clip movement and free scrubbing close to a clip edge. CI and physical Xiaomi 12 verification remain pending; this note does not claim either has passed.

## Decision log
- **2026-12-30:** Preview/transport layout revision: moved Preview pan and zoom controls into a dedicated strip above/outside the project canvas; moved and reduced the selected-object transform affordance so it no longer sits over the object; centered the Go to Start/Play/Go to End cluster and moved Keyframe to the right end. Added widget geometry assertions for these placement rules. CI and device verification are pending.
- **2026-12-30:** CI investigation: run `52679213867` passed format and static analysis but failed 3/43 widget tests. Failures came from a stale Clip inspector assertion, legacy Split/Delete tooltip expectations, and toolbar placement inside the resizable body Column. Fixes: remove duplicate Clip inspector entry (Trim opens the inspector), restore Split/Delete tooltip labels, anchor toolbar via Scaffold `bottomNavigationBar`, and update regression tests. Corrective CI validation and device acceptance are pending.
- **2026-12-30:** Follow-up CI run `52679594554` failed in `flutter analyze` before tests: the `selected` local in `_timeline()` was unused. Removed that declaration; this directly addresses the sole warning that made analysis exit with code 1. Test/build and device validation of the correction are pending.
- **2026-12-30:** User correction supersedes prior Phase 3 toolbar/Preview details: use centered CapCut-inspired Preview; keep toolbar permanently visible/fixed while adapting actions by selected track; remove toolbar dragging and hide-on-deselect; move keyframe entry beside the live playhead timecode; use smooth bounded pixel-height Timeline resizing.
- **2026-12-30:** Consolidated latest Phase 3 device feedback into the active backlog: video clip thumbnails; hideable track header and independent visibility; tap-empty deselection; resizable Timeline; Preview lock and unified transform gestures; aspect-ratio-safe transforms; draggable contextual toolbar with Split/Delete; Trim/Transform/scissors duplication audit; Speed, Static Slow Motion, and Speed Curve UI; compact top area and workspace-efficiency rule. Keep speed controls cosmetic in Phase 3; playback/retiming and keyframe engine remain later-phase work.
- **2026-12-29:** CapCut-inspired workspace/UX with independently implemented AbsentMotion-inspired rendering architecture; preview responsiveness and final export quality use separate policies over one project model.
- **2026-12-29:** Dedicated Home Screen and supplied purple FL/play logo adopted as Home identity and Android launcher icon.
- **2026-12-30:** Begin Phase 3 ahead of Phase 2 completion by implementing model-driven timeline editing against placeholder clips. Real media-backed clips remain gated on Phase 2 picker/import work.
- **2026-12-30:** Add vertical track reordering and continuous pinch-to-zoom; CI covers model reorder, widget reorder, and pinch gestures.
- **2026-12-30:** Record user-requested Phase 3 refinement backlog: zoom-synchronized ruler ticks; direct row drag without a separate handle; compact track header; keyframe controls near playhead; haptic drag feedback; contextual toolbar; editable text content.
- **2026-12-30:** User directed strict sequential phase execution: finish each phase's scope and exit criteria before beginning the next; defer later-phase features and require device acceptance where specified.
- **2026-12-30:** User explicitly set Phase 2 as the active priority and asked to finish its exit criteria before resuming Phase 3 refinement. Phase 3 feedback remains backlog, not discarded.
- **2026-12-30:** Media picker configured for multi-selection; add schema-v1-to-v2 migration and imported-metadata round-trip tests.
- **2026-12-30:** Reconfirmed and documented in detail that AbsentMotion is the architecture/engineering reference and CapCut is the visual design/editing-experience reference. The two roles, engineering rules, and phase implications are explicitly separated in the binding product-direction section above.
- **2026-12-30:** Return to Phase 2 before expanding Phase 3: implement Android SAF-based video/image/audio import, app-private persistence, metadata/thumbnails, project library, and timeline placement.
- **2026-12-30:** User-reported Phase 2 Android device checklist passed 7/7: video, image, and audio import; multi-select; timeline insertion; persistence; and picker cancellation. The user confirmed persistence included an explicit process force-stop/relaunch, with project and imported media available afterward.
- **2026-12-30:** Phase 3 refinement is authorized to proceed despite CI run #75 being manually cancelled; cancellation is neither a green result nor a code failure. Phase 1 target-device force-stop/relaunch acceptance and Phase 2 device acceptance are confirmed passed. Preserve the existing Phase 3 implementation and all recorded UX backlog; do not begin Phase 4 playback early.
- **2026-12-30:** Refine Phase 3 interaction requirements: fixed centered playhead with synchronized timeline/ruler scrolling; clip-edge drag trimming/extension; separate preview-canvas zoom/pan and selected-object transforms. The playhead stays thin and is not a drag target. Clarify track-versus-clip terminology and keep playback/decoding, keyframe engine, and effect graph in their later phases.
- **2026-12-30:** User-requested visual refinement: remove the enclosing card frames and side margins around the preview and timeline sections so both stretch to the left and right screen edges; retain only necessary internal padding for controls and content.
- **2026-12-30:** Phase 3 follow-up: narrow the track-name gutter to 64px, add a direct preview rotation handle that updates the shared transform model, and make the bottom toolbar selection-aware with an audio-specific action. Add widget tests for edge-to-edge sizing, rotation persistence, and toolbar context switching; CI and physical-device validation remain pending.
- **2026-12-30:** Phase 3 implementation pass adds centered synchronized timeline scrolling, clip-edge trim/extend, preview viewport zoom/pan, selected-object transform interactions, editable text persistence, and top app-bar overflow actions. Automated and real-device verification remain open.

## Cross-phase issue — keyboard responsiveness

**Status: initial code change committed; CI and real-device verification pending.**

- Added a reusable stateful project-name dialog in lib/widgets/project_name_dialog.dart.
- Replaced implicit autofocus in Home Screen Create Project and Editor New Composition with an explicitly owned FocusNode requested after the dialog's first frame.
- Added a widget assertion that the project-name field is focused after the dialog opens.
- This change is intended to make focus timing deterministic; it does not prove Android IME startup latency is fixed. Verify first-open and subsequent-open keyboard latency and dialog positioning on a physical Android device.
- Latest known CI run for this change: [workflow #51](https://github.com/whyuu19/Flutter-Frame/actions/runs/52587059110). Its final result was not yet confirmed at the time of this documentation update.

- **2026-12-30:** CI #148 (`52695228152`) passed formatting and static analysis but failed 1/48 widget tests. The test's drag center was outside the actual hit-test bounds because a negative `Positioned` offset only painted overflow beyond the selected-object Stack; the visible Listener therefore did not receive the gesture. The correction adds symmetric 16px padding around the object (preserving its visual center), positions a 32px hit area over the lower-right corner inside the Stack bounds, changes the misleading move icon to `open_in_full_rounded`, and asserts x/y remain unchanged during scale/rotate. Full CI and Android device verification are pending.

- **2026-12-30:** CI #149 passed formatting and analysis but again failed the Transform-handle regression at the second drag. The warning showed that enlarging the selected object moved the corner hit target outside the Preview clip region; the subsequent shrink gesture could not hit the Listener. The follow-up moves the 32px target 12px inward from the object's lower-right corner so it remains reachable after modest enlargement, while preserving the 16px symmetric Stack layout gutter. It also classifies near-horizontal movement as Rotate before radial-direction comparison, so a clearly horizontal gesture remains rotation even for a wide object. Full CI validation pending.

- **2026-12-30:** CI #150 exposed two remaining regression issues: an old Preview geometry assertion expected the visible glyph center to sit outside the object, and the smaller hit target could still be clipped at the Preview edge after scaling. The latest correction separates visuals from interaction: a 56×56 invisible Listener is centered 24px inside the object's lower-right corner, while its 14px glyph is translated 24px outward to remain visually centered on the corner. Symmetric 40px Stack padding keeps the entire target inside layout bounds. Widget assertions explicitly verify the glyph-to-corner alignment and the hit-target center inside the object; the unified transform test is updated to the latest scale/rotate-only handle behavior. Full CI and device acceptance remain pending.


## Latest Phase 3 Preview Transform correction

- **2026-12-30:** Reworked the Preview corner Transform handle after device feedback: one-finger drag now computes uniform scale from pointer radius and rotation from normalized angular delta around the selected object's fixed screen-space center. Scale and rotation update together; the old horizontal-versus-diagonal mode guess is removed. The 56px hit target is centered on the same point as the 36px circular visual with 22px icon, so the entire visible control is inside the hit region. Both are offset 4px beyond the object's lower-right corner. Widget coverage now checks radial resize, inward shrink, orbit rotation, combined scale/rotation, unchanged object position, and visible handle sizing. CI/device validation pending.

- **2026-12-30:** CI #152 passed the new radial/angular Transform behavior and its dedicated resize/shrink/orbit/combined-gesture tests; its sole failure was a stale Preview geometry assertion expecting the old sub-16px glyph and old tooltip. Restored the intended separation: 56px hit region centered 24px inside the object's lower-right corner, with the 36px visible control translated outward 24px so its center aligns exactly with the object's corner. Updated the geometry test to assert the new 36px visual and current tooltip. Gesture math is unchanged. CI and device validation pending.

- **2026-12-30:** Refined the Transform handle's reach after device feedback: the 56×56 Listener is now centered on the 36×36 visible control instead of 24px inward, guaranteeing the complete visible icon surface is within its hit region. The shared center is offset 4px beyond the object's lower-right corner to move the icon slightly outward. Added geometry assertions that both visual corners remain within the hit region and both centers match. Radial/angular gesture math is unchanged. CI and device validation pending.


- **2026-12-30:** Phase 4.1 Android device acceptance reported by the user: all 23 checks passed with no written issue notes. Closed the 4.1 acceptance gate and began Phase 4.2a. Added a generated-host Kotlin bridge and Dart FrameProvider using bounded `MediaMetadataRetriever` extraction; timestamps are explicitly marked approximate. MediaCodec/MediaExtractor PTS-exact decoding, real-device extraction validation, and Preview integration remain outstanding.


- **2026-12-30 — Phase 4.2a device report:** CI #161 passed all steps. The user's first device checklist reported 19/21 marked passed. Portrait/landscape coverage is still untested and does not require a composition mode picker; use separate source clips. The visual frame-position check is deferred because decoded provider output is not shown in the filename-only Preview before Phase 4.3 or a dedicated diagnostic harness. These are classified as untested/deferred rather than confirmed code failures.


- **2026-12-30 — Phase 4.2b accepted:** user-reported device validation 19/20 with no bug notes; CI was confirmed green by the user. VFR coverage remains an optional pending check.
- **2026-12-30 — Phase 4.3 started:** connected MediaCodec frame requests to editor Preview for seek/scrub, added decoded video and still-image layer presentation, stale-result rejection, and explicit frame-resource disposal. Continuous playback remains deferred.


- **2026-12-30 — Phase 4.5 Xiaomi 12 regression acceptance:** the user marked all **33/33 checklist items passed, 0 failed, 0 untested** after in-depth testing. The six groups covered startup/integration, Timeline/Preview, editor interactions, app lifecycle, device stability, and confirmation that production Editor Play remains locked. This accepts the baseline editor/device regression only; the persistent MediaCodec session API was not exercised through a diagnostic harness, sustained frame cadence/FPS was not measured, and continuous playback remains unaccepted. Keep Editor Play disabled.
- **2026-12-30 — Phase 3 targeted repair checkpoint reopened:** the user reported Preview empty-state/selection issues, vertical track reordering no longer being usable alongside horizontal timeline gestures, and requested Delete Track. Scope is limited to these fixes, explicit track-only selection, and preservation of the prior Phase 3 work. Hold the Phase 4 persistent-session diagnostic harness until CI and Xiaomi 12 regression pass.
- **2026-12-30 — Phase 4.4 regression acceptance:** the user reported all 22 device regression checks passed. Scope was startup/integration, Timeline/Preview, editor interaction, app lifecycle, and confirmation that Play remains disabled; this does not close continuous playback acceptance.
- **2026-12-30 — Bounded decode queue first slice:** serialized Android frame-provider calls behind one active decode and eight pending slots in the Preview controller, added per-clip coalescing/cancellation and visible-frame priority, and added an LRU retained-frame budget plus resident/peak-byte and eviction metrics. Automated queue and controller tests were added. Persistent MediaCodec playback, measured directional prefetch, sustained frame presentation, and target-device playback acceptance remain outstanding.
- **2026-12-30 — Phase 4.4 bounded decode queue/cache device acceptance:** the user reported **29/29 checks passed, 0 failed, 0 untested** across startup/integration, decode queue behavior, retained-frame memory/cache cleanup, lifecycle/cancellation, editor regression (Split/Delete/Undo/Redo/timeline zoom/audio-video Preview sync), and locked Play-state. This accepts the bounded queue + LRU cache first slice on the target device. It does not prove continuous playback; Play remains locked until a persistent decoder session and sustained frame presentation pass separate acceptance.
- **2026-12-30 — Persistent MediaCodec session backend, first slice:** added `MediaCodecPlaybackSession`, which keeps one `MediaExtractor`/`MediaCodec` pair alive across sequential frame pulls. The Android bridge now exposes start/next-frame/seek/close operations, permits at most two live playback sessions, rejects overlapping next-frame pulls for one session, uses the existing bounded native worker queue, and supports cancellation and deterministic cleanup. The first output after open/seek skips decoded frames earlier than the requested PTS. Dart `AndroidFrameProvider` exposes the matching API; contract tests cover sequential pulls without restarting the session, seek, cancellation, close, and provider disposal. **This is a backend bring-up only:** frames still travel as JPEG over MethodChannel, the API is not yet connected to `PlaybackFrameDriver`/`PreviewFrameController`, sustained FPS has not been measured, and Editor Play remains locked.


## Phase 3 — Direct Preview object interaction (2026-12-30)

- [ ] Tap an active visible media/text/shape object in Preview to select it directly.
- [ ] Move the selected object with one finger; resize and rotate it with two fingers.
- [ ] Keep the transform marker compact without shrinking its touch target.
- [ ] Verify object selection and gestures on the Xiaomi 12 before acceptance.




## Phase 3 — Category-focused timeline architecture (2026-12-30)

- [ ] Default overview orders tracks as primary video, Overlay, Audio, Text, Effects, Captions and Filter.
- [ ] The bottom main toolbar navigates the same categories and changes to the category's subtoolbar when one is selected.
- [ ] Selecting a non-video category focuses its complete track collection while keeping the primary video row pinned above it for timing context.
- [ ] Selecting the primary video clip keeps the full composition overview visible and shows video-clip-specific tools.
- [ ] Selecting an overlay/audio/text/effect/caption/filter clip focuses only the primary video row plus that category's complete track collection and shows the matching clip tools.
- [ ] The left track-gutter icons are category navigation controls, not duplicate drag grips.
- [ ] Long-press horizontal movement changes clip time; long-press vertical movement moves a clip only to a compatible lane of the same category. It must never transfer a clip across categories.
- [ ] Empty categories display a clear empty state while preserving the primary video row and the category subtoolbar.
- [ ] Verify category navigation, track grouping, clip selection, Split/Delete/Undo/Redo, horizontal clip movement and trimming on Xiaomi 12 before accepting Phase 3.


## Phase 3 — Timeline drag correction (2026-12-31)

- [ ] Verify horizontal clip movement follows the pointer with no clip-to-playhead, ruler-tick, or neighbouring-clip magnet.
- [ ] Verify Timeline scrubbing follows the requested scroll position with no playhead-to-clip-edge magnet, including when stopping inside the former 6px snap radius.
- [ ] Verify horizontal clip dragging from any point inside non-Main-Video category clips; confirm global pointer tracking survives row rebuilds and category focus changes.
- [ ] Confirm same-lane overlap prevention and project-duration boundaries still behave intentionally, without adding visual drag guides.
- [ ] Run widget tests, CI, and Xiaomi 12 regression before accepting the repair checkpoint.

## Phase 3 — Main-video-first Timeline, compact lanes and non-magnetic Timeline interaction (2026-12-31)

- [ ] Timeline overview places the dedicated Main Video row at the **top**; focused category views keep it at the top for timing context.
- [ ] A visible divider separates the Main Video row from all category lanes.
- [ ] Main Video row height is **47px**, a 40% reduction from 78px; category lane height remains 33px.
- [ ] Every category lane supports horizontal long-press clip movement from any point inside the clip and vertical long-press movement to a compatible lane in the same category; mixed media kinds in Overlay must not block compatible lane targets. Pointer tracking remains stable across row rebuilds/reparenting and axis-lock slop is 2px.
- [ ] Same-lane clips never overlap after horizontal movement, start/end trimming, insertion, or lane reparenting. Adjacent edges may touch exactly.
- [ ] Horizontal clip drag follows the pointer with no snapping to ruler ticks, the playhead, or neighbouring clip edges; keep project-duration and same-lane overlap validation.
- [ ] Timeline scrubbing follows the requested scroll offset with no playhead-to-clip-edge snapping; no transient Timeline alignment guide is displayed.
- [ ] Ruler baseline and tick marks are pure white and 0.5px hairlines; major/minor tick positions and frame/time calculations remain unchanged.
- [ ] Preview object translation magnetically snaps its horizontal/vertical centre to the canvas centre within a 10px screen-space tolerance; show matching centre guides and a CENTER marker only when both axes align.
- [ ] Preview composition remains separate from Timeline row order: paint Main Video first, then overlay media, adjustments, effects/shapes and text, so Main Video remains the bottom/background visual layer.
- [ ] Adding Text, Captions, Effects, Filters, Audio, Overlay or media reuses the first lane with a free time interval; only clips that overlap require another lane.
- [ ] Reparenting between lines preserves clip transform and source/time metadata. Main Video remains on its dedicated, non-reparentable row.
- [ ] Still-image clips can extend beyond nominal asset duration; source-timed video/audio remain constrained by their source duration.
- [ ] Main-video transitions are separate persisted objects between adjacent main-video clips, displayed as tokens and distinguished from clip animations.
- [ ] Preserve keyframe placement and ruler major/minor tick calculations; reduce lane height without changing either.
- [ ] Verify row order, 47px/33px heights, divider, all-lane drag, overlap prevention, free horizontal clip movement and free scrubbing, separate Preview centre alignment, image stretching, transitions, undo/redo and Xiaomi 12 layout before Phase 3 acceptance.

- **2026-12-31 — User correction:** Main Video is topmost in the Timeline but remains the bottom layer in Preview. Category lanes are 33px; Main Video is 47px, with a divider separating the two regions. Same-lane move/trim/add are overlap-safe. Timeline magnet behavior is disabled entirely; Preview centre alignment remains a separate behavior. This supersedes earlier wording that placed Main Video at the bottom of the Timeline.

- **2026-12-31 — User correction: remove all Timeline magnets:** neither clip movement nor Timeline scrubbing should snap to clip edges, ruler ticks, the playhead, or neighbouring clips. The playhead follows the scroll position exactly. Keep overlap/duration safety checks and do not show Timeline alignment guides. This supersedes the earlier playhead-edge magnet refinement; Preview centre alignment remains separate.

### Persistent-session diagnostic — Xiaomi 12 acceptance (2026-12-31)

**User-reported: 22/22 passed, 0 failed, 0 untested.** The checks covered:
- Opening the diagnostics panel, selecting a video, starting a session, receiving the first and sequential frames, and confirming increasing PTS.
- Seeking +1 second in-session, checking resulting PTS, stopping, and restarting.
- EOS, cancellation, background/foreground transitions, panel close, and repeated open/close lifecycle.
- Observed frame-arrival FPS, pull latency, PTS delta, CPU/RAM, device temperature, and visible frame changes.

This accepts the persistent-session diagnostic harness and the exercised decoder/session lifecycle on the user's Xiaomi 12. The reported FPS is still frame-arrival FPS, not confirmed screen-presented FPS. This test does not measure integrated Preview frame lateness/drop behavior or prove sustained production playback. Keep Editor Play disabled while Phase 4 continues; Phase 3 remains open.



### Phase 4.7 — integrated playback Xiaomi 12 acceptance (2026-12-31)

**User-reported: 41/41 passed, 0 failed, 0 skipped.** All six groups passed: (A) panel opening, single-clip selection, persistent playback start, sequential Preview frames and playhead progression; (B) increasing PTS, PTS delta, order, late-frame handling and bounded buffering; (C) same-session +1 second seek, resume, stop/restart and stop-during-seek safety; (D) pull/publish FPS, pull latency, presentation lateness, frame drops, PTS gaps and sustained visual stability; (E) EOS, decoder errors, cancellation, session release, lifecycle and editor disposal; and (F) Xiaomi 12 CPU/RAM/temperature observation, memory stability, no freeze/crash and stable visible motion.

**Accepted:** the Phase 4.7 integrated persistent decoder → scheduler → Preview path for the tested single-active-video scenario on Xiaomi 12. The reported checklist confirms measurement paths and user-observed behavior; no numeric FPS, latency, CPU, RAM or temperature values were supplied, so none are inferred here. Preview publish FPS is not physical panel scanout FPS.

**Phase 4 closeout:** Phase 4 is complete for the agreed single-active-video Xiaomi 12 gate (41/41), with CI #381 passing tests and Debug/Profile APK builds. Optional VFR coverage, directional prefetch, and multi-video overlap remain visible deferred follow-ups. The user intentionally cancelled later documentation-sync runs #382–#384 to conserve usage; these are not failures. Phase 3 remains open by user direction. Phase 5 implementation is complete for the agreed animation/effect/keyframe scope; CI and Xiaomi 12 acceptance remain pending.


- 2026-12-31 — Phase 4 complete; Phase 5 begins in one commit: user confirmed CI/build closeout. Xiaomi 12 integrated playback acceptance is 41/41; CI #381 succeeded, including tests and Debug/Profile APK build steps. Documentation-sync runs #382–#384 were intentionally cancelled by the user to conserve usage and are not failures. Phase 4 is complete at the agreed single-active-video boundary; optional VFR coverage, directional prefetch, and multi-video overlap remain deferred. Phase 5 initial domain foundation (typed clip-local animation, scalar interpolation, effect graph DAG, schema v4 and tests) is committed as one changeset with CI skipped intentionally. Phase 3 remains open.


## Phase 7 — Audio and Export Pipeline
**Status: ACTIVE — initial deterministic foundations implemented; production Android media integration and device acceptance remain open.**

The subphase plan, implementation inventory, non-goals, engineering constraints, and acceptance gates are tracked in [docs/PHASE7_AUDIO_EXPORT_DESIGN.md](PHASE7_AUDIO_EXPORT_DESIGN.md).

Initial one-commit implementation: validated export profiles; rational frame timestamp/duration clock; clip-local audio gain/mute/fade evaluation; bounded interleaved PCM mixer with deterministic summing and peak clamping; export plan and cancellation contracts; automated regression tests.

Not yet implemented: persisted audio settings/project migration, Android audio decoding/resampling, Preview audio synchronization, native scene/effect rendering integration, MediaCodec/AAC encoding, MP4 muxing, export UI, output validation, and real-device acceptance. Physical-device testing is deferred to P7.9; CI/unit/build verification remains required during implementation.

- **2026-12-31 — Phase 7 CI correction:** CI run #390 failed only in two new Phase 7 tests: fade-out gain at the first frame of the fade window, and exact equality against Float32 PCM output. Corrected the fade envelope and changed PCM assertions to tolerance-based checks. Android export/device acceptance remains pending.

## 2026-12-31 — Phase 3 first implementation slice

- Added project schema v5 with persisted visualStackOrder, backward-readable migration from prior project schemas, deterministic Main-Video-first defaults, and composition evaluation ordered by the independent Visual Stack.
- Added Bring to Front, Send to Back, Move Forward and Move Backward. Reordering changes visual clip IDs only; Group Lane membership, track order, timing, source references and audio placement stay unchanged.
- Added independent persisted track/clip visibility and lock state. Hidden tracks/clips are excluded from active composition evaluation; locked edit operations are rejected where supported.
- Added Timeline Snap On/Off and zoom-aware playhead-edge attraction for horizontal clip movement only. Playhead scrubbing, ruler ticks and neighbouring clip edges are not snap targets.
- Added domain regression tests for stack persistence/compositing, audio exclusion, lock/visibility independence and snap threshold math.
- Phase 3 remains OPEN. Bundle Manager, wider Inspector workflows, multi-selection, Copy/Paste Attributes, presets/favorites/recents, full integration tests, CI and Xiaomi 12 device checks remain pending.


- **2026-12-31 — Phase 3 CI repair:** Run #394 reached Analyze and stopped on four redundant non-null assertions in Layer Panel. The repair removes those warnings and adds stack-order integrity handling/tests for split and delete. Follow-up Phase 3 scope remains blocked pending green CI and device regression.


## 2026-12-31 — Home Screen and contextual Inspector implementation slice

- Home Screen workspace summary counts are derived from saved projects, tracks, and clips; search matches project names and canvas dimensions; project cards show resolution, FPS, track count, and clip count.
- Project schema v6 adds backward-compatible text typography defaults and persists font family, size, weight, color, alignment, letter spacing, and italic state.
- Text Preview renders the same style values exposed by the text Inspector.
- Video/image/shape Inspector exposes opacity changes; audio Inspector exposes persisted track mute state and clearly records that audible output routing still belongs to the production audio pipeline.
- CI and Xiaomi 12 regression are required before accepting this slice. Phase 3 remains OPEN; Bundle Manager, multi-selection, Copy/Paste Attributes, favorites/recents, and the remaining expanded track tool matrix remain open.
- **Direction correction:** Timeline magnets are disabled entirely. No clip movement snaps to Playhead, ruler ticks, or neighbouring clips; scrubbing remains exact. Preview centre alignment is independent. This supersedes the earlier soft-magnet proposal.


- **2026-12-31 — CI #396 analyzer repair:** the Home Screen metric label used an unavailable `Colors.white45` constant. Replaced it with supported `Colors.white54`; no behavior or layout changed. The feature slice remains pending a fresh full CI run and Xiaomi 12 regression.

- **2026-12-31 — CI #397 widget-test repair:** adding searchable Home Screen fields moved the empty-state widget below the initial ListView viewport and introduced a second TextField. Updated the empty-state test to scroll into view and the create-project test to target the dialog's last TextField; added regression coverage for name/canvas-size search. No test assertions were weakened.


## Phase 3 consolidated workspace tools — 2026-12-31

Implemented in one changeset: a local declarative Content Bundle Manager for seven bundle families, JSON manifest preview/import, schema/dependency validation, bounded app-private offline install/uninstall, clip multi-selection with batch duplicate/delete, compatible style-only Copy/Paste Attributes, stable Favorites/Recent clip presets, persisted Shape geometry/fill/stroke styling, and Preview-applied blur/brightness/opacity effects. Attribute transfer deliberately preserves clip identity, timing, source offsets and text content. Bundle packages reject executable scripts, plugins and native payloads. The Home Screen search test now scrolls lazy content into view before asserting results. CI and Xiaomi 12 device acceptance remain required before Phase 3 closeout.


- **2026-12-31 — Phase 5 keyframes activated; contextual toolbars and preset previews corrected (one commit):** connected the Timeline playhead diamond and Inspector controls to clip-local transform key creation, update, removal, deterministic interpolation, and Preview transform evaluation. Added local effect/filter/font previews; adjustment-layer graphs now apply to the composited visual Preview; Shape, Effects, and Filter categories are distinct. Replaced misleading duplicate toolbar labels with actions connected to the matching operation and removed unfinished placeholders from the contextual toolbars. No new downloaded visual/font assets were added; provenance and Apache 2.0 licensing for the existing Material Icons upstream are recorded in THIRD_PARTY_NOTICES.md. Phase 5 implementation is complete for this scope, pending CI and physical Xiaomi 12 acceptance. Phase 3 remains OPEN.


- **2026-12-31 — Editor playback/UI rollout:** enabled the normal Editor Play control and connected it to the persistent Android MediaCodec playback controller. A single active video clip is played through its persistent sequential decoder session; the coordinator advances at clip boundaries, uses the monotonic frame driver for timeline gaps and generated-only projects, and falls back to random-access Preview decoding after a persistent-session error. The Clip Inspector is now a floating overlay above the fixed subtoolbar rather than a modal sheet that blocks it. The UI is Indonesian-first, the new-project default is portrait Full HD (1080×1920), and blank names become “Proyek Tanpa Nama”. This source update was committed without running tests as explicitly requested; CI/device verification remains outstanding for this rollout. Audio playback/mixing remains Phase 7, and simultaneous overlapping video streams remain deferred. Phase 3 remains OPEN.


- **2026-12-31 — Play/Preview starvation and frame-cost correction:** late but monotonic decoder frames are no longer discarded solely for missing a one-frame deadline, preventing the Preview from remaining frozen when decoder throughput is below project FPS. Continuous playback now uses a lighter 720×1280 / JPEG quality 82 frame profile; seek/scrub output settings remain unchanged. Native YUV frames are sampled into the bounded output buffer before JPEG encoding. Automated tests cover late-frame publication and playback profile arguments. Xiaomi 12 runtime verification remains outstanding; Phase 3 remains OPEN.


## Phase 6 — HardwareBuffer decoder foundation (2026-12-31)

**Status: decoder-side source foundation added; production Preview integration remains OPEN.**

- Persistent MediaCodec output to a GPU-sampled ImageReader surface on Android 10+.
- Explicit decoded-frame ownership with PTS, crop, dimensions, and rotation metadata.
- Not yet connected to AndroidFrameBridge, NativeRendererHost, JNI import, or production Preview.
- Existing JPEG seek/scrub and Editor Play remain unchanged; no playback performance improvement is claimed.
- Next: serialized decoder/native ownership, JNI import and render-fence lifetime, textured GLES scene composition, Flutter texture handoff, lifecycle generations, and JPEG fallback.

Detailed contract: docs/PHASE6_HARDWARE_BUFFER_PIPELINE.md.
