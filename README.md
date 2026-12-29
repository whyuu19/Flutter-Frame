# Flutter Frame

A mobile-first, keyframe-capable video and motion editor built with Flutter.

## Product direction

**Workspace and UX:** CapCut-inspired. The mobile editing workspace should feel familiar and efficient, with a preview canvas, multi-track timeline, media browser, effects, text, animation/keyframe controls, adjustments, and export controls.

**Rendering engine:** AbsentMotion-inspired at the architectural level, implemented independently. We can study general engineering patterns such as frame scheduling, effect graphs, GPU resource management, caching, and preview/export separation, but must not copy proprietary source code, assets, or branding.

The product decision is to combine a familiar CapCut-like editing workflow with a separately engineered rendering core. UI inspiration does not dictate the engine implementation.

### Rendering principles

- Use one shared project/composition model for editing, preview, and export.
- Keep interactive preview responsive during scrubbing and playback.
- Give final export a separate quality/resource policy so it can render more carefully without making the editor UI unresponsive.
- Build the renderer behind clear interfaces so GPU backends and fallback paths can evolve independently.
- Profile frame time, memory, cache behavior, and export throughput on target Android devices before optimizing.

## Direction-change log

Record every meaningful product-direction change or clarification in this README in the same commit as the implementation/documentation change. Keep the latest decision in **Product direction** and add dated entries here so future work does not silently drift.

- **2026-12-29:** Confirmed the product split: CapCut-inspired workspace/UX, with an independently implemented AbsentMotion-inspired rendering architecture. Preview responsiveness and high-quality final export are separate operating modes over the same project model.

## Current phase

This repository starts with the application shell and editor interaction model. It is **not yet a production rendering engine**. Phase 0 now includes a starter widget test, `.gitignore`, a reusable Android platform bootstrap script, and GitHub Actions checks for formatting, analysis, tests, and a debug APK build. CI generates the Android host scaffold from Flutter stable before building; a successful run is still required. See [the roadmap](docs/ROADMAP.md) for current status and exit criteria.

### Initial architecture

- **Presentation:** Flutter UI for preview, timeline, track/layer controls, and tool panels.
- **Project model:** serializable composition, layer, clip, and keyframe data.
- **Timeline:** time-based navigation and selection, designed to support multiple tracks.
- **Rendering (next phase):** isolated renderer interface so preview and export backends can evolve independently.
- **Export (next phase):** background rendering, progress reporting, and device capability checks.

See [the AbsentMotion architecture audit](docs/ABSENTMOTION_ARCHITECTURE_AUDIT.md) for research notes and verification caveats.

## Development

Requires Flutter stable and Dart 3. Run:

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

## Roadmap

Development is organized into dependency-ordered phases: build baseline, project model/timebase, media import, editing workspace, playback/frame scheduling, animation/effect graph, native renderer/GPU resource management, audio/export, and stabilization.

See [docs/ROADMAP.md](docs/ROADMAP.md) for goals, implementation tasks, exit criteria, current status, and the dependency map. A phase is not marked complete until its exit criteria are demonstrated.


No cloud API key is required for the initial editor shell.
