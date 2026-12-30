# AbsentMotion v6.1.0 — Architecture Study Notes

> Status: refreshed after a read-only source-level Android/native pass on 2026-12-31. Confirmed findings below are tied to the inspected AbsentMotion main snapshot; this is not a runtime/device stability certification.
> Inspected AbsentMotion main snapshot: `fc2979a24146d6b07f7b7c732e9f03b813ad5c77` (2026-12-29T15:23:47Z).
> Last updated: 2026-12-31

## 1. Purpose and scope

Study AbsentMotion to understand its editor/rendering separation, frame lifecycle, effect execution, GPU resource management, and playback optimization. Reuse architectural principles in Flutter-Frame; do not copy implementation blindly.

AbsentMotion is the reference project discussed in the prior audit. Flutter-Frame is a separate implementation and must maintain its own architecture and tests.

## 2. High-level architecture

The previously recorded architecture is:

1. Android editor/UI layer: Kotlin + Jetpack Compose.
2. Native boundary: JNI.
3. Native engine: C++20.
4. Rendering layer: Skia.
5. Main GPU path: Skia Graphite with Vulkan 1.1.
6. Fallback path: Skia Ganesh with OpenGL ES 3.
7. Output: rendered frames presented to the preview surface.

Responsibilities should remain separated:
- UI owns interaction, selection, timeline controls, and inspector presentation.
- Project/timeline core owns composition data and time.
- Native renderer owns scene evaluation and rendering work.
- Resource manager owns textures, buffers, and cache lifetimes.

## 3. Frame lifecycle

Recorded conceptual flow:

1. Playhead/time update from playback or scrubbing.
2. Scene evaluation at the requested timestamp.
3. Resolve visible layers, transforms, keyframes, and media dependencies.
4. Acquire source frames/media buffers.
5. Execute effect dependencies in graph order.
6. Render the evaluated scene through the selected Skia backend.
7. Present the completed frame to the preview surface.

Important design implication: a playhead update should not automatically force a full project rebuild. Track invalidation and reuse valid intermediate results where possible.

## 4. Effect execution graph

Previously recorded effect categories and execution paths:

- SkSL shader effects.
- Skia ImageFilter effects.
- C++ custom processing.
- Geometry/transform operations.
- CPU fallback work.
- Particle effects.

Recorded graph concepts:
- Dependency ordering between effects.
- Dependency invalidation.
- Reuse/caching of valid results.
- Visibility culling.
- Avoiding rerender when output is unchanged.

Specific code observations from the prior audit notes:
- `fShown.still(...)` can produce `kSamePicture`, indicating an unchanged picture/output path.
- `SetFastShutterBlur(!fAccurateBlur)` and `SetSmallEffects(fMoving)` were noted as quality/performance switches depending on playback/movement state.

These identifiers are retained as audit leads. Re-open the corresponding source files before treating their exact behavior or signatures as confirmed.

## 5. Texture and memory management

Previously recorded configuration values:

| Item | Recorded value |
|---|---:|
| RAM cache budget | 256 MiB |
| Disk cache budget | 1024 MiB |
| Maximum preview cache side | 1920 px |
| Pipeline cache budget | 32 MiB |
| Ahead-frame count | 2 |
| Buffer pool count | 5 |

Other recorded implementation clues:
- Playhead prioritization.
- `AHEAD = 2`.
- `POOL = 5`.
- `inBitmap` reuse.
- Dirty-range tracking.

Interpretation:
- Prioritize the frame currently requested by the playhead.
- Prepare a small number of upcoming frames when useful.
- Reuse buffers rather than allocating repeatedly.
- Track changed ranges to avoid invalidating unaffected content.

These are recorded observations, not recommended universal constants. Flutter-Frame must profile memory and GPU behavior on target devices before choosing budgets.

## 6. Playback optimization

Principles worth evaluating:
1. Use a preview quality profile distinct from export quality.
2. Temporarily use cheaper effect paths while scrubbing or moving.
3. Reuse unchanged scene/effect results.
4. Prioritize the playhead frame.
5. Invalidate only affected ranges/dependencies where practical.
6. Restore full preview quality after interactive movement stops.

Do not silently lower export quality to match preview settings.

## 7. Source inventory recorded in the earlier scan

| Item | Recorded count/value |
|---|---:|
| ZIP entries | 14,398 |
| Kotlin files | 1,710 |
| Native files | 221 |
| Test files | 826 |
| Effect files | 933 |
| Android min SDK | 33 |
| Compile/target SDK | 37 |
| NDK | 30.0.16248370 |
| Gradle | 9.8.2 |
| Version | v6.1.0 |

Editor-related files previously identified:
- `EditorScreen.kt`
- `WideEditor.kt`
- `Preview.kt`
- `Timeline.kt`
- `LayerTools.kt`
- `EditorTopBar.kt`

Submodules noted as unavailable during that scan:
- `whisper.cpp`
- `ncnn`
- `FFamp`

Counts and versions describe the earlier scan snapshot; re-check the exact source revision before relying on them.

## 8. Flutter-Frame target architecture

Proposed adaptation:

```text
Flutter Editor UI
  ├─ Workspace
  ├─ Timeline
  ├─ Inspector
  └─ Playback controls
        |
Project & Timeline Core
  ├─ Composition
  ├─ Layer / Clip
  ├─ Timebase
  └─ Keyframe model
        |
Frame Scheduler + Scene Evaluator
  ├─ Dirty tracking
  ├─ Dependency graph
  └─ Playback scheduling
        |
Native Rendering Core
  ├─ C++
  ├─ Skia backend
  └─ GPU resource manager
        |
  ├─ Preview renderer
  └─ Export renderer
```

Keep preview and export as separate output paths that can share scene evaluation and effect definitions while using different quality/resource policies.

