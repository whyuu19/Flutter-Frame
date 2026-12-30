import 'dart:typed_data';

enum ExportVideoCodec { h264, hevc }
enum ExportAudioCodec { aac }

class ExportProfile {
  const ExportProfile({
    required this.width, required this.height,
    required this.frameRateNumerator, this.frameRateDenominator = 1,
    this.videoBitrate = 8000000, this.videoCodec = ExportVideoCodec.h264,
    this.audioCodec = ExportAudioCodec.aac, this.audioSampleRate = 48000,
    this.audioChannels = 2, this.audioBitrate = 192000,
  });
  final int width, height, frameRateNumerator, frameRateDenominator;
  final int videoBitrate, audioSampleRate, audioChannels, audioBitrate;
  final ExportVideoCodec videoCodec;
  final ExportAudioCodec audioCodec;

  List<String> validate() {
    final errors = <String>[];
    if (width < 2 || height < 2 || width.isOdd || height.isOdd) {
      errors.add('Export dimensions must be positive even values.');
    }
    if (frameRateNumerator <= 0 || frameRateDenominator <= 0) {
      errors.add('Export frame rate must be positive.');
    }
    if (videoBitrate < 250000 || videoBitrate > 100000000) {
      errors.add('Video bitrate must be between 250 kbps and 100 Mbps.');
    }
    if (audioSampleRate != 44100 && audioSampleRate != 48000) {
      errors.add('Audio sample rate must be 44100 or 48000 Hz.');
    }
    if (audioChannels < 1 || audioChannels > 2) {
      errors.add('Audio output must be mono or stereo.');
    }
    if (audioBitrate < 32000 || audioBitrate > 512000) {
      errors.add('Audio bitrate must be between 32 and 512 kbps.');
    }
    return List.unmodifiable(errors);
  }
}

class ExportFrameClock {
  const ExportFrameClock({
    required this.frameRateNumerator, required this.frameRateDenominator,
  });
  final int frameRateNumerator, frameRateDenominator;

  int timestampUs(int frameIndex) {
    if (frameIndex < 0 || frameRateNumerator <= 0 ||
        frameRateDenominator <= 0) {
      throw ArgumentError('Invalid frame index or rational frame rate.');
    }
    return frameIndex * frameRateDenominator *
        Duration.microsecondsPerSecond ~/ frameRateNumerator;
  }

  int durationUs(int frameCount) {
    if (frameCount < 0) throw ArgumentError.value(frameCount, 'frameCount');
    return timestampUs(frameCount);
  }
}

class AudioClipMixSettings {
  const AudioClipMixSettings({
    required this.startFrame, required this.durationFrames,
    this.sourceInFrame = 0, this.gain = 1, this.muted = false,
    this.fadeInFrames = 0, this.fadeOutFrames = 0,
  });
  final int startFrame, durationFrames, sourceInFrame;
  final double gain;
  final bool muted;
  final int fadeInFrames, fadeOutFrames;

  List<String> validate() {
    final errors = <String>[];
    if (startFrame < 0 || sourceInFrame < 0 || durationFrames <= 0) {
      errors.add('Audio clip frame bounds are invalid.');
    }
    if (!gain.isFinite || gain < 0 || gain > 4) {
      errors.add('Audio gain must be finite and between 0 and 4.');
    }
    if (fadeInFrames < 0 || fadeOutFrames < 0 ||
        fadeInFrames > durationFrames || fadeOutFrames > durationFrames) {
      errors.add('Audio fade lengths must fit within the clip.');
    }
    return List.unmodifiable(errors);
  }

