# Flutter Frame

A mobile-first, keyframe-capable video and motion editor built with Flutter.

## Current phase

This repository starts with the application shell and editor interaction model. It is **not yet a production rendering engine**.

### Initial architecture
- **Presentation:** Flutter UI for preview, timeline, track/layer controls, and tool panels.
- **Project model:** serializable composition, layer, clip, and keyframe data.
- **Timeline:** time-based navigation and selection, designed to support multiple tracks.
- **Rendering (next phase):** isolated renderer interface so preview and export backends can evolve independently.
- **Export (next phase):** background rendering, progress reporting, and device capability checks.

## Development
Requires Flutter stable and Dart 3. Run:

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

## Roadmap
1. Editor shell and editable timeline.
2. Project/layer/keyframe model and persistence.
3. Real media import and playback preview.
4. Effects and keyframe interpolation.
5. Rendering and export pipeline.
6. Performance profiling and device-specific optimization.

No cloud API key is required for the initial editor shell.
