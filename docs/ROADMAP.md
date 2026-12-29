# Flutter-Frame Development Roadmap

> Status: planning baseline. Phases are ordered by dependency, not calendar promises. A phase is complete only when its exit criteria are met and recorded; a visible UI mock does not count as a working engine feature.
> Last updated: 2026-12-29

## Product north star

- **Workspace/UX:** CapCut-inspired mobile editing workflow.
- **Engine:** independently implemented, AbsentMotion-inspired architecture: deterministic frame scheduling, scene evaluation, effect dependency graph, GPU resource lifecycle, caching, and separate preview/export policies.
- **Target:** a reliable Android-first editor, built incrementally and benchmarked on real devices.
- **Boundary:** learn general architectural patterns; do not copy proprietary source, assets, or branding.

## Delivery rules

1. Keep this roadmap and README.md synchronized whenever product direction changes.
2. Update phase status only when the stated exit criteria are demonstrated.
3. Separate **implemented**, **partially implemented**, **mocked**, and **not started** features in documentation.
4. Prefer small vertical slices that can be built, tested, and reviewed on Android.
5. Measure before tuning. Do not adopt reference-project cache sizes or performance numbers without device measurements.
6. Avoid building a large effect catalog before the project model, timebase, scheduler, and resource ownership are stable.

## Phase 0 — Repository and build baseline

**Goal:** make the existing Flutter shell reproducible and establish a clean baseline.

Work:
- Verify Flutter/Dart constraints and dependency resolution.
- Run formatter, analyzer, and tests; fix baseline issues.
- Add a minimal CI check that does not depend on paid runners where practical.
- Document supported Android SDK/toolchain assumptions.
- Label current preview, timeline, and export controls accurately if they are placeholders.

Exit criteria:
- A clean checkout can resolve dependencies.
- `flutter analyze` passes (or remaining warnings are explicitly tracked).
- `flutter test` passes.
- A debug APK can be built and launched on the target Android device.
- Baseline build/test commands and known limitations are recorded.

## Phase 1 — Project model and timebase

**Goal:** establish the source of truth for every edit.

Work:
- Define serializable project/composition, track, clip, layer, asset-reference, transform, and effect models.
- Define a deterministic integer-based timeline timebase (ticks or frame indices); avoid floating-point time as the canonical identity.
- Define clip in/out points, duration, ordering, visibility, and basic transform properties.
- Add schema versioning and migration strategy.
- Add unit tests for timeline math, serialization, and boundary conditions.

Exit criteria:
- A project can be created, saved, loaded, and round-tripped without losing supported data.
- Seeking to a timestamp deterministically evaluates the same project state.
- Timeline calculations have automated tests.

## Phase 2 — Media library and import

**Goal:** bring real user media into a project safely.

Work:
- Implement Android media selection through the platform picker / supported Flutter plugin.
- Handle granted URI access and persistable permissions where available.
- Read metadata: dimensions, duration, orientation, frame rate when available, and audio presence.
- Generate thumbnails and lightweight media records.
- Handle unsupported, missing, or revoked media references gracefully.

Exit criteria:
- User can import supported video, image, and audio assets.
- Imported assets appear in a media bin and can be added to a project.
- Reopening a project reports missing media clearly instead of crashing.
- No broad storage permission is requested when a picker-based flow is sufficient.

## Phase 3 — CapCut-inspired editing workspace

**Goal:** turn the shell into a usable editing surface backed by the project model.

Work:
- Preview canvas with fit/fill and aspect-ratio controls.
- Multi-track timeline with horizontal scrolling, zoom, snapping, selection, and playhead.
- Clip select, move, trim, split, delete, reorder, and basic track operations.
- Inspector panels for clip properties and simple adjustments.
- Undo/redo command history.
- Autosave and explicit project save/reopen flows.

Exit criteria:
- Timeline actions update the project model, not just widget-local mock state.
- Undo/redo restores the expected project state.
- Basic editing survives app restart.
- UI remains responsive with a representative multi-clip test project.

## Phase 4 — Playback and frame scheduling

**Goal:** provide deterministic, responsive playback and scrubbing.

Work:
- Define a frame request contract and frame lifecycle.
- Implement playhead-driven scheduling, cancellation, and stale-frame rejection.
- Connect media decoding to preview frames.
- Prioritize the requested playhead frame; only prefetch a small bounded number of nearby frames after measuring benefit.
- Track frame latency, dropped frames, decoder errors, and memory.
- Keep expensive work off the UI thread.

Exit criteria:
- Real imported video can be previewed and scrubbed.
- Seeking does not display stale frames after a newer seek.
- Playback state, timestamps, and displayed frames remain consistent.
- A repeatable benchmark records frame time and dropped-frame behavior.

