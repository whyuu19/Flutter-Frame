# Phase 4 — Playback and Frame Scheduling Design

> Status: active, architecture/audit kickoff (2026-12-30). Phase 3 is passed for the current checkpoint, not final/permanently closed.
> Scope: deterministic video preview playback and frame scheduling. Audio mixing/export, keyframe/effect evaluation, and a custom native/GPU renderer are later phases.

## 1. Current repository audit

The current codebase has useful timeline foundations:
- `FrameTime` stores non-negative integer frames and converts using a rational frame rate.
- `AssetReference` persists media URI, kind, duration/metadata, and thumbnail URI.
- `TimelineClip` stores timeline start/duration and `sourceInFrame`.
- The editor has a playhead frame and transport layout.

The following Phase 4 systems are **not implemented yet**:
- playback controller/service and explicit lifecycle state;
- immutable frame request/result contracts;
- monotonic playback clock and deterministic scheduler;
- asynchronous decoder/frame-provider interface;
- cancellation and stale-result/generation protection;
- bounded in-flight requests and directional prefetch;
- playback metrics and memory accounting;
- real decoded-frame presentation in Preview.

The Play transport control is currently disabled with the tooltip `Playback not implemented`. Timeline navigation/scrubbing is not playback.

## 2. Core invariants

1. Project time is integer frames with the project's rational frame rate; do not use floating-point seconds as the canonical timeline position.
2. Timeline-to-source mapping must account for clip start, source-in offset, source duration, and clip bounds.
3. The current playhead frame always has priority over prefetch.
4. Every asynchronous request belongs to a playback/project generation. A result from an obsolete generation or superseded request must never replace the current Preview frame.
5. Cancellation is best-effort for underlying decode work; stale-result rejection is mandatory even when a decoder cannot cancel.
6. Limit pending/in-flight decode work and prefetch memory explicitly.
7. Widgets dispatch commands and render state; services own scheduling and decode coordination.
8. Decoder and renderer implementations remain replaceable. Phase 4 must not force a specific Phase 6 native/GPU backend.
9. Dispose decoder resources and cancel outstanding work on stop, project replacement, editor disposal, and app lifecycle changes.
10. Measure actual target-device behavior before tuning prefetch/cache budgets.

## 3. Proposed component boundaries

- `PlaybackController`: public commands (play, pause, stop, seek, set rate), state stream/snapshot, end-of-composition behavior.
- `PlaybackClock`: monotonic-time source used to derive frame deadlines; injectable for deterministic tests.
- `FrameScheduler`: maps playback deadlines to integer frame requests; bounds concurrency and prioritizes the current frame.
- `FrameProvider`: asynchronous contract that returns a decoded frame for a source asset and source frame index, with explicit disposal/ownership.
- `FrameRequest`: immutable request identity with project/session generation, sequence, target timeline frame, source asset/frame, and preview dimensions/quality.
- `FrameResult`: request identity plus frame payload, decode timing, and byte estimate; the ownership contract must say who disposes it.
- `PlaybackMetrics`: bounded counters and rolling latency samples for requested, presented, dropped, stale, cancelled, prefetch-hit/miss, queue depth, and resident bytes.

These names are conceptual contracts, not a demand to create every class in one commit. Keep APIs small and test-driven.

## 4. Scheduling and stale-result rules

- Use a monotonic clock (not wall-clock time) to calculate expected frame deadlines.
- For a project frame rate (N/D), frame (f)'s presentation deadline is derived from the playback anchor and (f × D/N); avoid accumulating rounded per-frame durations.
- On seek, stop, project switch, or disposal: increment generation, clear obsolete queued work, cancel what can be cancelled, and reject any late completion from the old generation.
- If decode requests complete out of order, present only the newest valid request appropriate to the current playback position.
- Keep in-flight count and queued requests bounded. A new playhead request may evict lower-priority prefetch.
- Prefetch follows playback direction and is cancelled/reprioritized immediately after a seek or direction change.
- Define end-of-composition behavior explicitly: present the last valid frame, then pause at the composition boundary.

## 5. Source mapping

For a clip active at timeline frame (t):
- clip-local frame = (t - clip.startFrame);
- source frame = (clip.sourceInFrame + clipLocalFrame), subject to source bounds and any later retiming model.
- Resolve overlapping visible clips according to the existing track/layer order, but do not implement Phase 5 effect/keyframe evaluation in this phase.

Before implementing, inspect the exact project model's frame-rate and clip-bound semantics and add tests for boundary frames.

## 6. Decoder strategy

Start with an interface and fake provider for deterministic unit tests. Then evaluate Android-compatible decoding options against:
- ability to request/seek a specific source frame;
- reliable timestamps and frame-rate behavior;
- memory ownership and release;
- cancellation/close semantics;
- supported codecs on target Android versions;
- Flutter texture/preview integration and UI-thread safety;
- maintenance and dependency footprint.

Do not claim real playback until a real imported video is decoded and shown in Preview on an Android device. A generated color frame or fake provider is only a scheduler test fixture.

## 7. Metrics and resource limits

Record requested/presented/dropped/stale/cancelled counts, decode latency, deadline lateness, queue depth, prefetch hits/misses, and estimated resident frame bytes. Keep rolling samples bounded. Begin with conservative configurable limits; tune only after measurements on the target phone. Do not copy cache or ahead-frame constants from the AbsentMotion notes.

## 8. Verification matrix

### Automated
- rational frame-rate deadline math, including 24, 25, 30, 60, and 30000/1001;
- timeline/source mapping and clip boundary behavior;
- play/pause/stop/seek state transitions and idempotent disposal;
- out-of-order decode completion and stale-result rejection;
- cancellation on rapid seek, project switch, and stop;
- bounded queue and prefetch eviction/priority;
- decode error, missing source, and provider disposal;
- metrics counters and bounded latency samples.

### Android device
- play/pause/resume imported video;
- seek and continuous scrub without old frames flashing back;
- composition/clip end behavior;
- background/foreground and screen lifecycle;
- switching projects while playback work is pending;
- repeated open/close and memory/resource release;
- UI responsiveness while decoding.

## 9. Explicit exclusions

- Keyframe engine and effect graph: Phase 5.
- Custom native renderer/GPU resource manager: Phase 6.
- Audio mixing and export: Phase 7.
- Final performance certification and broad stabilization: Phase 8.

## 10. Decision log

- **2026-12-30:** Phase 3 accepted as passed for the current checkpoint, not final/permanently closed. Phase 4 kickoff authorized. The first source audit found timeline/timebase/media metadata foundations but no playback service, scheduler, decoder contract, cancellation/stale-frame protection, prefetch, metrics, or real playback integration. Phase 4 begins with contracts and deterministic scheduling before Android decoder integration.
