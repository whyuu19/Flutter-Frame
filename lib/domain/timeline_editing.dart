import '../domain/project_model.dart';
import '../domain/animation_effect_model.dart';
import '../domain/clip_attribute_model.dart';

bool _isVisualTrackKind(TrackKind kind) => kind == TrackKind.video || kind == TrackKind.image || kind == TrackKind.text || kind == TrackKind.shape;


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
    final track = project.tracks
        .where((item) => item.id == trackId)
        .firstOrNull;
    if (track == null) return project;
    final clip = track.clips
        .where((item) => item.id == clipId)
        .firstOrNull;
    if (clip == null || track.locked || clip.locked) return project;

    // A clip stays inside the free interval bounded by its nearest neighbours.
    // This makes overlap impossible during horizontal drag, even when a caller
    // proposes a position that crosses another clip.
    var minimumStart = 0;
    var maximumStart = mathMax(0, project.durationFrames - clip.durationFrames);
    for (final other in track.clips) {
      if (other.id == clipId) continue;
      if (other.endFrame <= clip.startFrame) {
        minimumStart = mathMax(minimumStart, other.endFrame);
      } else if (other.startFrame >= clip.endFrame) {
        maximumStart = mathMin(
          maximumStart,
          other.startFrame - clip.durationFrames,
        );
      }
    }
    if (maximumStart < minimumStart) return project;
    final safeStart = startFrame
        .clamp(minimumStart, maximumStart)
        .toInt();
    if (safeStart == clip.startFrame) return project;
    return _mapClip(
      project,
      trackId,
      clipId,
      (current) => _copyClip(current, startFrame: safeStart),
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
    final track = project.tracks
        .where((item) => item.id == trackId)
        .firstOrNull;
    if (track == null || track.locked) return project;
    final selectedClip = track.clips.where((item) => item.id == clipId).firstOrNull;
    if (selectedClip == null || selectedClip.locked) return project;
    return _mapClip(project, trackId, clipId, (clip) {
      var previousClipEnd = 0;
      for (final other in track.clips) {
        if (other.id != clipId && other.endFrame <= clip.startFrame) {
          previousClipEnd = mathMax(previousClipEnd, other.endFrame);
        }
      }
      final minimumDelta = mathMax(
        -clip.startFrame,
        previousClipEnd - clip.startFrame,
      );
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
    if (clip.id.isEmpty || track.locked || clip.locked) return project;

    var maxDuration = project.durationFrames - clip.startFrame;
    AssetReference? sourceAsset;
    for (final asset in project.assets) {
      if (asset.id == clip.assetId) {
        sourceAsset = asset;
        break;
      }
    }
    if (sourceAsset?.kind == TrackKind.image) {
      // Still photos are not source-timed video, even if importer metadata
      // includes a nominal duration. Their right edge extends freely.
      maxDuration = clip.durationFrames + mathMax(0, durationDeltaFrames);
    } else if (sourceAsset?.durationFrames != null) {
      maxDuration = sourceAsset!.durationFrames! - clip.sourceInFrame;
    } else if (clip.assetId == null) {
      maxDuration = clip.durationFrames + mathMax(0, durationDeltaFrames);
    }

    // Never extend the right edge into the next clip on this lane. This also
    // applies to still images, whose nominal source duration is otherwise free.
    int? nextClipStart;
    for (final other in track.clips) {
      if (other.id == clipId) continue;
      if (other.startFrame >= clip.endFrame &&
          (nextClipStart == null || other.startFrame < nextClipStart)) {
        nextClipStart = other.startFrame;
      }
    }
    if (nextClipStart != null) {
      maxDuration = mathMin(maxDuration, nextClipStart - clip.startFrame);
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
    if (track.locked || clip.locked) return null;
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
      animationTracks: clip.animationTracks,
      effectGraph: clip.effectGraph,
      visible: clip.visible,
      locked: clip.locked,
      fontFamily: clip.fontFamily,
      fontSize: clip.fontSize,
      fontWeight: clip.fontWeight,
      textColor: clip.textColor,
      textAlign: clip.textAlign,
      letterSpacing: clip.letterSpacing,
      isItalic: clip.isItalic,
      shapeType: clip.shapeType,
      shapeFillColor: clip.shapeFillColor,
      shapeStrokeColor: clip.shapeStrokeColor,
      shapeStrokeWidth: clip.shapeStrokeWidth,
      shapeCornerRadius: clip.shapeCornerRadius,
    );

    final clips = [...track.clips]
      ..removeAt(clipIndex)
      ..insertAll(clipIndex, [left, right]);
    final transitions = track.transitions.map((transition) {
      if (transition.fromClipId == clip.id) {
        return TimelineTransition(
          id: transition.id,
          fromClipId: newClipId,
          toClipId: transition.toClipId,
          durationFrames: transition.durationFrames,
          preset: transition.preset,
        );
      }
      return transition;
    }).toList();
    final nextStackOrder = [...project.visualStackOrder];
    final stackIndex = nextStackOrder.indexOf(clip.id);
    if (stackIndex >= 0) nextStackOrder.insert(stackIndex + 1, newClipId);
    return _replaceTrack(
      project,
      trackIndex,
      _copyTrack(track, clips: clips, transitions: transitions),
      visualStackOrder: stackIndex >= 0 ? nextStackOrder : null,
    );
  }


  static EditorProject duplicateClip(
    EditorProject project, {
    required String trackId, required String clipId, required String newClipId,
  }) {
    final index = project.tracks.indexWhere((item) => item.id == trackId);
    if (index < 0 || newClipId.trim().isEmpty ||
        project.tracks.any((t) => t.clips.any((c) => c.id == newClipId))) return project;
    final track = project.tracks[index];
    final source = track.clips.where((c) => c.id == clipId).firstOrNull;
    if (source == null || track.locked || source.locked) return project;
    final others = track.clips.where((c) => c.id != clipId).toList()
      ..sort((a,b) => a.startFrame.compareTo(b.startFrame));
    final candidates = <int>[source.endFrame, 0];
    var cursor = 0;
    for (final item in others) {
      if (item.startFrame - cursor >= source.durationFrames) candidates.add(cursor);
      if (item.endFrame > cursor) cursor = item.endFrame;
    }
    if (project.durationFrames - cursor >= source.durationFrames) candidates.add(cursor);
    int? start;
    for (final candidate in candidates.toSet()) {
      if (candidate < 0 || candidate + source.durationFrames > project.durationFrames) continue;
      if (!others.any((other) => candidate < other.endFrame &&
          candidate + source.durationFrames > other.startFrame)) {
        start = candidate; break;
      }
    }
    if (start == null) return project;
    final duplicate = _copyClip(source, id: newClipId, startFrame: start);
    final clips = [...track.clips, duplicate]
      ..sort((a,b) => a.startFrame.compareTo(b.startFrame));
    final stack = [...project.visualStackOrder];
    final stackIndex = stack.indexOf(source.id);
    if (stackIndex >= 0) stack.insert(stackIndex + 1, newClipId);
    return _replaceTrack(project, index, _copyTrack(track, clips: clips),
      visualStackOrder: stackIndex >= 0 ? stack : null);
  }

  static EditorProject deleteClips(EditorProject project, {required Set<String> clipIds}) {
    var next = project;
    for (final track in project.tracks) {
      for (final clip in track.clips) {
        if (clipIds.contains(clip.id)) next = deleteClip(next, trackId: track.id, clipId: clip.id);
      }
    }
    return next;
  }

  static EditorProject updateClipShapeStyle(
    EditorProject project, {
    required String trackId, required String clipId, String? shapeType,
    int? fillColor, int? strokeColor, double? strokeWidth, double? cornerRadius,
  }) {
    final track = project.tracks.where((t) => t.id == trackId).firstOrNull;
    if (track == null || track.kind != TrackKind.shape || track.locked) return project;
    final clip = track.clips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null || clip.locked) return project;
    final type = shapeType ?? clip.shapeType;
    final width = strokeWidth ?? clip.shapeStrokeWidth;
    final radius = cornerRadius ?? clip.shapeCornerRadius;
    if (!const {'rectangle','roundedRectangle','ellipse'}.contains(type) ||
        !width.isFinite || !radius.isFinite) return project;
    return _mapClip(project, trackId, clipId, (c) => _copyClip(
      c, shapeType: type, shapeFillColor: fillColor,
      shapeStrokeColor: strokeColor,
      shapeStrokeWidth: width.clamp(0.0,80.0).toDouble(),
      shapeCornerRadius: radius.clamp(0.0,240.0).toDouble(),
    ));
  }

  static EditorProject updateClipEffectGraph(
    EditorProject project, {
    required String trackId, required String clipId,
    required EffectGraph effectGraph,
  }) {
    if (effectGraph.validate().isNotEmpty) return project;
    final track = project.tracks.where((t) => t.id == trackId).firstOrNull;
    if (track == null || track.locked ||
        !{TrackKind.video,TrackKind.image,TrackKind.text,TrackKind.shape,TrackKind.adjustment}.contains(track.kind)) return project;
    final clip = track.clips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null || clip.locked) return project;
    return _mapClip(project, trackId, clipId, (c) => _copyClip(c,effectGraph: effectGraph));
  }

  static EditorProject pasteClipAttributes(
    EditorProject project, {
    required String trackId, required String clipId,
    required ClipAttributeSnapshot attributes,
  }) {
    final track = project.tracks.where((t) => t.id == trackId).firstOrNull;
    if (track == null || track.locked || track.kind != attributes.kind) return project;
    final clip = track.clips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null || clip.locked) return project;
    return _mapClip(project,trackId,clipId,(c) => _copyClip(
      c, transform: attributes.transform, fontFamily: attributes.fontFamily,
      fontSize: attributes.fontSize, fontWeight: attributes.fontWeight,
      textColor: attributes.textColor, textAlign: attributes.textAlign,
      letterSpacing: attributes.letterSpacing, isItalic: attributes.isItalic,
      effects: attributes.effects, effectGraph: attributes.effectGraph,
      shapeType: attributes.shapeType, shapeFillColor: attributes.shapeFillColor,
      shapeStrokeColor: attributes.shapeStrokeColor,
      shapeStrokeWidth: attributes.shapeStrokeWidth,
      shapeCornerRadius: attributes.shapeCornerRadius,
    ));
  }

  static EditorProject deleteClip(
    EditorProject project, {
    required String trackId,
    required String clipId,
  }) {
    final trackIndex = project.tracks.indexWhere((track) => track.id == trackId);
    if (trackIndex < 0) return project;
    final track = project.tracks[trackIndex];
    final targetClip = track.clips.where((clip) => clip.id == clipId).firstOrNull;
    if (track.locked || targetClip == null || targetClip.locked) return project;
    final clips = track.clips.where((clip) => clip.id != clipId).toList();
    if (clips.length == track.clips.length) return project;
    final transitions = track.transitions
        .where((transition) =>
            transition.fromClipId != clipId &&
            transition.toClipId != clipId)
        .toList();
    return _replaceTrack(
      project,
      trackIndex,
      _copyTrack(track, clips: clips, transitions: transitions),
      visualStackOrder: project.visualStackOrder.where((id) => id != clipId).toList(),
    );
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

  /// Reorder a visual clip without changing its Timeline Group Lane or timing.
  /// Stack order is back-to-front. Audio and adjustment clips are not stackable.
  static EditorProject reorderVisualClip(EditorProject project, {required String clipId, required int newIndex}) {
    final track = project.tracks.where((item) => item.clips.any((clip) => clip.id == clipId)).firstOrNull;
    if (track == null || track.locked || !_isVisualTrackKind(track.kind)) return project;
    final clip = track.clips.where((item) => item.id == clipId).firstOrNull;
    if (clip == null || clip.locked) return project;
    final order = [...project.resolvedVisualStackOrder];
    final oldIndex = order.indexOf(clipId);
    if (oldIndex < 0 || order.isEmpty) return project;
    final target = newIndex.clamp(0, order.length - 1).toInt();
    if (target == oldIndex) return project;
    final moved = order.removeAt(oldIndex);
    order.insert(target, moved);
    return EditorProject(id: project.id, name: project.name, width: project.width, height: project.height,
      frameRateNumerator: project.frameRateNumerator, frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames, schemaVersion: project.schemaVersion,
      visualStackOrder: order, tracks: project.tracks, assets: project.assets);
  }
  static EditorProject bringClipToFront(EditorProject project, String clipId) =>
      reorderVisualClip(project, clipId: clipId, newIndex: project.resolvedVisualStackOrder.length - 1);
  static EditorProject sendClipToBack(EditorProject project, String clipId) =>
      reorderVisualClip(project, clipId: clipId, newIndex: 0);
  static EditorProject moveClipForward(EditorProject project, String clipId) {
    final index = project.resolvedVisualStackOrder.indexOf(clipId);
    return index < 0 ? project : reorderVisualClip(project, clipId: clipId, newIndex: index + 1);
  }
  static EditorProject moveClipBackward(EditorProject project, String clipId) {
    final index = project.resolvedVisualStackOrder.indexOf(clipId);
    return index < 0 ? project : reorderVisualClip(project, clipId: clipId, newIndex: index - 1);
  }
  static EditorProject setTrackVisibility(EditorProject project, {required String trackId, required bool visible}) {
    final index = project.tracks.indexWhere((item) => item.id == trackId);
    if (index < 0 || project.tracks[index].visible == visible) return project;
    return _replaceTrack(project, index, _copyTrack(project.tracks[index], visible: visible));
  }
  static EditorProject setTrackLocked(EditorProject project, {required String trackId, required bool locked}) {
    final index = project.tracks.indexWhere((item) => item.id == trackId);
    if (index < 0 || project.tracks[index].locked == locked) return project;
    return _replaceTrack(project, index, _copyTrack(project.tracks[index], locked: locked));
  }
  static EditorProject setTrackMuted(EditorProject project, {required String trackId, required bool muted}) {
    final index = project.tracks.indexWhere((item) => item.id == trackId);
    if (index < 0 || project.tracks[index].kind != TrackKind.audio ||
        project.tracks[index].muted == muted) return project;
    return _replaceTrack(project, index, _copyTrack(project.tracks[index], muted: muted));
  }
  static EditorProject setClipVisibility(EditorProject project, {required String trackId, required String clipId, required bool visible}) {
    final clip = project.tracks.where((item) => item.id == trackId).firstOrNull?.clips.where((item) => item.id == clipId).firstOrNull;
    if (clip == null || clip.visible == visible) return project;
    return _mapClip(project, trackId, clipId, (current) => _copyClip(current, visible: visible));
  }
  static EditorProject setClipLocked(EditorProject project, {required String trackId, required String clipId, required bool locked}) {
    final clip = project.tracks.where((item) => item.id == trackId).firstOrNull?.clips.where((item) => item.id == clipId).firstOrNull;
    if (clip == null || clip.locked == locked) return project;
    return _mapClip(project, trackId, clipId, (current) => _copyClip(current, locked: locked));
  }
  /// Zoom-aware 8 logical-pixel attraction; called by clip drag only, never scrubbing.
  static int snapClipStartToPlayhead({required int proposedStartFrame, required int durationFrames,
    required int playheadFrame, required int projectDurationFrames, required double contentWidth,
    double thresholdLogicalPixels = 8}) {
    if (durationFrames <= 0 || projectDurationFrames <= 0 || contentWidth <= 0 || thresholdLogicalPixels <= 0) return proposedStartFrame;
    final thresholdFrames = thresholdLogicalPixels * projectDurationFrames / contentWidth;
    final startDistance = (proposedStartFrame - playheadFrame).abs();
    final endDistance = (proposedStartFrame + durationFrames - playheadFrame).abs();
    if (startDistance <= thresholdFrames && startDistance <= endDistance) return playheadFrame;
    if (endDistance <= thresholdFrames) return playheadFrame - durationFrames;
    return proposedStartFrame;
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
      visualStackOrder: project.visualStackOrder,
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
    final target = project.tracks.where((track) => track.id == trackId).firstOrNull;
    if (target == null || target.locked) return project;
    final tracks = project.tracks.where((track) => track.id != trackId).toList();
    final removedClipIds = target.clips.map((clip) => clip.id).toSet();
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      visualStackOrder: project.visualStackOrder.where((id) => !removedClipIds.contains(id)).toList(),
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
      visualStackOrder: project.visualStackOrder,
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
      visualStackOrder: project.visualStackOrder,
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
    bool isPrimaryVideo = false,
  }) {
    if (trackId.trim().isEmpty ||
        project.tracks.any((track) => track.id == trackId) ||
        project.tracks.any((track) =>
            track.clips.any((clip) => clip.id == initialClip.id))) {
      return project;
    }
    if (isPrimaryVideo && kind != TrackKind.video) return project;
    final track = TimelineTrack(
      id: trackId,
      name: name,
      kind: kind,
      isPrimaryVideo: isPrimaryVideo,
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
      visualStackOrder: project.visualStackOrder,
      tracks: [...project.tracks, track],
      assets: project.assets,
    );
  }

  static String? findAvailableTrackId(
    EditorProject project, {
    required Iterable<String> candidateTrackIds,
    required int startFrame,
    required int durationFrames,
    String? excludingClipId,
  }) {
    if (durationFrames <= 0) return null;
    final endFrame = startFrame + durationFrames;
    for (final trackId in candidateTrackIds) {
      final track =
          project.tracks.where((item) => item.id == trackId).firstOrNull;
      if (track == null) continue;
      final overlaps = track.clips.any((clip) =>
          clip.id != excludingClipId &&
          startFrame < clip.endFrame &&
          endFrame > clip.startFrame);
      if (!overlaps) return trackId;
    }
    return null;
  }

  static EditorProject addClipToTrack(
    EditorProject project, {
    required String trackId,
    required TimelineClip clip,
  }) {
    final index = project.tracks.indexWhere((track) => track.id == trackId);
    if (index < 0 ||
        clip.id.trim().isEmpty ||
        clip.durationFrames <= 0 ||
        project.tracks.any(
          (track) => track.clips.any((item) => item.id == clip.id),
        )) {
      return project;
    }
    final track = project.tracks[index];
    if (track.locked) return project;
    if (track.clips.any((existing) =>
        clip.startFrame < existing.endFrame &&
        clip.endFrame > existing.startFrame)) {
      return project;
    }
    final clips = [...track.clips, clip]
      ..sort((a, b) => a.startFrame.compareTo(b.startFrame));
    return _withTrackAndDuration(
      project,
      index,
      _copyTrack(track, clips: clips),
      mathMax(project.durationFrames, clip.endFrame),
    );
  }

  static EditorProject moveClipToTrack(
    EditorProject project, {
    required String sourceTrackId,
    required String clipId,
    String? targetTrackId,
    String? newTrackId,
    String? newTrackName,
  }) {
    final sourceIndex =
        project.tracks.indexWhere((track) => track.id == sourceTrackId);
    if (sourceIndex < 0) return project;
    final source = project.tracks[sourceIndex];
    if (source.locked) return project;
    final explicitPrimary = project.tracks
        .where((track) => track.kind == TrackKind.video && track.isPrimaryVideo)
        .firstOrNull;
    final legacyPrimary = project.tracks
            .where((track) =>
                track.kind == TrackKind.video &&
                track.clips.any((clip) => clip.assetId != null))
            .firstOrNull ??
        project.tracks
            .where((track) => track.kind == TrackKind.video)
            .firstOrNull;
    final isPrimaryVideo = explicitPrimary != null
        ? explicitPrimary.id == source.id
        : legacyPrimary?.id == source.id;
    if (isPrimaryVideo) return project;
    final clipIndex = source.clips.indexWhere((clip) => clip.id == clipId);
    if (clipIndex < 0) return project;
    final clip = source.clips[clipIndex];
    if (clip.locked) return project;
    final tracks = [...project.tracks];
    final remaining = [...source.clips]..removeAt(clipIndex);
    final sourceUpdated = _copyTrack(
      source,
      clips: remaining,
      transitions: source.transitions
          .where((transition) =>
              transition.fromClipId != clipId &&
              transition.toClipId != clipId)
          .toList(),
    );
    final targetIndex = targetTrackId == null
        ? -1
        : tracks.indexWhere((track) => track.id == targetTrackId);
    if (targetTrackId != null && targetIndex < 0) return project;
    if (targetIndex >= 0) {
      final target = tracks[targetIndex];
      if (target.locked || target.kind != source.kind ||
          target.isPrimaryVideo ||
          target.clips.any((item) =>
              clip.startFrame < item.endFrame &&
              clip.endFrame > item.startFrame)) {
        return project;
      }
      final targetClips = [...target.clips, clip]
        ..sort((a, b) => a.startFrame.compareTo(b.startFrame));
      tracks[targetIndex] = _copyTrack(target, clips: targetClips);
    } else {
      final id = newTrackId?.trim() ?? '';
      final name = newTrackName?.trim() ?? '';
      if (id.isEmpty || name.isEmpty ||
          tracks.any((track) => track.id == id)) {
        return project;
      }
      tracks.add(TimelineTrack(
        id: id,
        name: name,
        kind: source.kind,
        visible: source.visible,
        muted: source.muted,
        clips: [clip],
      ));
    }
    if (remaining.isEmpty) {
      tracks.removeWhere((track) => track.id == sourceTrackId);
    } else {
      final currentIndex =
          tracks.indexWhere((track) => track.id == sourceTrackId);
      if (currentIndex >= 0) tracks[currentIndex] = sourceUpdated;
    }
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: project.durationFrames,
      schemaVersion: project.schemaVersion,
      visualStackOrder: project.visualStackOrder,
      tracks: tracks,
      assets: project.assets,
    );
  }

  static EditorProject addTransition(
    EditorProject project, {
    required String trackId,
    required TimelineTransition transition,
  }) {
    final index = project.tracks.indexWhere((track) => track.id == trackId);
    if (index < 0) return project;
    final track = project.tracks[index];
    final explicitPrimary = project.tracks
        .where((item) => item.kind == TrackKind.video && item.isPrimaryVideo)
        .firstOrNull;
    final legacyPrimary = project.tracks
            .where((item) =>
                item.kind == TrackKind.video &&
                item.clips.any((clip) => clip.assetId != null))
            .firstOrNull ??
        project.tracks
            .where((item) => item.kind == TrackKind.video)
            .firstOrNull;
    final isPrimary = explicitPrimary != null
        ? explicitPrimary.id == track.id
        : legacyPrimary?.id == track.id;
    if (track.kind != TrackKind.video || !isPrimary ||
        transition.id.trim().isEmpty || transition.durationFrames <= 0 ||
        track.transitions.any((item) =>
            item.fromClipId == transition.fromClipId &&
            item.toClipId == transition.toClipId)) {
      return project;
    }
    final from = track.clips
        .where((clip) => clip.id == transition.fromClipId)
        .firstOrNull;
    final to = track.clips
        .where((clip) => clip.id == transition.toClipId)
        .firstOrNull;
    if (from == null || to == null ||
        from.endFrame != to.startFrame ||
        transition.durationFrames >
            mathMin(from.durationFrames, to.durationFrames)) {
      return project;
    }
    return _replaceTrack(
      project,
      index,
      _copyTrack(track, transitions: [...track.transitions, transition]),
    );
  }

  static EditorProject removeTransition(
    EditorProject project, {
    required String trackId,
    required String transitionId,
  }) {
    final index = project.tracks.indexWhere((track) => track.id == trackId);
    if (index < 0) return project;
    final track = project.tracks[index];
    final transitions = track.transitions
        .where((transition) => transition.id != transitionId)
        .toList();
    if (transitions.length == track.transitions.length) return project;
    return _replaceTrack(
      project,
      index,
      _copyTrack(track, transitions: transitions),
    );
  }

  static EditorProject _withTrackAndDuration(
    EditorProject project,
    int index,
    TimelineTrack track,
    int durationFrames,
  ) {
    final tracks = [...project.tracks];
    tracks[index] = track;
    return EditorProject(
      id: project.id,
      name: project.name,
      width: project.width,
      height: project.height,
      frameRateNumerator: project.frameRateNumerator,
      frameRateDenominator: project.frameRateDenominator,
      durationFrames: durationFrames,
      schemaVersion: project.schemaVersion,
      visualStackOrder: project.visualStackOrder,
      tracks: tracks,
      assets: project.assets,
    );
  }

  static EditorProject updateClipTransform(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required TransformData transform,
  }) {
    final track = project.tracks.where((item) => item.id == trackId).firstOrNull;
    final clip = track?.clips.where((item) => item.id == clipId).firstOrNull;
    if (track == null || clip == null || track.locked || clip.locked) return project;
    return _mapClip(
      project,
      trackId,
      clipId,
      (clip) => _copyClip(clip, transform: transform),
    );
  }

  /// Writes six scalar transform keys at one clip-local frame. Repeated writes
  /// at that frame update the existing points and preserve their interpolation.
  static EditorProject setTransformKeyframesAtFrame(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required int timelineFrame,
    required TransformData transform,
  }) {
    final track = project.tracks.where((item) => item.id == trackId).firstOrNull;
    final clip = track?.clips.where((item) => item.id == clipId).firstOrNull;
    if (track == null || clip == null || track.locked || clip.locked) {
      return project;
    }
    final localFrame = timelineFrame - clip.startFrame;
    if (localFrame < 0 || localFrame >= clip.durationFrames) return project;

    final values = <String, double>{
      'transform.x': transform.x,
      'transform.y': transform.y,
      'transform.scaleX': transform.scaleX,
      'transform.scaleY': transform.scaleY,
      'transform.rotationDegrees': transform.rotationDegrees,
      'transform.opacity': transform.opacity,
    };
    final updated = [...clip.animationTracks];
    for (final entry in values.entries) {
      final index = updated.indexWhere(
        (item) => item.propertyPath == entry.key,
      );
      final existing = index < 0 ? null : updated[index];
      final previous = existing?.keyframes.where(
        (item) => item.frame == localFrame,
      ).firstOrNull;
      final keys = [
        ...?existing?.keyframes.where((item) => item.frame != localFrame),
        ScalarKeyframe(
          frame: localFrame,
          value: entry.value,
          interpolation: previous?.interpolation ?? KeyframeInterpolation.linear,
        ),
      ]..sort((a, b) => a.frame.compareTo(b.frame));
      final replacement = AnimationKeyframeTrack(
        id: existing?.id ?? 'kf_${entry.key.replaceAll('.', '_')}',
        propertyPath: entry.key,
        enabled: true,
        keyframes: keys,
      );
      if (index < 0) {
        updated.add(replacement);
      } else {
        updated[index] = replacement;
      }
    }
    return _mapClip(
      project,
      trackId,
      clipId,
      (current) => _copyClip(current, animationTracks: updated),
    );
  }

  /// Edits the base transform until a transform animation exists; afterward,
  /// all Preview manipulation writes keys at the current playhead instead.
  static EditorProject updateClipTransformAtFrame(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required int timelineFrame,
    required TransformData transform,
  }) {
    final track = project.tracks.where((item) => item.id == trackId).firstOrNull;
    final clip = track?.clips.where((item) => item.id == clipId).firstOrNull;
    if (track == null || clip == null || track.locked || clip.locked) {
      return project;
    }
    if (!clip.animationTracks.any(
      (item) => item.propertyPath.startsWith('transform.'),
    )) {
      return updateClipTransform(
        project,
        trackId: trackId,
        clipId: clipId,
        transform: transform,
      );
    }
    return setTransformKeyframesAtFrame(
      project,
      trackId: trackId,
      clipId: clipId,
      timelineFrame: timelineFrame,
      transform: transform,
    );
  }

  /// Removes all transform-property points at the current frame, leaving
  /// other keyed properties and the remaining transform curve intact.
  static EditorProject removeTransformKeyframesAtFrame(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required int timelineFrame,
  }) {
    final track = project.tracks.where((item) => item.id == trackId).firstOrNull;
    final clip = track?.clips.where((item) => item.id == clipId).firstOrNull;
    if (track == null || clip == null || track.locked || clip.locked) {
      return project;
    }
    final localFrame = timelineFrame - clip.startFrame;
    if (localFrame < 0 || localFrame >= clip.durationFrames) return project;
    final updated = <AnimationKeyframeTrack>[];
    var changed = false;
    for (final item in clip.animationTracks) {
      if (!item.propertyPath.startsWith('transform.')) {
        updated.add(item);
        continue;
      }
      final keys = item.keyframes
          .where((keyframe) => keyframe.frame != localFrame)
          .toList();
      if (keys.length != item.keyframes.length) changed = true;
      if (keys.isNotEmpty) {
        updated.add(AnimationKeyframeTrack(
          id: item.id,
          propertyPath: item.propertyPath,
          enabled: item.enabled,
          keyframes: keys,
        ));
      } else if (item.keyframes.isEmpty) {
        updated.add(item);
      }
    }
    if (!changed) return project;
    return _mapClip(
      project,
      trackId,
      clipId,
      (current) => _copyClip(current, animationTracks: updated),
    );
  }

  static EditorProject updateClipText(
    EditorProject project, {
    required String trackId,
    required String clipId,
    required String text,
  }) {
    final track = project.tracks.where((item) => item.id == trackId).firstOrNull;
    final clip = track?.clips.where((item) => item.id == clipId).firstOrNull;
    if (track == null || clip == null || track.locked || clip.locked) return project;
    return _mapClip(project, trackId, clipId,
      (current) => _copyClip(current, text: text));
  }

  static EditorProject updateClipTextStyle(
    EditorProject project, {
    required String trackId,
    required String clipId,
    String? fontFamily,
    double? fontSize,
    int? fontWeight,
    int? textColor,
    String? textAlign,
    double? letterSpacing,
    bool? isItalic,
  }) {
    final track = project.tracks.where((item) => item.id == trackId).firstOrNull;
    final clip = track?.clips.where((item) => item.id == clipId).firstOrNull;
    if (track == null || clip == null || track.kind != TrackKind.text ||
        track.locked || clip.locked) return project;
    final safeWeight = fontWeight == null
        ? null
        : (fontWeight.clamp(100, 900) ~/ 100) * 100;
    return _mapClip(
      project,
      trackId,
      clipId,
      (current) => _copyClip(
        current,
        fontFamily: fontFamily,
        fontSize: fontSize?.clamp(8, 160).toDouble(),
        fontWeight: safeWeight,
        textColor: textColor,
        textAlign: textAlign,
        letterSpacing: letterSpacing?.clamp(-4, 24).toDouble(),
        isItalic: isItalic,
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
    TimelineTrack replacement, {
    List<String>? visualStackOrder,
  }) {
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
      visualStackOrder: visualStackOrder ?? project.visualStackOrder,
      tracks: tracks,
      assets: project.assets,
    );
  }
}

