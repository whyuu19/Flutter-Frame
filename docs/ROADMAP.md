# Flutter-Frame Development Roadmap

> Status: Phase 1 target-device persistence and Phase 2's user-reported 7/7 device checklist are confirmed passed. Phase 3 is **passed for the current checkpoint, not final/permanently closed**; it may be reopened for regression fixes or additional acceptance. CI #154 passed formatting, analysis, tests, and Debug/Profile APK builds. Phase 4 playback/frame scheduling is active at architecture/audit kickoff; no real playback implementation is claimed yet.
> Last updated: 2026-12-30

## Overall phase tracker

There are **9 phases in total: Phase 0–Phase 8**. Completion is based on demonstrated exit criteria, not merely the presence of starter code.

| Phase | Name | Status |
|---|---|---|
| 0 | Repository and build baseline | **Complete** |
| 1 | Project model and timebase | **Implementation complete; target-device restart acceptance passed** |
| 2 | Media library and import | **User-reported device checklist 7/7 passed; CI closeout separate** |
| 3 | Editing workspace | **Initial implementation in progress; refinement active** |
| 4 | Playback and frame scheduling | **Not started** |
| 5 | Animation and effect graph | **Not started** |
| 6 | Native renderer and GPU resource management | **Not started** |
| 7 | Audio and export pipeline | **Not started** |
| 8 | Stabilization and performance | **Not started** |

Execution order: Phase 2's user-reported device checklist is 7/7 passed, including force-stop/relaunch persistence. Phase 3 refinement is active. CI #148 passed format and analysis but failed the Transform-handle widget test because the negative-positioned handle was visually painted outside the parent's hit-test bounds; the correction expands the local Stack hit area and updates the icon and no-translation regression assertions. CI #149 confirmed the initial hit-box correction still let the handle move beyond the Preview clip after scaling, so the second drag could not hit it. The follow-up insets the 32px target 12px toward the object interior and gives near-horizontal drags explicit Rotate priority. The newest revision still requires full format/analyze/test/Debug/Profile validation and Android device acceptance. Phase 3 is accepted for the current checkpoint and Phase 4 may begin; keep Phase 3 reopenable for later regressions and acceptance findings. Progress through Phases 4–8 in order.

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

This direction does not change phase status or execution order. Phase 2 remains the active priority; existing Phase 3 work and backlog remain preserved. Later phases must wait for their documented dependencies and exit criteria.

- **2026-12-30:** Profile APK device performance check passed 8/8: startup, page navigation, entering Editor, opening Media Library, scrolling media, multi-select, adding media to timeline, and button/animation response. User reported the Profile APK was much smoother than the previous APK. Build mode is therefore a strong contributing factor to perceived lag, but this does not establish that every bottleneck is resolved. Profile mode is diagnostic; Release-mode benchmarking remains separate.

## Phase 4 source/design note
The detailed initial architecture, request lifecycle, scheduler invariants, decoding boundary, metrics, and test matrix are tracked in [docs/PHASE4_PLAYBACK_DESIGN.md](PHASE4_PLAYBACK_DESIGN.md). Keep that design synchronized with implementation decisions.

## Strict phase-by-phase execution gate

Work must proceed in numerical phase order. Do not implement later-phase features while the active phase remains incomplete. Requests or ideas for later phases are recorded as backlog and deferred unless the active phase explicitly depends on them.

A phase may advance only after:
1. Its scope and dependencies have been reviewed.
2. Existing code has been audited and implemented/partial/mock/missing states distinguished.
3. Its required implementation and regression fixes are complete.
4. Formatting, analysis, automated tests, and Android build checks pass.
5. All required real-device acceptance criteria are demonstrated.
6. README and this roadmap record the evidence and remaining limitations.

CI green is necessary where specified, but is not a substitute for device acceptance. Phase 2's user-reported device checklist has passed 7/7, including persistence across an explicit Android force-stop/relaunch as subsequently confirmed by the user. Phase 1's target-device process-restart acceptance is also confirmed passed. Confirm CI before Phase 3 refinement starts. Phase 3 has been accepted for the current checkpoint and Phase 4 kickoff is authorized. Phase 3 remains reopenable if later work reveals regressions; record any reopening and its evidence rather than treating this checkpoint as final. Apply the same gate to each subsequent phase. Preserve existing work and backlog.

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
**Status: IMPLEMENTATION COMPLETE; target-device acceptance pending.**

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
**Status: IMPLEMENTATION PRESENT; USER-REPORTED DEVICE CHECKLIST PASSED 7/7, INCLUDING CONFIRMED FORCE-STOP/RELAUNCH PERSISTENCE. Formal closeout remains gated on a green CI build. Phase 3 refinement remains paused.**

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

### User-requested Phase 3 refinement backlog — active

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

## Phase 4 — Playback and frame scheduling
**Status: ACTIVE — ARCHITECTURE/AUDIT KICKOFF.** Phase 3 is passed for the current checkpoint, not final; it remains reopenable if later playback integration exposes an editing regression.