## Phase 5 — Animation and effect graph

**Goal:** make editing operations composable and evaluable at any timeline time.

Work:
- Keyframe model for transform, opacity, and selected visual properties.
- Interpolation: hold, linear, and cubic Bezier with tested edge cases.
- Effect nodes with typed inputs/outputs and explicit dependencies.
- Graph ordering, cycle detection, dirty propagation, and safe cache keys.
- Start with a small validated set: transform, opacity, crop, and color adjustment.
- Distinguish preview-quality settings from export-quality settings.

Exit criteria:
- Keyframed properties evaluate deterministically at arbitrary timestamps.
- Effect dependencies execute in correct order.
- Changing one clip/effect invalidates only dependent results where practical.
- Cyclic or invalid graphs fail safely with useful diagnostics.

## Phase 6 — Native renderer and GPU resource management

**Goal:** establish a measured native rendering path without coupling the UI to backend details.

Work:
- Prototype the renderer boundary between Dart/Flutter and native Android code.
- Evaluate backend options and integration constraints for the supported Flutter/Android toolchain before committing to a backend.
- Implement explicit ownership and lifetime rules for textures, buffers, surfaces, and synchronization.
- Add bounded caches, eviction, memory-pressure handling, and context-loss recovery.
- Add a CPU/reference fallback for correctness testing where feasible.
- Benchmark GPU and CPU paths on the target device.

Exit criteria:
- Backend choice and trade-offs are documented with a working technical spike.
- Renderer can draw a deterministic test scene and return/present frames reliably.
- Resource creation/destruction is bounded and tested through repeated playback/seek cycles.
- GPU failure or memory pressure degrades gracefully rather than crashing the editor.

## Phase 7 — Audio and export pipeline

**Goal:** produce a playable output file matching the project timeline.

Work:
- Audio timeline model, clip gain, mute, and synchronization.
- Define export profiles (resolution, frame rate, codec/container) based on device capability.
- Render frames in timestamp order using export-quality policy.
- Encode video/audio, report progress, support cancellation, and clean up temporary files.
- Validate audio/video sync and output metadata.
- Keep export work isolated from interactive UI and preview scheduling.

Exit criteria:
- A project with supported video/image/audio layers exports to a playable file.
- Export duration, dimensions, frame rate, and audio sync are validated.
- Cancellation and failure leave no corrupt “successful” output.
- Export quality is not silently reduced to match preview settings.

## Phase 8 — Stabilization and performance

**Goal:** harden the editor for longer and more complex projects.

Work:
- Build a repeatable benchmark suite with fixed project fixtures.
- Record p50/p95 frame latency, dropped frames, export speed, peak RAM, and thermal behavior.
- Test low-storage, memory-pressure, app-backgrounding, interruption, and media-permission scenarios.
- Add crash diagnostics and actionable error reporting.
- Profile before optimizing; document device-specific trade-offs.
- Verify project migration and backward compatibility.

Exit criteria:
- Core editing, playback, save/load, and export pass regression tests.
- Performance targets are documented from actual device measurements.
- Known limitations and supported media formats are published.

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

Some UI work can proceed alongside media-import work, but all editing operations must converge on the shared project model. Export should not be treated as complete before deterministic timeline evaluation and frame scheduling are in place.

## Current status snapshot

As of 2026-12-29:
- **Started:** Flutter editor shell and initial interaction mock.
- **Added during Phase 0:** a starter widget test, Flutter/Android `.gitignore`, and GitHub Actions workflow for formatting, analysis, tests, and Android debug APK build.
- **Phase 0 status: in progress / not yet verified.** A reproducible bootstrap script now generates the Android host scaffold from the installed Flutter stable SDK during CI. This avoids hand-maintaining generated Gradle wrapper files. The workflow then runs format, analyze, widget tests, debug APK build, and uploads the APK artifact. The scaffold is generated in the runner, not committed to the repository; run the script locally and commit the generated `android/` directory if a checked-in native scaffold is desired. A successful run is still required before calling Phase 0 complete.
- **Documented:** product direction and recovered AbsentMotion architecture study notes.
- **Not yet verified as functional:** real media import, project persistence, real timeline editing, video decoding/playback, native rendering, effect graph, keyframes, audio mixing, and export.
- **Next recommended milestone:** generate/restore the Android platform scaffold using a compatible Flutter stable SDK, then run formatting, analysis, widget tests, and a debug APK build.

## Decision log

- **2026-12-29:** Set CapCut-inspired workspace/UX and independently implemented AbsentMotion-inspired rendering architecture. Preview responsiveness and final export quality use separate policies over a shared project model.
