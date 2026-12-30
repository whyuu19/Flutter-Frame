# Phase 5 — Animation and Effect Graph

> Status: **IMPLEMENTATION COMPLETE FOR THE AGREED SCOPE — CI and Xiaomi 12 acceptance pending.** This update activates the previously data-only keyframe model in Timeline authoring and Preview evaluation.

## 1. Goal

Keep animation and effect data in the canonical project model. Timeline controls, Preview, persistence, and future export consume the same saved clip-local data. Preview and export retain separate responsiveness and quality policies.

## 2. Keyframe authoring and evaluation

- The Timeline diamond stores or updates six transform-property tracks at the current playhead: X, Y, scale X, scale Y, rotation, and opacity. Existing keyframes are shown as small diamond markers along the dedicated keyframe row; tapping a marker moves the playhead to its frame.
- The playhead must be inside the selected clip. Key positions are integer frame offsets local to the clip, never wall-clock time.
- Repeated key insertion at the same frame updates the existing point rather than adding a duplicate. Existing interpolation metadata is retained when a point is replaced.
- The Clip Inspector reports keyframe point/property counts and exposes Add/Update and Remove-at-playhead actions.
- Linear, Hold, Ease In, Ease Out, and Ease In-Out interpolation use the existing deterministic scalar evaluator.
- `TimelineClip.transformAtFrame` combines keyed properties with the saved base transform. Preview media and generated layers now use this resolved transform at the current frame.
- When transform animation tracks exist, direct Preview manipulation and Inspector transform edits write the transform at the current playhead. Before a clip has transform tracks, those edits continue to update the base transform.
- Keyframe data remains part of project serialization and the undo/redo edit path.

## 3. Effect and filter application

- EffectGraph stays a validated declarative DAG; project data cannot contain scripts, native handles, textures, or executable plugins.
- Preview supports blur, opacity, and color-adjust nodes. Color adjustment includes brightness, contrast, saturation, and temperature.
- Clip-level graphs apply to the selected video/image/text/shape layer. Adjustment clips apply their graph to the complete composited visual Preview, making the Effects and Filter adjustment lanes meaningful.
- Built-in effect presets: Soft Blur, Brightness, and Fade.
- Built-in filter presets: Mono, Warm, Cool, and Contrast.
- Preset selection writes into the canonical project model, so existing autosave and undo/redo apply.

## 4. Editor toolbar and preset previews

- Toolbar category mapping follows actual track type: Shape, Effects, and Filter are separate categories.
- The dedicated Timeline keyframe row and Clip Inspector handle keyframe authoring/removal; visible keyframe markers can be tapped to navigate. Contextual toolbar actions are type-specific and name their real operation: duplicate, transform, effect/filter presets, text style, audio mute, layer, transition, and speed-preview controls.
- Speed, Slow Motion, and Speed Curve are grouped under one toolbar entry and explicitly labelled UI preview only; they do not yet retime project media. Voiceover, Splice, audio-effect processing, and translation placeholders are omitted until their engines exist.
- Font family choices show a live local sample. Effect/filter presets use an in-app painted sample scene processed through Flutter filters.
- No stock image pack, font binary, or external thumbnail set is downloaded or bundled in this change.

## 5. Validation and release gates

Domain tests cover transform key creation/update/removal, interpolation, rejection of out-of-clip points, and serialization round-trip. The CI run must verify format, analyze, all tests, and Android Debug/Profile builds. Xiaomi 12 visual acceptance is still required before formal phase closeout.
