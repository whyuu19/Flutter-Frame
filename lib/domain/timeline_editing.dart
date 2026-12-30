import '../domain/project_model.dart';

int mathMin(int a, int b) => a < b ? a : b;
int mathMax(int a, int b) => a > b ? a : b;

/// Pure, immutable timeline operations. All positions are integer frames.
class TimelineEditing {
  static EditorProject moveClip(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required int startFrame,
  }) {
    return _mapClip(project, trackId, clipId, (clip) {
      final maxStart = project.durationFrames - clip.durationFrames;
      final start = startFrame.clamp(0, maxStart).toInt();
      return _copyClip(clip, startFrame: start);
    });
  }

  /// Moves exactly one clip into an adjacent track, leaving sibling clips behind.
  static EditorProject moveClipToNewTrack(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required String newTrackId,
    required String newTrackName,
    bool insertAbove = true,
  }) {
    final sourceIndex =
        project.tracks.indexWhere((track) => track.id == trackId);
    if (sourceIndex < 0 ||
        newTrackId.trim().isEmpty ||
        newTrackName.trim().isEmpty ||
        project.tracks.any((track) => track.id == newTrackId)) {
      return project;
    }
    final source = project.tracks[sourceIndex];
    final clipIndex = source.clips.indexWhere((clip) => clip.id == clipId);
    if (clipIndex < 0) return project;

    final movedClip = source.clips[clipIndex];
    final remaining = [...source.clips]..removeAt(clipIndex);
    final updatedSource = _copyTrack(source, clips: remaining);
    final layer = TimelineTrack(
      id: newTrackId,
      name: newTrackName.trim(),
      kind: source.kind,
      visible: source.visible,
      muted: source.muted,
      clips: [movedClip],
    );
    final tracks = [...project.tracks];
    tracks[sourceIndex] = updatedSource;
    tracks.insert(insertAbove ? sourceIndex : sourceIndex + 1, layer);
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      tracks: tracks,
      assets: project.assets,
    );
  }

  /// Trims or extends the leading edge. Positive deltas remove source frames;
  /// negative deltas extend only when both timeline and source headroom exist.
  static EditorProject trimClipStart(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required int deltaFrames,
  }) {
    return _mapClip(project, trackId, clipId, (clip) {
      final minimumDelta = -clip.startFrame;
      final maximumDelta = clip.durationFrames - 1;
      final delta = deltaFrames.clamp(minimumDelta, maximumDelta).toInt();

      // Generated clips have no source headroom to preserve, so their leading
      // edge can extend back to frame zero. Imported temporal media is limited
      // by its source in-point and must never acquire a negative source frame.
      final sourceBacked = clip.assetId != null;
      final sourceDelta = sourceBacked
          ? delta.clamp(-clip.sourceInFrame, maximumDelta).toInt()
          : delta;
      final actualDelta =
          sourceDelta.clamp(minimumDelta, maximumDelta).toInt();
      return _copyClip(
        clip,
        startFrame: clip.startFrame + actualDelta,
        durationFrames: clip.durationFrames - actualDelta,
        sourceInFrame: sourceBacked
            ? clip.sourceInFrame + actualDelta
            : clip.sourceInFrame,
      );
    });
  }

  static EditorProject trimClipEnd(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required int durationDeltaFrames,
  }) {
    final track = project.tracks.firstWhere(
      (item) => item.id == trackId,
      orElse: () => const TimelineTrack(
        id: '',
        name: '',
        kind: TrackKind.video,
      ),
    );
    if (track.id.isEmpty) return project;
    final clip = track.clips.firstWhere(
      (item) => item.id == clipId,
      orElse: () => const TimelineClip(
        id: '',
        startFrame: 0,
        durationFrames: 0,
      ),
    );
    if (clip.id.isEmpty) return project;

    var maxDuration = project.durationFrames - clip.startFrame;
    AssetReference? sourceAsset;
    for (final asset in project.assets) {
      if (asset.id == clip.assetId) {
        sourceAsset = asset;
        break;
      }
    }
    if (sourceAsset?.durationFrames != null) {
      maxDuration = sourceAsset!.durationFrames! - clip.sourceInFrame;
    } else if (clip.assetId == null ||
        sourceAsset?.kind == TrackKind.image) {
      // Text, shape, adjustment, and still-image clips can extend the
      // composition itself. Their end drag grows the composition duration.
      maxDuration = clip.durationFrames + mathMax(0, durationDeltaFrames);
    }
    if (maxDuration < 1) return project;

    final duration = (clip.durationFrames + durationDeltaFrames)
        .clamp(1, maxDuration)
        .toInt();
    if (duration == clip.durationFrames) return project;
    final updated = _mapClip(
      project,
      trackId,
      clipId,
      (current) => _copyClip(current, durationFrames: duration),
    );
    final nextProjectDuration =
        mathMax(project.durationFrames, clip.startFrame + duration);
    if (nextProjectDuration == project.durationFrames) return updated;
    return EditorProject(
      id: updated.id,
      name: updated.name,
      width: updated.width,
      height: updated.height,
      frameRateNumerator: updated.frameRateNumerator,
      frameRateDenominator: updated.frameRateDenominator,
      durationFrames: nextProjectDuration,
      schemaVersion: updated.schemaVersion,
      tracks: updated.tracks,
      assets: updated.assets,
    );
  }

  /// Splits one clip into two adjacent clips at [splitFrame].
  static EditorProject? splitClip(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required int splitFrame,
    required String newClipId,
  }) {
    final trackIndex = project.tracks.indexWhere((track) => track.id == trackId);
    if (trackIndex < 0) return null;
    final track = project.tracks[trackIndex];
    final clipIndex = track.clips.indexWhere((clip) => clip.id == clipId);
    if (clipIndex < 0) return null;

    final clip = track.clips[clipIndex];
    if (splitFrame <= clip.startFrame || splitFrame >= clip.endFrame) {
      return null;
    }
    if (newClipId.trim().isEmpty ||
        project.tracks.any((item) => item.clips.any((c) => c.id == newClipId))) {
      return null;
    }

    final leftDuration = splitFrame - clip.startFrame;
    final left = _copyClip(clip, durationFrames: leftDuration);
    final right = TimelineClip(
      id: newClipId,
      startFrame: splitFrame,
      durationFrames: clip.durationFrames - leftDuration,
      assetId: clip.assetId,
      sourceInFrame: clip.sourceInFrame + leftDuration,
      transform: clip.transform,
      text: clip.text,
      effects: clip.effects,
    );

    final clips = [...track.clips]
      ..removeAt(clipIndex)
      ..insertAll(clipIndex, [left, right]);
    return _replaceTrack(project, trackIndex, _copyTrack(track, clips: clips));
  }

  static EditorProject deleteClip(
    EditorProject project, {
    required String trackId,
    required String clipId,
  }) {
    final trackIndex = project.tracks.indexWhere((track) => track.id == trackId);
    if (trackIndex < 0) return project;
    final track = project.tracks[trackIndex];
    final clips = track.clips.where((clip) => clip.id != clipId).toList();
    if (clips.length == track.clips.length) return project;
    return _replaceTrack(project, trackIndex, _copyTrack(track, clips: clips));
  }

  static EditorProject renameTrack(
    EditorProject project, {
    required String trackId,
    required String name,
  }) {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return project;
    final index = project.tracks.indexWhere((track) => track.id == trackId);
    if (index < 0) return project;
    return _replaceTrack(
      project,
      index,
      _copyTrack(project.tracks[index], name: cleanName),
    );
  }

  /// Moves a track to [newIndex] while preserving its clips and metadata.
  /// [newIndex] is the final index after removing the original entry.
  static EditorProject reorderTrack(
    EditorProject project, {
    required String trackId,
    required int newIndex,
  }) {
    final oldIndex = project.tracks.indexWhere((track) => track.id == trackId);
    if (oldIndex < 0 || project.tracks.length < 2) return project;
    final targetIndex = newIndex.clamp(0, project.tracks.length - 1).toInt();
    if (oldIndex == targetIndex) return project;

    final tracks = [...project.tracks];
    final moved = tracks.removeAt(oldIndex);
    tracks.insert(targetIndex, moved);
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      tracks: tracks,
      assets: project.assets,
    );
  }

  /// Removes one track and all of its timeline clips.
  /// Imported assets remain in the project media library for reuse.
  static EditorProject deleteTrack(
    EditorProject project, {
    required String trackId,
  }) {
    final tracks = project.tracks
        .where((track) => track.id != trackId)
        .toList();
    if (tracks.length == project.tracks.length) return project;
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      tracks: tracks,
      assets: project.assets,
    );
  }

  /// Adds imported media references to the project library without changing
  /// the timeline. Existing IDs are ignored to keep repeated imports safe.
  static EditorProject addAssetsToLibrary(
    EditorProject project,
    List<AssetReference> assets,
  ) {
    final knownIds = project.assets.map((asset) => asset.id).toSet();
    final additions = assets.where((asset) => knownIds.add(asset.id)).toList();
    if (additions.isEmpty) return project;
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      tracks: project.tracks,
      assets: [...project.assets, ...additions],
    );
  }

  /// Creates a new track and clip for one item already in the media library.
  /// Unknown image/audio durations use a short editable placeholder length.
  static EditorProject placeAssetOnTimeline(
    EditorProject project, {
    required String assetId,
    required String trackId,
    required String clipId,
    required int startFrame,
    required int fallbackDurationFrames,
  }) {
    final assetIndex = project.assets.indexWhere((asset) => asset.id == assetId);
    if (assetIndex < 0 ||
        trackId.trim().isEmpty ||
        clipId.trim().isEmpty ||
        project.tracks.any((track) => track.id == trackId) ||
        project.tracks.any((track) => track.clips.any((clip) => clip.id == clipId))) {
      return project;
    }
    final asset = project.assets[assetIndex];
    if (asset.kind != TrackKind.video &&
        asset.kind != TrackKind.image &&
        asset.kind != TrackKind.audio) {
      return project;
    }
    final start = startFrame < 0 ? 0 : startFrame;
    final duration = asset.durationFrames ?? fallbackDurationFrames;
    if (duration <= 0) return project;
    final nextDuration = project.durationFrames > start + duration
        ? project.durationFrames
        : start + duration;
    final name = asset.displayName?.trim().isNotEmpty == true
        ? asset.displayName!
        : asset.kind.name.toUpperCase();
    final track = TimelineTrack(
      id: trackId,
      name: name,
      kind: asset.kind,
      clips: [
        TimelineClip(
          id: clipId,
          startFrame: start,
          durationFrames: duration,
          assetId: asset.id,
        ),
      ],
    );
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: nextDuration,
      schemaVersion: project.schemaVersion,
      tracks: [...project.tracks, track],
      assets: project.assets,
    );
  }

  static EditorProject addTrack(
    EditorProject project, {
    required String trackId,
    required String name,
    required TrackKind kind,
    required TimelineClip initialClip,
  }) {
    if (trackId.trim().isEmpty ||
        project.tracks.any((track) => track.id == trackId) ||
        project.tracks.any((track) =>
            track.clips.any((clip) => clip.id == initialClip.id))) {
      return project;
    }
    final track = TimelineTrack(
      id: trackId,
      name: name,
      kind: kind,
      clips: [initialClip],
    );
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      tracks: [...project.tracks, track],
      assets: project.assets,
    );
  }

  static EditorProject updateClipTransform(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required TransformData transform,
  }) {
    return _mapClip(
      project,
      trackId,
      clipId,
      (clip) => _copyClip(clip, transform: transform),
    );
  }

  static EditorProject updateClipText(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required String text,
  }) {
    return _mapClip(
      project,
      trackId,
      clipId,
      (clip) => TimelineClip(
        id: clip.id,
        startFrame: clip.startFrame,
        durationFrames: clip.durationFrames,
        assetId: clip.assetId,
        sourceInFrame: clip.sourceInFrame,
        transform: clip.transform,
        text: text,
        effects: clip.effects,
      ),
    );
  }

  static EditorProject _mapClip(
    EditorProject project,
    String trackId,
    String clipId,
    TimelineClip Function(TimelineClip) update,
  ) {
    final trackIndex = project.tracks.indexWhere((track) => track.id == trackId);
    if (trackIndex < 0) return project;
    final track = project.tracks[trackIndex];
    var found = false;
    final clips = track.clips.map((clip) {
      if (clip.id != clipId) return clip;
      found = true;
      return update(clip);
    }).toList();
    if (!found) return project;
    return _replaceTrack(project, trackIndex, _copyTrack(track, clips: clips));
  }

  static EditorProject _replaceTrack(
    EditorProject project,
    int index,
    TimelineTrack replacement,
  ) {
    final tracks = [...project.tracks];
    tracks[index] = replacement;
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      tracks: tracks,
      assets: project.assets,
    );
  }
}

TimelineTrack _copyTrack(
  TimelineTrack track, {
  String? name,
  List<TimelineClip>? clips,
}) {
  return TimelineTrack(
    id: track.id,
    name: name ?? track.name,
    kind: track.kind,
    visible: track.visible,
    muted: track.muted,
    clips: clips ?? track.clips,
  );
}

TimelineClip _copyClip(
  TimelineClip clip, {
  int? startFrame,
  int? durationFrames,
  int? sourceInFrame,
  TransformData? transform,
  String? text,
}) {
  return TimelineClip(
    id: clip.id,
    startFrame: startFrame ?? clip.startFrame,
    durationFrames: durationFrames ?? clip.durationFrames,
    assetId: clip.assetId,
    sourceInFrame: sourceInFrame ?? clip.sourceInFrame,
    transform: transform ?? clip.transform,
    text: text ?? clip.text,
    effects: clip.effects,
  );
}