TimelineTrack _copyTrack(
  TimelineTrack track, {
  String? name,
  bool? visible,
  bool? locked,
  bool? muted,
  List<TimelineClip>? clips,
  List<TimelineTransition>? transitions,
}) {
  return TimelineTrack(
    id: track.id,
    name: name ?? track.name,
    kind: track.kind,
    visible: visible ?? track.visible,
    muted: muted ?? track.muted,
    locked: locked ?? track.locked,
    isPrimaryVideo: track.isPrimaryVideo,
    clips: clips ?? track.clips,
    transitions: transitions ?? track.transitions,
  );
}

TimelineClip _copyClip(
  TimelineClip clip, {
  String? id,
  int? startFrame,
  int? durationFrames,
  int? sourceInFrame,
  TransformData? transform,
  String? text,
  bool? visible,
  bool? locked,
  String? fontFamily,
  double? fontSize,
  int? fontWeight,
  int? textColor,
  String? textAlign,
  double? letterSpacing,
  bool? isItalic,
  List<Map<String, Object?>>? effects,
  EffectGraph? effectGraph,
  String? shapeType,
  int? shapeFillColor,
  int? shapeStrokeColor,
  double? shapeStrokeWidth,
  double? shapeCornerRadius,
  List<AnimationKeyframeTrack>? animationTracks,
}) {
  return TimelineClip(
    id: id ?? clip.id,
    startFrame: startFrame ?? clip.startFrame,
    durationFrames: durationFrames ?? clip.durationFrames,
    assetId: clip.assetId,
    sourceInFrame: sourceInFrame ?? clip.sourceInFrame,
    transform: transform ?? clip.transform,
    text: text ?? clip.text,
    fontFamily: fontFamily ?? clip.fontFamily,
    fontSize: fontSize ?? clip.fontSize,
    fontWeight: fontWeight ?? clip.fontWeight,
    textColor: textColor ?? clip.textColor,
    textAlign: textAlign ?? clip.textAlign,
    letterSpacing: letterSpacing ?? clip.letterSpacing,
    isItalic: isItalic ?? clip.isItalic,
    effects: effects ?? clip.effects,
    animationTracks: animationTracks ?? clip.animationTracks,
    effectGraph: effectGraph ?? clip.effectGraph,
    shapeType: shapeType ?? clip.shapeType,
    shapeFillColor: shapeFillColor ?? clip.shapeFillColor,
    shapeStrokeColor: shapeStrokeColor ?? clip.shapeStrokeColor,
    shapeStrokeWidth: shapeStrokeWidth ?? clip.shapeStrokeWidth,
    shapeCornerRadius: shapeCornerRadius ?? clip.shapeCornerRadius,
    visible: visible ?? clip.visible,
    locked: locked ?? clip.locked,
  );
}
