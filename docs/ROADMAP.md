# Flutter-Frame Development Roadmap

> Status: Phase 1 implementation complete; target-device acceptance pending. Phases are dependency-ordered, not calendar promises.
> Last updated: 2026-12-30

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
6. Stabilize the model/timebase before a large effect catalog.

## Phase 0 — Repository and build baseline
**Status: COMPLETE.** CI run [52522500868](https://github.com/whyuu19/Flutter-Frame/actions/runs/52522500868) passed formatting, analysis, widget tests, Android debug APK build, and artifact upload.

## Phase 1 — Project model and timebase
**Status: IMPLEMENTATION COMPLETE; target-device acceptance pending.**

Implemented:
- Schema-versioned serializable project, track, clip, asset-reference, and transform models.
- Integer frame positions as canonical time; rational frame rate stored as numerator/denominator.
- Frame/duration conversion helpers and relationship validation.
- Filesystem project repository: JSON save/load/list/delete, project-ID path validation, validation before save and after load, temporary-file writes followed by same-directory rename.
- Dedicated Home Screen with the supplied FL/play app identity, new-project naming/creation, recent-project listing, and project reopening into the editor.
- Unit tests for frame math, JSON round-trip, schema rejection, invalid relationships, repository round-trip, replacement, missing projects, deletion, and path validation.

Remaining:
- Run the generated APK on the target Android device, create a project from Home, save edits, force-stop/relaunch the app, and verify the Home recent-project list reopens it without data loss.

Code/CI exit criteria: project save/load filesystem behavior and editor create/save/reopen flows have automated tests (UI flows use an in-memory store); frame seeking deterministically evaluates active clips; timeline and source-range validation are covered. Final device acceptance: verify persistence across an actual Android process restart. Schema policy: unknown versions are rejected; before introducing schema v2, add an explicit v1-to-v2 migration and regression fixtures.

## Phase 2 — Media library and import
Implement Android media picker integration, persisted URI access where supported, metadata extraction, thumbnails, and graceful missing-media handling. Avoid broad storage permission when picker flow is sufficient.

## Phase 3 — CapCut-inspired editing workspace
**Status: IN PROGRESS — first model-driven editing slice.**

Implemented in this slice:
- The editor timeline reads and edits the shared serialized `EditorProject` model rather than a detached display-only layer list.
- Select and drag clips to move them using integer-frame positions.
- Split the selected clip at the playhead while preserving contiguous source-frame mapping.
- Delete clips; add placeholder video/audio/text/shape/adjustment tracks; rename tracks.
- Clip inspector controls for start/end trimming in frame-accurate half-second increments.
- Undo/redo history and debounced autosave through the project repository.
- Continuous two-finger pinch zoom (50%–400%) plus the toolbar zoom control.
- Vertical track reordering with a dedicated drag handle; order is stored in the shared project model and affects deterministic layer evaluation.
- Model-driven active-layer count in the preview status.

Still pending:
- Real media-backed clips and metadata/thumbnails (Phase 2 media import).
- Moving clips between different tracks, waveform/video thumbnails, snapping, richer transform controls, and device-level workflow verification.
- Actual video preview/playback, effects, keyframes, and export are not implemented by this slice.

All timeline edits must continue to mutate the shared project model. Placeholder starter clips are editing fixtures only, not real imported footage.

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
\`\`\`text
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
\`\`\`

## Current status snapshot — 2026-12-29
- **Complete:** Phase 0 CI/build baseline (run 52522500868).
- **Implementation complete; device acceptance pending:** Phase 1 models, timebase, deterministic evaluation, validation, filesystem repository, and widget-tested editor persistence interactions using an in-memory store, with filesystem behavior covered by repository tests.
- **Implemented foundation:** Home Screen and editor shell; Phase 3 has model-driven clip selection/move/split/trim/delete, track add/rename/reorder, inspector, undo/redo, autosave, toolbar zoom, and continuous pinch zoom on the placeholder timeline.
- **Still prototype/not implemented:** starter preview artwork and placeholder clips; media import and real media thumbnails; playback/decoding; native rendering; effect graph; keyframes; audio mixing; and export.

## Decision log
- **2026-12-29:** CapCut-inspired workspace/UX with independently implemented AbsentMotion-inspired rendering architecture; preview responsiveness and final export quality use separate policies over one project model.
- **2026-12-29:** Dedicated Home Screen becomes the app entry point; the supplied purple FL/play logo is adopted as both Home identity and Android launcher icon.
- **2026-12-29:** Replace the invalid launcher asset with a newly encoded 384×384 indexed-color PNG from the user's re-uploaded logo; validate every PNG chunk CRC, IEND termination, and the zlib-compressed IDAT stream before committing.
- **2026-12-30:** Begin Phase 3 ahead of completion of Phase 2 by implementing model-driven timeline editing against placeholder clips. Real media-backed clips remain gated on the Phase 2 picker/import work.
- **2026-12-30:** Add vertical track reordering and continuous pinch-to-zoom; both update the editing UI and shared project model where applicable, with widget/domain regression coverage.
