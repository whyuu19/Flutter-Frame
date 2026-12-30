# Phase 7 — Audio and Export Pipeline

**Status: ACTIVE — deterministic foundations implemented; Android media integration and device acceptance remain open.**

## Subphases

| Subphase | Scope | Exit evidence |
|---|---|---|
| P7.0 | Audit project model, frame timebase, media metadata, effects, and Android codec boundaries. | Implementation/partial/missing inventory and stable contracts. |
| P7.1 | Audio timeline: source/timeline offsets, duration, gain, mute, fades, persistence. | Versioned migration and timeline tests. |
| P7.2 | Audio controls: volume, mute, fades, keyframe-compatible semantics. | Deterministic evaluation and UI tests. |
| P7.3 | Audio playback/mixing: decode, resample, multi-track mix, Preview sync, bounded PCM. | Android decoder/mixer adapter and sync tests. |
| P7.4 | Export profiles: dimensions, rational FPS, bitrate, codecs, sample rate, capability policy. | Validated profile selection and fallback. |
| P7.5 | Frame pipeline: project evaluation, composition, transforms, transitions, effects. | Renderer consumes canonical project definitions. |
| P7.6 | Encoding: hardware/software video and AAC encoding with timestamp preservation. | Android encoder adapters and fallback tests. |
| P7.7 | Muxing/orchestration: stream interleave, progress, cancellation, temporary output. | MP4 muxing lifecycle tests. |
| P7.8 | Output validation/cleanup: duration, streams, metadata, sync, errors, cleanup. | Output inspection and failure-path tests. |
| P7.9 | CI/device acceptance: long export, sync, lifecycle, thermal/memory, lower-memory checks. | Xiaomi 12 and lower-memory Android evidence. |

## Initial summit implementation

- ExportProfile validates even dimensions, rational FPS, bounded bitrates, supported sample rates, and mono/stereo output.
- ExportFrameClock derives frame timestamps and duration from integer frame indices and rational FPS.
- AudioClipMixSettings evaluates clip-local gain, mute, fade-in, and fade-out.
- AudioPcmMixer performs deterministic interleaved PCM summing, fades, peak clamping, and bounded output allocation.
- ExportCancellationToken and ExportPipelinePlan establish cancellation and immutable job timing/profile contracts.
- Automated tests cover validation, rational timestamps, envelopes, mixing, bounds, cancellation, and duration.

## Explicitly not implemented

This is a reusable foundation, not production export. It does not yet persist audio settings in TimelineClip or migrate the project schema; decode/resample imported audio; synchronize Preview audio; render full scene/effects/transitions through the native renderer; configure Android MediaCodec/AAC encoders or MP4 MediaMuxer; provide export UI/progress/output destination; validate a produced file; or establish device performance and codec compatibility.

The PCM mixer accepts already-decoded PCM. It is not a decoder or streaming native mixer. Future adapters must process bounded chunks rather than allocate whole-project PCM.

## Engineering constraints

1. Use canonical integer-frame/rational-FPS timebase for video timestamps.
2. Convert audio positions to sample coordinates with explicit sample rate and deterministic rounding.
3. Keep decode, mix, render, encode, and mux off the UI thread.
4. Bound decoded PCM, frame queues, encoder input, and temporary storage.
5. Preserve source PTS and monotonic output timestamps.
6. Cancellation must stop upstream work, release resources, and avoid leaving a seemingly complete partial output.
7. Share canonical project/effect definitions between Preview and Export.
8. Capability-check hardware codecs and define explicit fallback behavior.
9. Keep device acceptance open until long exports and synchronization are verified.

## Acceptance gates

- P7.0–P7.2: domain model and persisted audio controls.
- P7.3: streaming decode/mix and Preview audio synchronization.
- P7.4–P7.8: production frame, encode, mux, cancellation, and output validation pipeline.
- P7.9: automated regression plus physical-device acceptance.

No production export or full Phase 7 completion is claimed by this foundation commit.


CI correction note: workflow run #390 exposed an incorrect fade-out envelope at the beginning of the fade window and exact-equality assertions against Float32 PCM. Fade-out now spans the requested number of samples/frames down to zero on the final one; PCM assertions use a small numeric tolerance.