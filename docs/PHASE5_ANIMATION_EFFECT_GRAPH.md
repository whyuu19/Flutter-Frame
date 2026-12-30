# Phase 5 — Animation and Effect Graph

> Status: ACTIVE — first typed domain foundation committed in one changeset on 2026-12-31. Automated tests were added but intentionally not run in that commit; the user has now explicitly deferred manual APK/device testing and authorized Phase 6 planning. Phase 5 remains unaccepted and incomplete.

## 1. Goal

Create reusable, deterministic animation and effect data owned by the canonical project model. Preview evaluation and eventual export must consume the same project definitions while retaining separate quality and resource policies.

Phase 5 owns keyframe data, interpolation, effect dependency graphs, property binding, validation, and the evaluator boundary. It does not own Timeline widget implementation or the custom native/GPU renderer.

## 2. First implementation slice

### Clip-local keyframes
- AnimationKeyframeTrack describes one scalar property path on a single clip.
- ScalarKeyframe.frame is an integer frame offset local to its owning clip, not wall-clock time or floating-point seconds.
- The outgoing interpolation of each keyframe controls the segment toward the next keyframe: Hold, Linear, Ease In, Ease Out, or Ease In-Out.
- Evaluation clamps to the first/last value outside the keyed range. Disabled and empty tracks return no value.
- A track must have a non-empty ID/property path, finite values, non-negative frames, and strictly increasing keyframe positions.
- Project validation constrains keyframes to the owning clip duration.

### Typed declarative effect graph
- EffectGraphNode stores a stable ID, typed node kind, ordered upstream input IDs, and finite numeric parameters.
- Initial node kinds: Source, Color Adjust, Blur, Opacity, Blend, and Output.
- EffectGraph validates node identity, missing/duplicate inputs, input arity, selected output, finite parameters, and acyclicity.
- Topological ordering is deterministic and upstream-to-downstream; it is data ordering only, not runtime effect execution.
- Graph nodes do not contain executable code, native handles, textures, or platform resources.

### Canonical project integration
- Every TimelineClip can persist animationTracks and an effectGraph.
- Project schema v4 reads v1–v3 projects with safe empty defaults for the new fields.
- Existing legacy TimelineClip.effects map payloads are preserved for compatibility; migration to typed graph data must be deliberate and regression-tested.
- TimelineClip.evaluateAnimatedValuesAt(timelineFrame) evaluates clip-local tracks at the corresponding local frame and returns a property-path/value map without mutating project state.

## 3. Invariants

1. Frame positions are integer and clip-local; rational project FPS remains the only conversion basis when wall-time mapping is required.
2. Evaluate animation as a pure function of project state and frame position. Do not sample wall-clock time inside domain models.
3. Validate data before accepting edits or persistence. Invalid keyframe order, out-of-clip keyframes, missing graph inputs, invalid arity, non-finite parameters, and cycles are rejected.
4. Preserve a single canonical project model. Do not create a widget-owned parallel copy of keyframe/effect state.
5. Keep effect graph data declarative and serializable. The graph must not own runtime GPU resources.
6. Keep evaluation bounded and cancellable when it is eventually connected to Preview.
7. Preview responsiveness and export quality remain distinct policies over shared project/effect definitions.

## 4. Next implementation gates

- Define typed property bindings and scalar/vector/color value semantics; specify how animated values combine with base TransformData.
- Add curve-handle data for cubic Bezier without introducing nondeterministic time sampling.
- Add graph editing operations that validate atomically and preserve undo/redo.
- Define node parameter schemas and graph versioning before implementing effect execution.
- Add deterministic cache keys and dirty propagation only after node identity and parameter-version rules are stable.
- Connect a pure evaluator to Preview through a bounded asynchronous boundary, then add contextual editor controls.
- Add serialization migration, property-binding, graph-mutation/cycle, and physical-device tests.

## 5. Explicit non-goals for the first slice

No keyframe UI, custom Bezier handles, vector/color keyframes, transitions, audio automation, runtime blur/color execution, Preview compositing changes, GPU/native code, renderer resources, export, or Editor Play control changes are included. Phase 6 retains the native renderer/GPU scope; Phase 7 retains audio and export.

## 6. Validation status

Manual Phase 5 APK testing was explicitly deferred by the user on 2026-12-31 so work can move to Phase 6. This is a deferral, not a PASS result and not a Phase 5 completion claim.


Domain tests were added for interpolation, easing, endpoint behavior, disabled/empty tracks, validation, JSON round-trip, graph ordering, missing inputs, cycles, clip integration, and schema-v3 migration. They were not run in this changeset because the user requested conserving usage. Do not claim a passing CI/device result until the tests are run.
