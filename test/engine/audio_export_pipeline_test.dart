import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/engine/audio_export_pipeline.dart';

void main() {
  test('validates export profiles', () {
    const valid = ExportProfile(
      width: 1920, height: 1080,
      frameRateNumerator: 30000, frameRateDenominator: 1001,
    );
    expect(valid.validate(), isEmpty);
    const invalid = ExportProfile(
      width: 1919, height: 1080, frameRateNumerator: 30,
      audioSampleRate: 32000, audioChannels: 8,
    );
    expect(invalid.validate(), isNotEmpty);
  });

  test('frame clock uses rational integer timestamps', () {
    const clock = ExportFrameClock(
      frameRateNumerator: 30000, frameRateDenominator: 1001,
    );
    expect(clock.timestampUs(0), 0);
    expect(clock.timestampUs(30000), 1001000000);
    expect(() => clock.timestampUs(-1), throwsArgumentError);
  });

  test('audio envelope evaluates gain, mute, and fades', () {
    const clip = AudioClipMixSettings(
      startFrame: 10, durationFrames: 10, gain: 2,
      fadeInFrames: 2, fadeOutFrames: 2,
    );
    expect(clip.validate(), isEmpty);
    expect(clip.gainAtLocalFrame(0), 1);
    expect(clip.gainAtLocalFrame(1), 2);
    expect(clip.gainAtLocalFrame(8), 1);
    expect(clip.gainAtLocalFrame(9), 0);
    expect(clip.gainAtLocalFrame(10), 0);
  });

  test('PCM mixer sums overlaps, fades, and clamps peaks', () {
    const mixer = AudioPcmMixer(maxOutputSamples: 32);
    final mixed = mixer.mix(
      channels: 1, outputSampleCount: 3,
      segments: [
        PcmAudioSegment(startSample: 0,
          samples: Float32List.fromList([0.7, 0.2, -0.5])),
        PcmAudioSegment(startSample: 1,
          samples: Float32List.fromList([0.6, -0.8])),
      ],
    );
    expect(mixed[0], closeTo(0.7, 1e-6));
    expect(mixed[1], closeTo(0.8, 1e-6));
    expect(mixed[2], closeTo(-1.0, 1e-6));
    final faded = mixer.mix(
      channels: 1, outputSampleCount: 3,
      segments: [PcmAudioSegment(startSample: 0,
        samples: Float32List.fromList([1, 1, 1]),
        fadeInSamples: 2, fadeOutSamples: 1)],
    );
    expect(faded.toList(), [0.5, 1, 0]);
  });

  test('mixer rejects unbounded output and malformed segments', () {
    const mixer = AudioPcmMixer(maxOutputSamples: 8);
    expect(() => mixer.mix(
      channels: 2, outputSampleCount: 9, segments: const [],
    ), throwsArgumentError);
    expect(() => mixer.mix(
      channels: 2, outputSampleCount: 4,
      segments: [PcmAudioSegment(startSample: 0,
        samples: Float32List.fromList([0, 1, 2]))],
    ), throwsArgumentError);
  });

  test('export plan duration and cancellation are deterministic', () {
    const plan = ExportPipelinePlan(
      durationFrames: 30000,
      profile: ExportProfile(width: 1280, height: 720,
        frameRateNumerator: 30000, frameRateDenominator: 1001),
    );
    expect(plan.validate(), isEmpty);
    expect(plan.expectedDurationUs, 1001000000);
    final token = ExportCancellationToken();
    expect(token.isCancelled, isFalse);
    token.cancel();
    expect(token.isCancelled, isTrue);
    expect(token.throwIfCancelled, throwsA(isA<ExportCancelledException>()));
  });
}
