# Flutter Frame

A mobile-first video and motion editor built with Flutter.

## Product direction

**Workspace and UX:** CapCut-inspired mobile editing workflow: preview, multi-track timeline, media library/import, effects, text, animation/keyframe controls, adjustments, and export.

**Rendering engine:** independently implemented AbsentMotion-inspired architecture. Study general engineering patterns such as frame scheduling, effect graphs, GPU resource management, caching, and preview/export separation; do not copy proprietary source code, assets, or branding.

Use one shared project model for editing, preview, and export. Keep interactive preview responsive and apply a separate quality/resource policy to final export.

## Direction-change log

Record every meaningful product-direction change or clarification in this README in the same commit as the implementation/documentation change.

- **2026-12-29:** CapCut-inspired workspace/UX with an independently implemented AbsentMotion-inspired rendering architecture; preview responsiveness and high-quality final export are separate operating modes over the same project model.
- **2026-12-29:** The app opens to a dedicated Home Screen with project creation and recent-project reopening. The supplied purple FL/play logo is used for the launcher icon and Home identity.
- **2026-12-29:** The launcher icon was re-encoded as a validated PNG derived from the user's re-uploaded artwork.
- **2026-12-30:** Phase 3 began ahead of Phase 2 completion using a model-driven placeholder timeline. Track reorder and continuous pinch zoom were added and covered by CI.
- **2026-12-30:** User feedback backlog for the next Phase 3 UX pass: synchronize ruler labels/ticks with zoom; allow track reordering by long-pressing the track row itself instead of a separate handle; reduce/collapse track-name header width; move keyframe controls beside the playhead; add brief haptic feedback at drag start; build a contextual editing toolbar; and implement editable text content instead of creating an empty text track.
- **2026-12-30:** User explicitly directed that Phase 2 must be completed before continuing Phase 3 refinement. Phase 3 UX feedback remains preserved as backlog. The media picker now supports multiple selections in one session, and schema-v1 migration plus imported-metadata persistence have dedicated tests.
- **2026-12-30:** Resume Phase 2 before expanding Phase 3: import video, image, and audio into an app-private project media library, persist metadata/thumbnail references, and make imported assets placeable on the model-driven timeline. Keep the Phase 3 UX backlog intact; do not treat it as Phase 2 scope.

## Current phase

**Phase 0 — Build foundation:** complete. CI format/analyze/test/debug APK/artifact flow is in place.

**Phase 1 — Project model and timebase:** implementation complete; target-device process-restart persistence check remains pending.

**Current priority: Phase 2 — Media library and import.** Phase 3 feature expansion is paused until Phase 2 exit criteria are met. The intended workflow uses the Android system document picker, copies selected media into app-private storage, extracts available metadata/thumbnails, persists asset references in the project, and places chosen assets onto the timeline. Broad shared-storage permissions are intentionally avoided.

**Phase 3 — Editing workspace:** initial model-driven foundation is implemented (clip select/move/split/trim/delete, track add/rename/reorder, undo/redo, autosave, toolbar zoom, pinch zoom). It remains in progress. User-requested UX backlog is recorded above and in `docs/ROADMAP.md`.

Real playback/decoding, native rendering, effect graph, keyframes, audio mixing, and export remain later work.

## Initial architecture

- **Presentation:** Flutter UI for preview, timeline, track/layer controls, media library, and tool panels.
- **Domain:** versioned project, track, clip, asset-reference, transform, and integer-frame timebase models.
- **Data:** filesystem project repository plus app-private imported media storage.
- **Rendering (later phase):** isolated renderer interface so preview and export backends can evolve independently.
- **Export (later phase):** background rendering, progress reporting, and device capability checks.

See [the AbsentMotion architecture audit](docs/ABSENTMOTION_ARCHITECTURE_AUDIT.md) for research notes and verification caveats.

## Development

Requires Flutter stable and Dart 3.11 or newer.

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

## Roadmap

See [docs/ROADMAP.md](docs/ROADMAP.md) for phase goals, exit criteria, current status, and dependencies. A phase is not complete until its exit criteria are demonstrated.

## Legal and privacy documents

Before using Flutter Frame, review the following documents:
- [Terms of Service](TERMS_OF_SERVICE.md)
- [Privacy Policy](PRIVACY_POLICY.md)
- [Legal Disclaimer](DISCLAIMER.md)

**Developer:** Fluttershy (Independent / Solo Developer)  
**Contact:** fluttershygithub@gmail.com  
**GitHub:** https://github.com/whyuu19

## Roadmap at a glance

Flutter-Frame has **9 phases total (Phase 0 through Phase 8)**:

| Phase | Focus | Current status |
|---|---|---|
| 0 | Repository and build baseline | Complete |
| 1 | Project model and timebase | Implementation complete; target-device acceptance pending |
| 2 | Media library and import | Active priority; implementation, CI test diagnosis, and device verification remain |
| 3 | CapCut-inspired editing workspace | Initial implementation in progress; refinement backlog preserved |
| 4 | Playback and frame scheduling | Not started |
| 5 | Animation and effect graph | Not started |
| 6 | Native renderer and GPU resource management | Not started |
| 7 | Audio and export pipeline | Not started |
| 8 | Stabilization and performance | Not started |

**Current execution order:** finish Phase 2 exit criteria first, then resume Phase 3 refinement, followed by Phases 4–8. Phase 3 work already present must be preserved; its refinement is paused, not discarded. See [the full roadmap](docs/ROADMAP.md) for scope, exit criteria, dependencies, and backlog.

### Current keyboard responsiveness investigation

A shared project-name dialog now manages its FocusNode explicitly and requests focus after its first frame, replacing implicit autofocus in the Home Screen Create Project and Editor New Composition flows. A widget assertion checks that the field receives focus. This is an initial, unverified responsiveness improvement: CI and real Android keyboard timing/position behavior must be checked before calling the issue fixed. It does not change the overall Phase 2 priority.