# Phase 3 — Editor Workspace Upgrade

**Status: Authorized scope, OPEN.** Approved by the user on 2026-12-31. This document defines the consolidated next scope; it is not evidence of implementation or acceptance.

## Product intent

Evolve the CapCut-inspired mobile editing workspace into a more capable editor while preserving the canonical project model and the existing separation between Group Lane organization, visual compositing, media processing, and rendering.

## A. Exact, non-magnetic Timeline interaction

- Clip movement never snaps to the Playhead, ruler ticks, or neighbouring clip edges.
- The pointer-derived frame delta remains exact within the integer-frame movement model.
- Playhead scrubbing never snaps and stays tied to the requested scroll position.
- Preserve drag hit testing, global pointer tracking, axis lock, same-lane overlap checks, and project-duration constraints.
- Preview centre alignment is a separate interaction and must not leak into Timeline behavior.

## B. Visual Stack independent from Group Lane

Group Lane identifies the kind of content and organizes its timeline placement. Visual Stack determines front-to-back compositing order. These are separate dimensions.

- Reorder visual clips/layers across visual categories without reparenting them to another track/category.
- Provide Bring to Front, Send to Back, Move Forward, and Move Backward.
- Persist a deterministic visual order in the canonical project model, independent of track order and insertion order.
- Audio/Music stays in its audio Group Lane and is excluded from visual stacking.
- Effects, filters, and adjustments that modify other visuals need explicit target/scope semantics; they must not automatically become drawable visual layers.
- Main Video remains the base visual layer by default; any supported override must be deliberate and explicit.
- Keep visibility and lock state independent for tracks and clips, and separate from selection.

## C. Home Screen and type-aware workspace

- Home Screen displays saved project, track, and clip counts; searchable recent projects; and reliable canvas/FPS metadata.
- The Inspector adapts to the selected track/clip type rather than showing unrelated controls.
- Text exposes font family, size, weight, color, alignment, spacing, and italic state; properties are stored in the canonical project and reflected in Preview.
- Video/image/shape expose transform and opacity controls where supported by the model and Preview.
- Audio may expose persisted mute state; audible Preview/export routing must not be claimed until the production audio path consumes it.
- Adjustment/effect controls remain gated until target semantics and engine behavior are implemented.

## D. Professional editing tools

### Quick Toolbar

A compact, fixed, contextual toolbar surfaces frequent actions for the selected clip type/state. Preserve the existing Split/Delete placement and accepted toolbar structure.

### Advanced Inspector

Detailed settings live in an inspector/panel that can collapse so Preview and Timeline retain usable space. Tool families:

- Basic: split, delete, duplicate, copy, paste.
- Transform: position, scale, rotation, crop, flip.
- Video: speed, freeze, opacity, blend.
- Text: font, size, alignment, spacing, stroke, shadow.
- Shape: fill, stroke, border, opacity.
- Effects: effect parameters and intensity.
- Animation: in/out/loop, presets, easing.
- Audio: volume, fade, mute.
- Layer: ordering, lock, visibility.

Only functional, model-connected operations may be presented as available. Features whose engine implementation belongs to later phases must remain clearly marked as UI/preset entry points or be withheld until usable.

Additional workflow features:
- Multi-selection for operations that are valid across selected item types.
- Copy/Paste Attributes for explicitly supported properties.
- Favorites and Recent Presets with stable identifiers.
- Undo/Redo for every supported project mutation, including visual stack order.

## E. Content Bundle Manager

Supported bundle families:

- Effects
- Animations
- Transitions
- Filters
- Text styles/templates
- Shapes
- Overlays

Manifest and safety contract:
- Versioned declarative manifest with stable IDs, package version, app/schema compatibility, dependencies, asset paths, preview references, metadata, and license/provenance.
- Preview before install; show bundle size and Available/Installed/Update status.
- Install, update, uninstall, and offline use after successful installation.
- Verify integrity and compatibility before activation.
- Use app-private storage and atomic/recoverable installation; preserve stable project references across restart and bundle updates.
- Define missing/incompatible bundle behavior and safe cleanup/storage-budget policy.
- No executable code, scripts, native libraries, or dynamic plugins inside downloaded bundles. Only validated declarative data and assets are allowed.
- Network and file operations are asynchronous, cancellable, and bounded.

## Engineering constraints

- One canonical project model drives editing, persistence, Preview, and eventual export.
- Visual stack order is not Group Lane order and must not change track membership.
- Audio remains outside visual composition ordering.
- Use integer frame/rational FPS timebase for all time-bound operations.
- Keep media/bundle processing off the UI thread and bounded in memory/storage.
- Phase 5 owns keyframe/effect-graph evaluation; Phase 6 owns native rendering/GPU execution; Phase 7 owns production audio and export. Phase 3 must not duplicate those engines or expose fake working controls.
- Preserve project compatibility with explicit schema migration if persisted fields are added.

## Acceptance checklist

### Timeline
- [ ] Clip movement has no Playhead, ruler-tick, or neighbouring-clip snapping.
- [ ] Scrubbing remains exact and non-magnetic.
- [ ] Existing overlap, duration, drag, trim, and lane behavior remains correct.
- [ ] Preview centre alignment remains independent from Timeline movement.

### Visual stack
- [ ] Front/back and one-step order commands work for visual items.
- [ ] Stack reorder never changes Group Lane, category, timing, or source references.
- [ ] Stack order persists through save/reopen and drives Preview composition.
- [ ] Audio/Music is excluded from visual stack.
- [ ] Effect/filter target scope is explicit and deterministic.
- [ ] Track/clip lock and visibility remain separate from selection.

### Editing tools
- [ ] Quick Toolbar adapts to selected clip kind and state.
- [ ] Advanced Inspector is compact/collapsible and exposes only supported controls.
- [ ] Multi-selection is type-safe and does not apply invalid mixed operations.
- [ ] Copy/Paste Attributes copies only explicitly supported attributes.
- [ ] Favorites/Recent Presets use stable identities.
- [ ] Undo/Redo restores all supported mutations.

### Bundles
- [ ] Bundle catalog previews assets and reports size/status.
- [ ] Manifest compatibility, dependency, and integrity checks reject invalid bundles.
- [ ] Install/update/uninstall are atomic/recoverable and cancellable.
- [ ] Installed bundles work offline after restart.
- [ ] Missing/incompatible project references have safe, understandable fallback behavior.
- [ ] Bundle data cannot execute arbitrary code.
- [ ] Storage budget and cleanup are tested.

### Regression and release gates
- [ ] Existing Preview, Timeline, trim, drag, track reorder, selection, persistence, seek/scrub, and lifecycle tests remain green.
- [ ] Formatting, static analysis, automated tests, and Android Debug/Profile builds pass.
- [ ] Xiaomi 12 device acceptance passes before Phase 3 is considered complete.


## Consolidated implementation update — 2026-12-31

One changeset implements the declarative bundle catalogue/import/offline installer, multi-selection and batch operations, compatible style-only Copy/Paste Attributes, Favorites/Recent clip presets, persisted Shape styling, and a small Preview-applied effect graph. The lazy Home Screen search widget test now explicitly scrolls the project card and empty state into view. CI Debug/Profile builds and Xiaomi 12 acceptance remain release gates; Phase 3 remains OPEN.