### Initial source audit (2026-12-30)
- **Present foundation:** `FrameTime` converts between integer project frames and `Duration` using the project's rational frame rate; `AssetReference` stores imported media URI, kind, duration, metadata, and thumbnail reference; clips store `sourceInFrame` and timeline frame positions.
- **Missing:** no dedicated playback service, frame-request type, scheduler, decoder/frame-provider abstraction, cancellation token/generation guard, prefetch queue, playback metrics, or playback-specific tests were found in the current repository tree.
- **Current UI state:** the transport Play action is disabled and its tooltip says `Playback not implemented`; the editor playhead is currently moved by timeline navigation/scrubbing only.
- **Constraint:** do not mistake timeline movement, thumbnail display, or a fake frame provider in tests for real decoded playback. Keep the first scheduler testable with fake providers, then separately integrate and verify Android media decoding and actual Preview presentation.

### Required architecture
1. **Canonical time:** request frames by integer project frame and rational project frame rate; define explicit mapping from timeline frame to clip-local/source frame, including source-in offsets and clip boundaries.
2. **Frame request:** immutable request identity containing project/session generation, target frame, request sequence, and preview quality/size policy. A completed result may be presented only if it still matches the active playback generation and latest relevant request.
3. **Playback lifecycle:** explicit stopped/paused/playing/seeking states; start, pause, seek, stop, project-switch, app-background, and dispose transitions must be deterministic and idempotent.
4. **Cancellation and stale-result rejection:** cancel obsolete pending work where possible; always reject late results after seek, pause/stop, project replacement, or disposal. Never let an older decode overwrite a newer playhead frame.
5. **Scheduling:** derive frame deadlines from the rational frame rate and a monotonic clock; avoid `Timer.periodic` drift as the source of truth. Bound in-flight work and queue length. Prioritize the requested playhead frame over prefetch.
6. **Decoding boundary:** define a replaceable asynchronous frame-provider/decoder contract. Platform decoding must not run synchronously in widgets or block the UI isolate. Do not lock into a native renderer/GPU backend in Phase 4; Phase 6 owns that subsystem.
7. **Bounded prefetch:** prefetch only a small configurable window around playback direction; cancel/reprioritize it on seek/direction change and enforce explicit frame-count/byte budgets. Do not copy AbsentMotion's recorded cache constants without Flutter-Frame device measurements.
8. **Metrics:** expose requested/presented/dropped/stale/cancelled frame counts, decode/scheduling latency, queue depth, prefetch hits/misses, and estimated resident frame bytes. Metrics must be observable in tests and bounded in memory.
9. **Preview integration:** transport Play/Pause and playhead state must be driven by the playback controller, while timeline scrubbing issues seek requests. Preserve Phase 3 gestures and editing operations; add regression tests around them.

### Phase 4 implementation order
- **4.1 — Contracts and deterministic scheduler:** frame request/result types, clock abstraction, playback state machine, generation-based cancellation/stale rejection, bounded request queue, fake provider, and unit tests.
- **4.2 — Real Android frame provider:** inspect media-decoding options and implement a replaceable Android-compatible decoder with explicit ownership/disposal; prove one imported video can return the requested frames.
- **4.3 — Preview playback integration:** connect Play/Pause/seek to the scheduler and Preview, preserve project frame accuracy, and reject late frames after rapid scrubbing or source changes.
- **4.4 — Prefetch and observability:** bounded directional prefetch, memory accounting, latency/drop metrics, and lifecycle cleanup under pause/background/project switch.
- **4.5 — Device acceptance:** test imported video playback, pause/resume, seek/scrub, rapid seek cancellation, end-of-clip/composition behavior, background/foreground, project switch, and resource release on the target Android device.

### Phase 4 exit criteria
- [ ] Deterministic integer-frame scheduling validated against rational frame rates (including non-integer rates such as 30000/1001).
- [ ] State-machine tests cover play, pause, stop, seek, end-of-composition, and idempotent disposal.
- [ ] Out-of-order asynchronous decode completions cannot display stale frames.
- [ ] Queue and prefetch are bounded; cancellation and prioritization are tested.
- [ ] Real imported video frames decode and display in Preview on Android; tests use a real media fixture where practical.
- [ ] UI remains responsive during decode/playback; expensive work is off the UI thread.
- [ ] Metrics report frame latency, dropped/stale frames, queue depth, and memory estimates.
- [ ] Format, static analysis, automated tests, Debug/Profile APK builds pass.
- [ ] Physical-device acceptance covers playback lifecycle, seeking, rapid scrubbing, background/foreground, project switching, and resource cleanup.
- [ ] README and roadmap record verified evidence and limitations.

Phase 4 does **not** implement keyframe interpolation/effect-graph evaluation (Phase 5), a custom native/GPU renderer (Phase 6), audio mixing/export (Phase 7), or final performance certification (Phase 8).

## Phase 5 — Animation and effect graph
Add keyframes, hold/linear/cubic Bezier interpolation, typed effect nodes, dependency ordering, cycle detection, dirty propagation, safe cache keys, and separate preview/export quality.

## Phase 6 — Native renderer and GPU resource management
Prototype Dart/Flutter-to-native boundary, evaluate backend choices, define texture/buffer/surface lifetimes, bounded caches, eviction, memory-pressure/context-loss recovery, CPU reference path, and device benchmarks.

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
