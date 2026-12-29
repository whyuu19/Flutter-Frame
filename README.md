# Flutter Frame

A mobile-first, keyframe-capable video and motion editor built with Flutter.

## Product direction

**Workspace and UX:** CapCut-inspired. The mobile editing workspace should feel familiar and efficient, with a preview canvas, multi-track timeline, media browser, effects, text, animation/keyframe controls, adjustments, and export controls.

**Rendering engine:** AbsentMotion-inspired at the architectural level, implemented independently. We can study general engineering patterns such as frame scheduling, effect graphs, GPU resource management, caching, and preview/export separation, but must not copy proprietary source code, assets, or branding.

The product decision is to combine a familiar CapCut-like editing workflow with a separately engineered rendering core. UI inspiration does not dictate the engine implementation.

### Rendering principles
- Use one shared project/composition model for editing, preview, and export.
- Keep interactive preview responsive during scrubbing and playback.
- Give final export a separate quality/resource policy.
- Build the renderer behind clear interfaces so GPU backends and fallback paths can evolve independently.
- Profile frame time, memory, cache behavior, and export throughput on target Android devices before optimizing.

## Direction-change log
Record every meaningful product-direction change or clarification in this README in the same commit as the implementation/documentation change.
- **2026-12-29:** CapCut-inspired workspace/UX with an independently implemented AbsentMotion-inspired rendering architecture; preview responsiveness and high-quality final export are separate operating modes over the same project model.
- **2026-12-29:** The app now opens to a dedicated Home Screen with project creation and recent-project reopening. The supplied purple FL/play logo replaces the previous launcher icon and is reused in the Home Screen identity.
- **2026-12-29:** Replace the mislabeled/invalid launcher asset with a freshly encoded 384×384 PNG derived from the user's re-uploaded logo. The committed image uses a standard indexed-color PNG structure without embedded profile metadata; chunk CRCs, IEND termination, and the compressed IDAT stream were validated before commit.
- **2026-12-30:** Phase 3 starts with a CapCut-familiar, model-driven timeline. Clip selection/move/split/trim/delete, track creation/rename/reordering, inspector controls, undo/redo, autosave, and continuous two-finger timeline zoom operate on the shared project model. Timeline items remain placeholders until Phase 2 media import.

## Current phase
**Phase 0 complete:** CI passed formatting, analysis, widget tests, Android debug APK build, and artifact upload ([run 52522500868](https://github.com/whyuu19/Flutter-Frame/actions/runs/52522500868)).

**Phase 1 implementation:** serializable project models, integer-frame timebase, deterministic frame evaluation, source-range validation, and a filesystem repository are implemented. The repository writes JSON documents through a temporary file and same-directory rename, validates project relationships, and supports load/list/delete. The app opens to a dedicated Home Screen with a branded project-creation panel and a recent-project list. New projects are saved before entering the editor, and existing projects can be reopened from Home. The editor retains New / Save / Open actions backed by the application documents directory; widget tests exercise the Home creation flow and editor New/Save/Open flows against an in-memory storage contract; filesystem persistence is covered separately by repository tests. Schema version 1 is explicitly rejected when unknown; any future schema version must add a version-to-version migration before being accepted. Target-device process-restart verification remains a manual acceptance check. Real media import, playback, rendering, and export are not implemented.

- Android launcher icon: the supplied purple FL/play artwork at `assets/app_icon.png`; CI generates Android launcher resources from this asset. The same asset is displayed on Home.

**Phase 3 — Initial implementation in progress:** the editor now uses the persisted `EditorProject` model for timeline state. Clip select/move/split/delete, start/end trim controls, track add/rename/reorder, inspector sheet, undo/redo, debounced autosave, toolbar zoom, and continuous pinch-to-zoom (50%–400%) are implemented. Clips shown by the starter composition are placeholders, not imported media. Media import remains a Phase 2 dependency for real source clips; playback/decoding and rendering remain later phases.

## Initial architecture
- **Presentation:** Flutter UI for preview, timeline, track/layer controls, and tool panels.
- **Domain:** versioned project, track, clip, asset-reference, transform, and integer-frame timebase models.
- **Data:** filesystem project repository with JSON save/load/list/delete and temporary-file replacement.
- **Rendering (later phase):** isolated renderer interface so preview and export backends can evolve independently.
- **Export (later phase):** background rendering, progress reporting, and device capability checks.

See [the AbsentMotion architecture audit](docs/ABSENTMOTION_ARCHITECTURE_AUDIT.md) for research notes and verification caveats.

## Development
Requires Flutter stable and Dart 3. Run:
\`\`\`sh
flutter pub get
flutter analyze
flutter test
flutter run
\`\`\`

## Roadmap
See [docs/ROADMAP.md](docs/ROADMAP.md) for goals, implementation tasks, exit criteria, current status, and dependency map. A phase is not complete until its exit criteria are demonstrated.

No cloud API key is required for the initial editor shell.
