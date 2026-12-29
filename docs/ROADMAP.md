# Flutter-Frame Development Roadmap

> Status: Phase 1 implementation complete; Phase 2 media import is being implemented; Phase 3 editing workspace remains in progress.
> Last updated: 2026-12-30

## Overall phase tracker

There are **9 phases in total: Phase 0–Phase 8**. Completion is based on demonstrated exit criteria, not merely the presence of starter code.

| Phase | Name | Status |
|---|---|---|
| 0 | Repository and build baseline | **Complete** |
| 1 | Project model and timebase | **Implementation complete; device acceptance pending** |
| 2 | Media library and import | **Active priority; not complete** |
| 3 | Editing workspace | **Initial implementation in progress; refinement paused behind Phase 2** |
| 4 | Playback and frame scheduling | **Not started** |
| 5 | Animation and effect graph | **Not started** |
| 6 | Native renderer and GPU resource management | **Not started** |
| 7 | Audio and export pipeline | **Not started** |
| 8 | Stabilization and performance | **Not started** |

Execution order: complete Phase 2 exit criteria, resume Phase 3 refinement, then progress through Phases 4–8. Existing Phase 3 work and the user-requested UX backlog must be preserved while Phase 2 is completed.

## Product north star
- **Workspace/UX:** CapCut-inspired mobile editing workflow.
- **Engine:** independently implemented AbsentMotion-inspired architecture: deterministic frame scheduling, scene evaluation, effect dependency graph, GPU resource lifecycle, caching, and separate preview/export policies.
- **Target:** reliable Android-first editor, built incrementally and benchmarked on real devices.
- **Boundary:** learn general architectural patterns; do not copy proprietary source, assets, or branding.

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
**Status: ACTIVE PRIORITY — implementation and device verification in progress. Phase 3 expansion is paused until this phase meets its exit criteria.**

Scope:
- Android system document picker for video, image, and audio, supporting multiple selections in one picker session.
- Copy imports into app-private per-project media storage so selected files do not depend on temporary picker/cache locations.
- Extract available metadata: duration, dimensions, file size, MIME type, frame rate, audio sample rate/channels, and codec where supported.
- Generate/persist video thumbnails and preserve available image/audio artwork.
- Store asset references in the shared project model and show an in-editor Media Library.
- Place selected imported assets onto the timeline with correct asset IDs, source durations, and automatic composition-length extension.
- Graceful fallback when a codec lacks metadata/thumbnail support, and visible missing-file handling.
- No broad shared-storage permission is added; selection is user-mediated through the OS document picker.

Exit criteria:
- CI format/analyze/tests pass and Android debug APK builds.
- Automated tests cover asset serialization/schema migration, library insertion, timeline placement, and composition extension.
- Manual Android device acceptance: import at least one video, image, and audio file; close/reopen the project; verify the assets still appear and can be placed onto the timeline.
- Confirm the imported media is copied into app-private storage and remains available after app process restart.

## Phase 3 — CapCut-inspired editing workspace
**Status: IN PROGRESS — first model-driven editing slice.**

Implemented foundation:
- Shared model-driven timeline for clip selection/move/split/trim/delete.
- Add/rename/reorder tracks, inspector, undo/redo, and autosave.
- Toolbar zoom and continuous two-finger pinch zoom.
- Track reorder updates the shared project order and layer evaluation.

User-requested UX backlog — preserve this list for the next Phase 3 refinement pass:
1. Make ruler labels and major/minor tick marks follow the same zoom/time scale as the timeline; the labels must change spacing with zoom.
2. Allow vertical track reorder by long-pressing and dragging the track row itself; remove the dedicated side drag handle.
3. Reduce/collapse the track-name gutter so it does not consume timeline width.
4. Move keyframe controls beside the playhead rather than keeping a permanent bottom-toolbar item.
5. Add a short haptic confirmation at the beginning of clip/track dragging.
6. Replace the generic/basic toolbar with contextual tools that actually operate on the selected item.
7. Implement real text editing: text content model, editor controls, and preview rendering; do not merely create an empty text track.

Still pending:
- Real media-backed clips and thumbnails (Phase 2 dependency), moving clips between tracks, waveforms, snapping, richer transform controls, and device workflow verification.
- Actual video preview/playback, effects, keyframe interpolation, and export remain unimplemented.

All timeline edits must continue to mutate the shared project model. Placeholder starter clips remain editing fixtures only, not imported media.

## Phase 4 — Playback and frame scheduling
Define frame requests, lifecycle, cancellation, stale-frame rejection, decoding, bounded prefetch, and frame/memory metrics. Keep expensive work off the UI thread.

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

## Decision log
- **2026-12-29:** CapCut-inspired workspace/UX with independently implemented AbsentMotion-inspired rendering architecture; preview responsiveness and final export quality use separate policies over one project model.
- **2026-12-29:** Dedicated Home Screen and supplied purple FL/play logo adopted as Home identity and Android launcher icon.
- **2026-12-30:** Begin Phase 3 ahead of Phase 2 completion by implementing model-driven timeline editing against placeholder clips. Real media-backed clips remain gated on Phase 2 picker/import work.
- **2026-12-30:** Add vertical track reordering and continuous pinch-to-zoom; CI covers model reorder, widget reorder, and pinch gestures.
- **2026-12-30:** Record user-requested Phase 3 refinement backlog: zoom-synchronized ruler ticks; direct row drag without a separate handle; compact track header; keyframe controls near playhead; haptic drag feedback; contextual toolbar; editable text content.
- **2026-12-30:** User explicitly set Phase 2 as the active priority and asked to finish its exit criteria before resuming Phase 3 refinement. Phase 3 feedback remains backlog, not discarded.
- **2026-12-30:** Media picker configured for multi-selection; add schema-v1-to-v2 migration and imported-metadata round-trip tests.
- **2026-12-30:** Return to Phase 2 before expanding Phase 3: implement Android SAF-based video/image/audio import, app-private persistence, metadata/thumbnails, project library, and timeline placement.

## Cross-phase issue — keyboard responsiveness

**Status: initial code change committed; CI and real-device verification pending.**

- Added a reusable stateful project-name dialog in lib/widgets/project_name_dialog.dart.
- Replaced implicit autofocus in Home Screen Create Project and Editor New Composition with an explicitly owned FocusNode requested after the dialog's first frame.
- Added a widget assertion that the project-name field is focused after the dialog opens.
- This change is intended to make focus timing deterministic; it does not prove Android IME startup latency is fixed. Verify first-open and subsequent-open keyboard latency and dialog positioning on a physical Android device.
- Latest known CI run for this change: [workflow #51](https://github.com/whyuu19/Flutter-Frame/actions/runs/52587059110). Its final result was not yet confirmed at the time of this documentation update.
