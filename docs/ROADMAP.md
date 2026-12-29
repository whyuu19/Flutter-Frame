# Flutter-Frame Development Roadmap

> Status: Phase 1 implementation complete; target-device acceptance pending. Phases are dependency-ordered, not calendar promises.
> Last updated: 2026-12-29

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
Build preview controls, multi-track timeline navigation, clip select/move/trim/split/delete/reorder, inspector panels, undo/redo, autosave, and project reopen. All edits must mutate the shared project model.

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
- **Prototype only:** editor screen, Home Screen project shell, preview artwork, transport controls, timeline mock, and tool strip.
- **Not implemented:** media import, full clip editing, video decoding/playback, native rendering, effect graph, keyframes, audio mixing, and export.

## Decision log
- **2026-12-29:** CapCut-inspired workspace/UX with independently implemented AbsentMotion-inspired rendering architecture; preview responsiveness and final export quality use separate policies over one project model.
- **2026-12-29:** Dedicated Home Screen becomes the app entry point; the supplied purple FL/play logo is adopted as both Home identity and Android launcher icon.
- **2026-12-29:** Replace the invalid launcher asset with a newly encoded 384×384 indexed-color PNG from the user's re-uploaded logo; validate every PNG chunk CRC, IEND termination, and the zlib-compressed IDAT stream before committing.