## 9. Recommended implementation order for Flutter-Frame

1. Project model and deterministic timebase.
2. Frame scheduler.
3. Scene evaluator.
4. Effect graph and dependency invalidation.
5. Texture/buffer lifecycle and memory manager.
6. Preview renderer.
7. Playback profiling and benchmark harness.
8. Export pipeline.

Do not begin by implementing a large collection of effects. First establish deterministic timing, frame ownership, resource lifetimes, and measurable rendering behavior.

## 10. Verification checklist before claiming parity

- [ ] Identify the exact AbsentMotion source revision used for the audit.
- [ ] Re-open and verify the source around `fShown.still`, `kSamePicture`, `SetFastShutterBlur`, and `SetSmallEffects`.
- [ ] Trace the actual frame scheduling call chain.
- [ ] Trace effect graph construction, dependency ordering, and invalidation.
- [ ] Confirm texture/cache ownership and eviction behavior.
- [ ] Confirm preview and export use separate quality policies.
- [ ] Run playback benchmarks at fixed resolutions, frame rates, and effect loads.
- [ ] Record frame time percentiles, dropped frames, CPU/GPU load, and peak memory on target Android devices.

## 11. Important limitations

This document preserves the findings and figures available in the previous conversation's audit notes. It is not a substitute for the original source archive, source-level line citations, or fresh runtime measurements. Do not present recorded values as independently verified facts until the verification checklist is completed.

The goal is to learn the architecture and build a maintainable, testable Flutter-Frame engine—not to claim AbsentMotion compatibility or copy its source.

## 12. Product direction confirmed on 2026-12-29

Flutter-Frame will combine two deliberately separate inspirations:

- **Workspace and user experience: CapCut-inspired.** Aim for a familiar mobile editing workflow with a preview canvas, multi-track timeline, media browser, effects, text, animation/keyframe controls, adjustments, and export controls.
- **Rendering architecture: AbsentMotion-inspired.** Study general engineering ideas such as frame scheduling, effect dependency graphs, GPU texture/buffer lifetimes, caching, and preview/export quality separation. Implement these ideas independently; do not copy proprietary code, assets, or branding.

The UX reference does not prescribe the rendering implementation. The engine should be designed around Flutter-Frame's own project model, deterministic timebase, renderer interfaces, and Android-device benchmarks.

### Preview versus final export

- Interactive preview prioritizes responsive scrubbing and playback.
- Final export prioritizes output quality and predictable completion, with its own resource and quality policy.
- Both paths should consume the same project/composition model and consistent effect definitions wherever possible.
- Expensive rendering must not block the editor's interaction thread.

This decision is also recorded in the repository README. Future meaningful direction changes must be logged in README.md, with corresponding technical documents updated when the change affects architecture.


## 13. Fresh source verification — 2026-12-31

This second pass inspected the actual Android and native implementation at AbsentMotion main snapshot `fc2979a24146d6b07f7b7c732e9f03b813ad5c77`. It confirms selected architectural patterns; it does not claim a full audit of every module or a real-device performance certification.

### Android control and lifecycle path

- `android/src/main/kotlin/app/absentmotion/engine/EngineThread.kt` creates a dedicated `HandlerThread("am-engine")` and a coroutine dispatcher bound to it. Scene/view state is applied on this lane. Render requests are coalesced using an atomic posted flag.
- Surface owners are tracked; attach/detach and target replacement are routed through the engine lane. Detach waits for the ordered release operation before switching back to an earlier surface.
- Engine recreation responds to a failed native engine or simulated GPU loss, increments a generation, reattaches the top surface, and refreshes media. Retry delay doubles up to a defined bound.
- `NativeEngine.kt` exposes an opaque handle wrapper with explicit `attach`, `detach`, render, `releaseBuffers`, `trim`, and `close` operations.

### Native GPU and resource path

- `shared/cpp/engine.cpp` contains a C++ engine implementation with separate Graphite/Vulkan and Ganesh/OpenGL initialization and render paths.
- The engine owns `ANativeWindow` references, output targets, Vulkan surfaces/swapchains or EGL surfaces, Skia surfaces, imported textures, image caches, and synchronization objects.
- The teardown path finishes outstanding copy work, detaches targets, releases held images/imports, synchronizes GPU work, then destroys backend/device objects in order.
- Imported `AHardwareBuffer` objects are explicitly acquired and released. Graphite imported textures can be retained by media key, retired into a deferred-destruction list, and released after related copy work completes.
- GPU failures mark the engine failed. The owning Kotlin layer is responsible for recreation rather than continuing to submit to the failed context.

### Backend selection, verification, and memory

- `GpuCheck.kt` persists backend health keyed by device fingerprint and application version, runs a known-picture output check, and uses prior crash/ANR information to influence later backend order. This is more than checking whether context creation returned successfully.
- `engine.cpp` checks memory state, updates backend cache budgets, can reduce intermediate work when memory is crowded, and has explicit `trim` and buffer-release paths.
- `PreviewCache.kt` uses bounded frame storage and explicit close/delete behavior. Its numeric budgets are implementation-specific and are not copied into Flutter-Frame.
- Tests include backend-order/recovery cases, native engine retry policy, pipeline-cache invalidation, and bounded preview-cache behavior.

### Verification limits

- The source review did not build AbsentMotion, run its test suite, or exercise it on Xiaomi 12.
- The old source inventory counts, dependency versions, SDK/NDK versions, and cache figures elsewhere in this file remain historical snapshot notes unless separately rechecked.
- Some rendering implementation and GPU synchronization details depend on the checked Skia/backend revision. Do not infer that every Vulkan/OpenGL driver behaves identically.
- Flutter-Frame must independently implement and test these concepts. Do not copy proprietary code, binary artifacts, assets, or branding.