  double gainAtLocalFrame(int frame) {
    final errors = validate();
    if (errors.isNotEmpty) throw StateError(errors.join(' '));
    if (frame < 0 || frame >= durationFrames || muted) return 0;
    var envelope = 1.0;
    if (fadeInFrames > 0 && frame < fadeInFrames) {
      envelope = (frame + 1) / fadeInFrames;
    }
    if (fadeOutFrames > 0) {
      final remaining = durationFrames - frame;
      if (remaining <= fadeOutFrames) {
        final fade = fadeOutFrames == 1
            ? 0.0
            : (remaining - 1) / (fadeOutFrames - 1);
        if (fade < envelope) envelope = fade;
      }
    }
    return gain * envelope;
  }
}

class PcmAudioSegment {
  const PcmAudioSegment({
    required this.startSample, required this.samples, this.gain = 1,
    this.muted = false, this.fadeInSamples = 0, this.fadeOutSamples = 0,
  });
  final int startSample;
  final Float32List samples;
  final double gain;
  final bool muted;
  final int fadeInSamples, fadeOutSamples;
}

class AudioPcmMixer {
  const AudioPcmMixer({this.maxOutputSamples = 1 << 20});
  final int maxOutputSamples;

  Float32List mix({
    required List<PcmAudioSegment> segments,
    required int outputSampleCount,
    required int channels,
  }) {
    if (outputSampleCount < 0 || outputSampleCount > maxOutputSamples ||
        channels < 1 || channels > 2) {
      throw ArgumentError('PCM output exceeds supported bounds.');
    }
    final output = Float32List(outputSampleCount * channels);
    for (final segment in segments) {
      if (segment.startSample < 0 || !segment.gain.isFinite ||
          segment.gain < 0 || segment.fadeInSamples < 0 ||
          segment.fadeOutSamples < 0 ||
          segment.samples.length % channels != 0) {
        throw ArgumentError('Invalid PCM segment.');
      }
      final segmentFrames = segment.samples.length ~/ channels;
      if (segment.fadeInSamples > segmentFrames ||
          segment.fadeOutSamples > segmentFrames) {
        throw ArgumentError('PCM fade exceeds segment duration.');
      }
      for (var frame = 0; frame < segmentFrames; frame++) {
        final destination = segment.startSample + frame;
        if (destination >= outputSampleCount) break;
        var envelope = segment.muted ? 0.0 : segment.gain;
        if (segment.fadeInSamples > 0 && frame < segment.fadeInSamples) {
          envelope *= (frame + 1) / segment.fadeInSamples;
        }
        if (segment.fadeOutSamples > 0) {
          final remaining = segmentFrames - frame;
          if (remaining <= segment.fadeOutSamples) {
            envelope *= segment.fadeOutSamples == 1
                ? 0.0
                : (remaining - 1) / (segment.fadeOutSamples - 1);
          }
        }
        for (var channel = 0; channel < channels; channel++) {
          final sample = segment.samples[frame * channels + channel];
          if (!sample.isFinite) {
            throw ArgumentError('PCM samples must be finite.');
          }
          final index = destination * channels + channel;
          output[index] += sample * envelope;
        }
      }
    }
    for (var index = 0; index < output.length; index++) {
      output[index] = output[index].clamp(-1.0, 1.0).toDouble();
    }
    return output;
  }
}

class ExportCancellationToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
  void throwIfCancelled() {
    if (_cancelled) throw const ExportCancelledException();
  }
}

class ExportCancelledException implements Exception {
  const ExportCancelledException();
  @override
  String toString() => 'Export was cancelled.';
}

class ExportPipelinePlan {
  const ExportPipelinePlan({
    required this.durationFrames, required this.profile,
  });
  final int durationFrames;
  final ExportProfile profile;

  List<String> validate() {
    final errors = <String>[...profile.validate()];
    if (durationFrames <= 0) errors.add('Export duration must be positive.');
    return List.unmodifiable(errors);
  }

  ExportFrameClock get clock => ExportFrameClock(
    frameRateNumerator: profile.frameRateNumerator,
    frameRateDenominator: profile.frameRateDenominator,
  );
  int get expectedDurationUs => clock.durationUs(durationFrames);
}
