import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../data/media_import_service.dart';
import '../data/project_repository.dart';
import '../domain/project_model.dart';
import '../domain/timeline_editing.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    this.repository,
    this.initialProject,
    this.initialProjectName,
    this.autoSaveNewProject = false,
    this.mediaImporter,
  });

  final ProjectStore? repository;
  final EditorProject? initialProject;
  final String? initialProjectName;
  final bool autoSaveNewProject;
  final MediaImportService? mediaImporter;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late ProjectStore _repository;
  late EditorProject _project;
  bool _storageReady = false;
  bool _storageBusy = false;
  bool _mediaImportBusy = false;
  bool _saveInProgress = false;
  bool _saveQueued = false;
  Timer? _autosaveTimer;
  String? _selectedTrackId;
  String? _selectedClipId;
  int _playheadFrame = 72;
  String _activeTool = 'Transform';
  double _timelineZoom = 1;
  final List<EditorProject> _undoStack = [];
  final List<EditorProject> _redoStack = [];
  EditorProject? _dragBefore;
  bool _dragChanged = false;
  double _dragFrameRemainder = 0;
  final Map<int, Offset> _timelinePointers = {};
  double _pinchStartDistance = 0;
  double _pinchStartZoom = 1;
  bool _pinchConsumedDrag = false;

  static const _accent = Color(0xFFB9AEFF);
  static const _panel = Color(0xFF181A22);

  int get _fps => (_project.frameRateNumerator /
          _project.frameRateDenominator)
      .round()
      .clamp(1, 1000)
      .toInt();
  int get _durationFrames => _project.durationFrames;
  double get _durationSeconds =>
      _durationFrames * _project.frameRateDenominator /
      _project.frameRateNumerator;
  int get _safePlayhead =>
      _playheadFrame.clamp(0, _durationFrames).toInt();

  @override
  void initState() {
    super.initState();
    _project = widget.initialProject ??
        _starterProject(
          id: 'project_' + DateTime.now().microsecondsSinceEpoch.toString(),
          name: widget.initialProjectName ?? 'Untitled composition',
        );
    _selectFirstClip();
    _initializeStorage();
  }

  EditorProject _starterProject({required String id, required String name}) {
    const fps = 30;
    const duration = 450;
    return EditorProject(
      id: id,
      name: name,
      width: 1920,
      height: 1080,
      frameRateNumerator: fps,
      durationFrames: duration,
      tracks: [
        TimelineTrack(
          id: id + '_track_text',
          name: 'Text • Title',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: id + '_clip_text',
              startFrame: 0,
              durationFrames: 165,
            ),
          ],
        ),
        TimelineTrack(
          id: id + '_track_shape',
          name: 'Shape • Accent',
          kind: TrackKind.shape,
          clips: [
            TimelineClip(
              id: id + '_clip_shape',
              startFrame: 36,
              durationFrames: 210,
            ),
          ],
        ),
        TimelineTrack(
          id: id + '_track_video',
          name: 'Footage',
          kind: TrackKind.video,
          clips: [
            TimelineClip(
              id: id + '_clip_video',
              startFrame: 0,
              durationFrames: duration,
            ),
          ],
        ),
        TimelineTrack(
          id: id + '_track_background',
          name: 'Background',
          kind: TrackKind.adjustment,
          clips: [
            TimelineClip(
              id: id + '_clip_background',
              startFrame: 0,
              durationFrames: duration,
            ),
          ],
        ),
      ],
    );
  }

  void _selectFirstClip() {
    for (final track in _project.tracks) {
      if (track.clips.isNotEmpty) {
        _selectedTrackId = track.id;
        _selectedClipId = track.clips.first.id;
        return;
      }
    }
    _selectedTrackId = _project.tracks.isEmpty ? null : _project.tracks.first.id;
    _selectedClipId = null;
  }

  Future<void> _initializeStorage() async {
    try {
      if (widget.repository != null) {
        _repository = widget.repository!;
      } else {
        final documents = await getApplicationDocumentsDirectory();
        _repository = ProjectRepository(
          directory: Directory(
            documents.path + '/flutter_frame/projects',
          ),
        );
      }
      if (!mounted) return;
      setState(() => _storageReady = true);
      if (widget.autoSaveNewProject && widget.initialProject == null) {
        await _writeCurrentProject(notify: false);
      }
    } catch (error) {
      _showMessage('Penyimpanan belum siap: ' + error.toString());
    }
  }

  TimelineTrack? _findTrack(String? trackId) {
    if (trackId == null) return null;
    for (final track in _project.tracks) {
      if (track.id == trackId) return track;
    }
    return null;
  }

  TimelineClip? _findClip(String? trackId, String? clipId) {
    final track = _findTrack(trackId);
    if (track == null || clipId == null) return null;
    for (final clip in track.clips) {
      if (clip.id == clipId) return clip;
    }
    return null;
  }

  void _applyEdit(EditorProject next) {
    if (next.encode() == _project.encode()) return;
    _undoStack.add(_project);
    if (_undoStack.length > 100) _undoStack.removeAt(0);
    _redoStack.clear();
    setState(() => _project = next);
    _scheduleAutosave();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final previous = _undoStack.removeLast();
    _redoStack.add(_project);
    setState(() {
      _project = previous;
      _repairSelection();
    });
    _scheduleAutosave();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    _undoStack.add(_project);
    setState(() {
      _project = next;
      _repairSelection();
    });
    _scheduleAutosave();
  }

  void _repairSelection() {
    if (_findClip(_selectedTrackId, _selectedClipId) != null) return;
    _selectFirstClip();
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(
      const Duration(milliseconds: 650),
      () => _writeCurrentProject(notify: false),
    );
  }

  Future<void> _writeCurrentProject({required bool notify}) async {
    if (!_storageReady) return;
    if (_saveInProgress) {
      _saveQueued = true;
      return;
    }
    _saveInProgress = true;
    var succeeded = false;
    try {
      do {
        _saveQueued = false;
        final snapshot = _project;
        await _repository.save(snapshot);
      } while (_saveQueued);
      succeeded = true;
    } catch (error) {
      _showMessage('Gagal menyimpan project: ' + error.toString());
    } finally {
      _saveInProgress = false;
    }
    if (notify && succeeded && mounted) {
      _showMessage('Project tersimpan: ' + _project.name);
    }
  }

  Future<void> _saveProject() async {
    if (!_storageReady || _storageBusy) return;
    _autosaveTimer?.cancel();
    setState(() => _storageBusy = true);
    await _writeCurrentProject(notify: true);
    if (mounted) setState(() => _storageBusy = false);
  }

  Future<void> _newProject() async {
    var draftName = 'Untitled composition';
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New composition'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Project name'),
          onChanged: (value) => draftName = value,
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draftName.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    await _saveProject();
    final next = _starterProject(
      id: 'project_' + DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.trim(),
    );
    setState(() {
      _project = next;
      _undoStack.clear();
      _redoStack.clear();
      _playheadFrame = 0;
      _selectFirstClip();
    });
    await _writeCurrentProject(notify: false);
  }

  Future<void> _openProject() async {
    if (!_storageReady || _storageBusy) return;
    setState(() => _storageBusy = true);
    try {
      final ids = await _repository.listProjectIds();
      final projects = <EditorProject>[];
      for (final id in ids) {
        final project = await _repository.load(id);
        if (project != null) projects.add(project);
      }
      if (!mounted) return;
      final selected = await showDialog<EditorProject>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Open project'),
          content: SizedBox(
            width: double.maxFinite,
            child: projects.isEmpty
                ? const Text('Belum ada project tersimpan.')
                : ListView(
                    shrinkWrap: true,
                    children: projects.reversed
                        .map(
                          (project) => ListTile(
                            title: Text(project.name),
                            subtitle: Text(
                              project.width.toString() +
                                  ' × ' +
                                  project.height.toString() +
                                  ' • ' +
                                  (project.durationFrames ~/
                                          project.frameRateNumerator)
                                      .toString() +
                                  's',
                            ),
                            onTap: () => Navigator.pop(context, project),
                          ),
                        )
                        .toList(),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (selected == null) return;
      _autosaveTimer?.cancel();
      setState(() {
        _project = selected;
        _undoStack.clear();
        _redoStack.clear();
        _playheadFrame = 0;
        _selectFirstClip();
      });
    } catch (error) {
      _showMessage('Gagal membuka project: ' + error.toString());
    } finally {
      if (mounted) setState(() => _storageBusy = false);
    }
  }

  void _selectClip(String trackId, String clipId) {
    setState(() {
      _selectedTrackId = trackId;
      _selectedClipId = clipId;
    });
  }

  void _setPlayhead(double dx, double width) {
    if (width <= 0) return;
    setState(() {
      _playheadFrame = (dx / width * _durationFrames)
          .round()
          .clamp(0, _durationFrames)
          .toInt();
    });
  }

  void _onTimelinePointerDown(PointerDownEvent event) {
    _timelinePointers[event.pointer] = event.localPosition;
    if (_timelinePointers.length != 2) return;

    final points = _timelinePointers.values.take(2).toList();
    _pinchStartDistance = (points[0] - points[1]).distance;
    _pinchStartZoom = _timelineZoom;
    _pinchConsumedDrag = true;

    // A second finger turns the interaction into a pinch, never a clip drag.
    final dragBefore = _dragBefore;
    if (dragBefore != null) {
      if (_dragChanged) setState(() => _project = dragBefore);
      _dragBefore = null;
      _dragChanged = false;
      _dragFrameRemainder = 0;
    }
  }

  void _onTimelinePointerMove(PointerMoveEvent event) {
    if (!_timelinePointers.containsKey(event.pointer)) return;
    _timelinePointers[event.pointer] = event.localPosition;
    if (_timelinePointers.length < 2 || _pinchStartDistance <= 0) return;

    final points = _timelinePointers.values.take(2).toList();
    final currentDistance = (points[0] - points[1]).distance;
    if (currentDistance <= 0) return;
    final nextZoom = (_pinchStartZoom * currentDistance / _pinchStartDistance)
        .clamp(0.5, 4.0)
        .toDouble();
    if ((nextZoom - _timelineZoom).abs() < 0.005) return;
    setState(() => _timelineZoom = nextZoom);
  }

  void _onTimelinePointerEnd(PointerEvent event) {
    _timelinePointers.remove(event.pointer);
    if (_timelinePointers.isEmpty) {
      _pinchStartDistance = 0;
      _pinchConsumedDrag = false;
    } else if (_timelinePointers.length < 2) {
      _pinchStartDistance = 0;
    }
  }

  void _beginClipDrag() {
    if (_pinchConsumedDrag) return;
    _dragBefore = _project;
    _dragChanged = false;
    _dragFrameRemainder = 0;
  }

  void _moveClipDuringDrag(
    String trackId,
    String clipId,
    double deltaDx,
    double laneWidth,
  ) {
    if (_pinchConsumedDrag || laneWidth <= 0) return;
    _dragFrameRemainder += deltaDx / laneWidth * _durationFrames;
    final deltaFrames = _dragFrameRemainder.truncate();
    _dragFrameRemainder -= deltaFrames;
    if (deltaFrames == 0) return;
    final clip = _findClip(trackId, clipId);
    if (clip == null) return;
    final next = TimelineEditing.moveClip(
      _project,
      trackId: trackId,
      clipId: clipId,
      startFrame: clip.startFrame + deltaFrames,
    );
    if (next.encode() != _project.encode()) {
      setState(() => _project = next);
      _dragChanged = true;
    }
  }

  void _finishClipDrag() {
    if (_pinchConsumedDrag) {
      _dragBefore = null;
      _dragChanged = false;
      return;
    }
    final before = _dragBefore;
    _dragBefore = null;
    if (before == null || !_dragChanged) return;
    _undoStack.add(before);
    if (_undoStack.length > 100) _undoStack.removeAt(0);
    _redoStack.clear();
    _scheduleAutosave();
  }

  void _splitSelectedClip() {
    final trackId = _selectedTrackId;
    final clipId = _selectedClipId;
    if (trackId == null || clipId == null) return;
    final next = TimelineEditing.splitClip(
      _project,
      trackId: trackId,
      clipId: clipId,
      splitFrame: _safePlayhead,
      newClipId:
          'clip_' + DateTime.now().microsecondsSinceEpoch.toString(),
    );
    if (next == null) {
      _showMessage('Geser playhead ke dalam area klip untuk melakukan split.');
      return;
    }
    final track = next.tracks.firstWhere((item) => item.id == trackId);
    final right = track.clips.firstWhere(
      (clip) =>
          clip.startFrame == _safePlayhead &&
          clip.id != clipId,
    );
    _applyEdit(next);
    _selectClip(trackId, right.id);
  }

  void _deleteSelectedClip() {
    final trackId = _selectedTrackId;
    final clipId = _selectedClipId;
    if (trackId == null || clipId == null) return;
    final next = TimelineEditing.deleteClip(
      _project,
      trackId: trackId,
      clipId: clipId,
    );
    if (next.encode() == _project.encode()) return;
    _applyEdit(next);
    setState(_repairSelection);
  }

  void _addTrack(TrackKind kind) {
    final id = 'track_' + DateTime.now().microsecondsSinceEpoch.toString();
    final clipId = id + '_clip';
    final start = _safePlayhead.clamp(0, _durationFrames - 1).toInt();
    final duration = math.min(90, _durationFrames - start).toInt();
    final label = switch (kind) {
      TrackKind.video => 'Video',
      TrackKind.audio => 'Audio',
      TrackKind.image => 'Image',
      TrackKind.text => 'Text',
      TrackKind.shape => 'Shape',
      TrackKind.adjustment => 'Adjustment',
    };
    final existing = _project.tracks.where((track) => track.kind == kind).length;
    final next = TimelineEditing.addTrack(
      _project,
      trackId: id,
      name: label + ' ' + (existing + 1).toString(),
      kind: kind,
      initialClip: TimelineClip(
        id: clipId,
        startFrame: start,
        durationFrames: math.max(1, duration).toInt(),
      ),
    );
    _applyEdit(next);
    _selectClip(id, clipId);
  }

  Future<void> _importMedia(TrackKind kind) async {
    if (_mediaImportBusy) return;
    setState(() => _mediaImportBusy = true);
    try {
      final service = widget.mediaImporter ?? FileSystemMediaImportService();
      final imported = await service.pickAndImport(
        projectId: _project.id,
        kind: kind,
        frameRateNumerator: _project.frameRateNumerator,
        frameRateDenominator: _project.frameRateDenominator,
      );
      if (!mounted || imported.isEmpty) return;
      final next = TimelineEditing.addAssetsToLibrary(_project, imported);
      if (next.encode() == _project.encode()) {
        _showMessage('Media tersebut sudah ada di library project.');
        return;
      }
      _applyEdit(next);
      _showMessage('${imported.length} media berhasil diimpor ke library.');
    } catch (error) {
      _showMessage('Import media gagal: ${error.toString()}');
    } finally {
      if (mounted) setState(() => _mediaImportBusy = false);
    }
  }

  void _placeAssetOnTimeline(AssetReference asset) {
    final trackId = 'track_' + DateTime.now().microsecondsSinceEpoch.toString();
    final clipId = trackId + '_clip';
    final next = TimelineEditing.placeAssetOnTimeline(
      _project,
      assetId: asset.id,
      trackId: trackId,
      clipId: clipId,
      startFrame: _safePlayhead,
      fallbackDurationFrames: _fps * 5,
    );
    if (next.encode() == _project.encode()) {
      _showMessage('Media tidak dapat ditambahkan ke timeline.');
      return;
    }
    _applyEdit(next);
    _selectClip(trackId, clipId);
    _showMessage('Media ditambahkan ke timeline.');
  }

  void _showMediaLibrary() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final assets = _project.assets;
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.78,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'MEDIA LIBRARY',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.3,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close media library',
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const Text(
                        'Import files from your device. Imported media is copied into this app\'s private project storage.',
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _mediaImportBusy
                                ? null
                                : () async {
                                    await _importMedia(TrackKind.video);
                                    if (sheetContext.mounted) {
                                      setSheetState(() {});
                                    }
                                  },
                            icon: const Icon(Icons.video_library_outlined),
                            label: const Text('Video'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _mediaImportBusy
                                ? null
                                : () async {
                                    await _importMedia(TrackKind.image);
                                    if (sheetContext.mounted) {
                                      setSheetState(() {});
                                    }
                                  },
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('Image'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _mediaImportBusy
                                ? null
                                : () async {
                                    await _importMedia(TrackKind.audio);
                                    if (sheetContext.mounted) {
                                      setSheetState(() {});
                                    }
                                  },
                            icon: const Icon(Icons.audio_file_outlined),
                            label: const Text('Audio'),
                          ),
                        ],
                      ),
                      if (_mediaImportBusy) ...[
                        const SizedBox(height: 10),
                        const LinearProgressIndicator(minHeight: 2),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        'PROJECT ASSETS • ${assets.length}',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: assets.isEmpty
                            ? const Center(
                                child: Text(
                                  'No media yet. Import a video, image, or audio file.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white54),
                                ),
                              )
                            : ListView.separated(
                                itemCount: assets.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(color: Colors.white10),
                                itemBuilder: (context, index) {
                                  final asset = assets[index];
                                  final sourceExists =
                                      File(asset.uri).existsSync();
                                  final thumbnailPath = asset.thumbnailUri ??
                                      (asset.kind == TrackKind.image
                                          ? asset.uri
                                          : null);
                                  final thumbnailExists = thumbnailPath != null &&
                                      File(thumbnailPath).existsSync();
                                  final metadata = <String>[
                                    asset.kind.name.toUpperCase(),
                                    if (asset.width != null && asset.height != null)
                                      '${asset.width}×${asset.height}',
                                    if (asset.durationMilliseconds != null)
                                      _formatMediaDuration(
                                        asset.durationMilliseconds!,
                                      ),
                                    if (asset.fileSizeBytes != null)
                                      _formatMediaSize(asset.fileSizeBytes!),
                                  ].join(' • ');
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: SizedBox(
                                        width: 54,
                                        height: 48,
                                        child: thumbnailExists
                                            ? Image.file(
                                                File(thumbnailPath),
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) =>
                                                    _mediaTypeIcon(asset.kind),
                                              )
                                            : _mediaTypeIcon(asset.kind),
                                      ),
                                    ),
                                    title: Text(
                                      asset.displayName ?? asset.id,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      sourceExists
                                          ? metadata
                                          : '$metadata • FILE MISSING',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 10,
                                      ),
                                    ),
                                    trailing: IconButton(
                                      tooltip: sourceExists
                                          ? 'Add to timeline'
                                          : 'Source file missing',
                                      onPressed: sourceExists
                                          ? () {
                                              _placeAssetOnTimeline(asset);
                                              Navigator.pop(sheetContext);
                                            }
                                          : null,
                                      icon: const Icon(
                                        Icons.add_circle_outline_rounded,
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _mediaTypeIcon(TrackKind kind) {
    final icon = switch (kind) {
      TrackKind.video => Icons.movie_outlined,
      TrackKind.image => Icons.image_outlined,
      TrackKind.audio => Icons.audio_file_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
    return ColoredBox(
      color: Colors.white10,
      child: Icon(icon, color: _accent, size: 24),
    );
  }

  String _formatMediaDuration(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    final minutes = seconds ~/ 60;
    return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  String _formatMediaSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  Future<void> _renameSelectedTrack(String trackId) async {
    final track = _findTrack(trackId);
    if (track == null) return;
    var draftName = track.name;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename track'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Track name'),
          onChanged: (value) => draftName = value,
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draftName.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    _applyEdit(
      TimelineEditing.renameTrack(
        _project,
        trackId: trackId,
        name: name,
      ),
    );
  }

  void _showInspector() {
    final trackId = _selectedTrackId;
    final clipId = _selectedClipId;
    final track = _findTrack(trackId);
    final clip = _findClip(trackId, clipId);
    if (track == null || clip == null || trackId == null || clipId == null) {
      _showMessage('Pilih klip terlebih dahulu.');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final currentTrack = _findTrack(trackId);
            final currentClip = _findClip(trackId, clipId);
            if (currentTrack == null || currentClip == null) {
              return const SizedBox.shrink();
            }
            final start = currentClip.startFrame / _fps;
            final end = currentClip.endFrame / _fps;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'CLIP INSPECTOR',
                            style: TextStyle(
                              letterSpacing: 1.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Rename track',
                          onPressed: () {
                            Navigator.pop(context);
                            _renameSelectedTrack(trackId);
                          },
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ],
                    ),
                    Text(
                      currentTrack.name,
                      style: const TextStyle(
                        color: _accent,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Start  ' +
                          start.toStringAsFixed(2) +
                          's     End  ' +
                          end.toStringAsFixed(2) +
                          's     Duration  ' +
                          (currentClip.durationFrames / _fps)
                              .toStringAsFixed(2) +
                          's',
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'TRIM START',
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.white54,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => setSheetState(() {
                              _applyEdit(
                                TimelineEditing.trimClipStart(
                                  _project,
                                  trackId: trackId,
                                  clipId: clipId,
                                  deltaFrames: -(_fps ~/ 2),
                                ),
                              );
                            }),
                            child: const Text('Extend 0.5s'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.tonal(
                            onPressed: () => setSheetState(() {
                              _applyEdit(
                                TimelineEditing.trimClipStart(
                                  _project,
                                  trackId: trackId,
                                  clipId: clipId,
                                  deltaFrames: _fps ~/ 2,
                                ),
                              );
                            }),
                            child: const Text('Trim 0.5s'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'TRIM END',
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.white54,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => setSheetState(() {
                              _applyEdit(
                                TimelineEditing.trimClipEnd(
                                  _project,
                                  trackId: trackId,
                                  clipId: clipId,
                                  durationDeltaFrames: -(_fps ~/ 2),
                                ),
                              );
                            }),
                            child: const Text('Trim 0.5s'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.tonal(
                            onPressed: () => setSheetState(() {
                              _applyEdit(
                                TimelineEditing.trimClipEnd(
                                  _project,
                                  trackId: trackId,
                                  clipId: clipId,
                                  durationDeltaFrames: _fps ~/ 2,
                                ),
                              );
                            }),
                            child: const Text('Extend 0.5s'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Perubahan tersimpan otomatis. Media asli belum tersedia sebelum Phase 2.',
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101116),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101116),
        titleSpacing: 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'FLUTTER FRAME',
              style: TextStyle(
                fontSize: 13,
                letterSpacing: 1.6,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              _project.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Open project',
            onPressed: (!_storageReady || _storageBusy) ? null : _openProject,
            icon: const Icon(Icons.folder_open_outlined),
          ),
          IconButton(
            tooltip: 'Media library',
            onPressed: _showMediaLibrary,
            icon: const Icon(Icons.perm_media_outlined),
          ),
          IconButton(
            tooltip: 'Save project',
            onPressed: (!_storageReady || _storageBusy) ? null : _saveProject,
            icon: const Icon(Icons.save_outlined),
          ),
          IconButton(
            tooltip: 'New project',
            onPressed: (!_storageReady || _storageBusy) ? null : _newProject,
            icon: const Icon(Icons.add_box_outlined),
          ),
          IconButton(
            tooltip: 'Undo',
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.tonal(
              onPressed: () => _showMessage(
                'Export video belum tersedia; pipeline masuk Phase 7.',
              ),
              child: const Text('Export'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(flex: 5, child: _preview()),
            _transport(),
            Expanded(flex: 5, child: _timeline()),
            _toolBar(),
          ],
        ),
      ),
    );
  }

  Widget _preview() {
    final active = _project.evaluateAtFrame(_safePlayhead);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF08090D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Center(
        child: AspectRatio(
          aspectRatio: _project.width / _project.height,
          child: Container(
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF24233B),
                  Color(0xFF101116),
                  Color(0xFF32234A),
                ],
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              children: [
                const Positioned(
                  left: 18,
                  bottom: 20,
                  child: Text(
                    'YOUR NEXT\nFRAME STARTS HERE',
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.05,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Text(
                        'PREVIEW • ' +
                            _project.width.toString() +
                            ':' +
                            _project.height.toString() +
                            ' • ' +
                            active.length.toString() +
                            ' LAYERS',
                        style: const TextStyle(
                          fontSize: 9,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ),
                ),
                const Positioned(
                  right: 18,
                  bottom: 18,
                  child: Icon(
                    Icons.movie_creation_outlined,
                    size: 28,
                    color: Colors.white38,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _transport() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          Text(
            _formatFrame(_safePlayhead),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Go to start',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _playheadFrame = 0),
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          IconButton.filled(
            tooltip: 'Playback not implemented',
            onPressed: null,
            icon: const Icon(Icons.play_arrow_rounded),
          ),
          IconButton(
            tooltip: 'Go to end',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(
              () => _playheadFrame = _durationFrames,
            ),
            icon: const Icon(Icons.skip_next_rounded),
          ),
          const Spacer(),
          Text(
            _formatFrame(_durationFrames),
            style: const TextStyle(fontSize: 12, color: Colors.white54),
          ),
        ],
      ),
    );
  }

  Widget _timeline() {
    final selected = _findTrack(_selectedTrackId);
    return Listener(
      key: const ValueKey('timeline-gesture-surface'),
      onPointerDown: _onTimelinePointerDown,
      onPointerMove: _onTimelinePointerMove,
      onPointerUp: _onTimelinePointerEnd,
      onPointerCancel: _onTimelinePointerEnd,
      child: Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                'TIMELINE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
              const Spacer(),
              if (selected != null)
                IconButton(
                  tooltip: 'Clip inspector',
                  visualDensity: VisualDensity.compact,
                  onPressed: _showInspector,
                  icon: const Icon(Icons.tune_rounded, size: 17),
                ),
              IconButton(
                tooltip: 'Split clip',
                visualDensity: VisualDensity.compact,
                onPressed: _splitSelectedClip,
                icon: const Icon(Icons.content_cut_rounded, size: 17),
              ),
              IconButton(
                tooltip: 'Delete clip',
                visualDensity: VisualDensity.compact,
                onPressed: _selectedClipId == null ? null : _deleteSelectedClip,
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
              ),
              PopupMenuButton<TrackKind>(
                tooltip: 'Add track',
                icon: const Icon(Icons.add_rounded, size: 19),
                onSelected: _addTrack,
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: TrackKind.video,
                    child: Text('Add video track'),
                  ),
                  PopupMenuItem(
                    value: TrackKind.audio,
                    child: Text('Add audio track'),
                  ),
                  PopupMenuItem(
                    value: TrackKind.text,
                    child: Text('Add text track'),
                  ),
                  PopupMenuItem(
                    value: TrackKind.shape,
                    child: Text('Add shape track'),
                  ),
                  PopupMenuItem(
                    value: TrackKind.adjustment,
                    child: Text('Add adjustment track'),
                  ),
                ],
              ),
              Text(
                '${(_timelineZoom * 100).round()}%',
                key: const ValueKey('timeline-zoom-value'),
                style: const TextStyle(
                  fontSize: 9,
                  color: Colors.white54,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IconButton(
                key: const ValueKey('timeline-zoom-control'),
                tooltip: 'Zoom timeline',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(
                  () => _timelineZoom = _timelineZoom >= 4
                      ? 0.5
                      : math.min(4, _timelineZoom + 0.5).toDouble(),
                ),
                icon: const Icon(Icons.zoom_in_rounded, size: 17),
              ),
            ],
          ),
          SizedBox(
            height: 20,
            child: Row(
              children: List.generate(6, (index) {
                final second = _durationSeconds * index / 5;
                return Expanded(
                  child: Text(
                    second.toStringAsFixed(0) + 's',
                    textAlign: index == 0
                        ? TextAlign.left
                        : index == 5
                            ? TextAlign.right
                            : TextAlign.center,
                    style: const TextStyle(
                      fontSize: 9,
                      color: Colors.white38,
                    ),
                  ),
                );
              }),
            ),
          ),
          Expanded(
            child: _project.tracks.isEmpty
                ? const Center(
                    child: Text(
                      'No tracks yet. Use + to add a track.',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  )
                : ReorderableListView.builder(
                    padding: EdgeInsets.zero,
                    buildDefaultDragHandles: false,
                    itemCount: _project.tracks.length,
                    onReorderItem: (oldIndex, newIndex) {
                      _applyEdit(
                        TimelineEditing.reorderTrack(
                          _project,
                          trackId: _project.tracks[oldIndex].id,
                          newIndex: newIndex,
                        ),
                      );
                    },
                    itemBuilder: (context, index) {
                      final track = _project.tracks[index];
                      return KeyedSubtree(
                        key: ValueKey<String>(track.id),
                        child: _trackRow(track, index),
                      );
                    },
                  ),
          ),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Drag clips to move • Select a clip for trim controls',
              style: TextStyle(fontSize: 9, color: Colors.white38),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _trackRow(TimelineTrack track, int index) {
    final trackSelected = track.id == _selectedTrackId;
    return SizedBox(
      height: 54,
      child: Row(
        children: [
          SizedBox(
            width: 94,
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Tooltip(
                    message: 'Reorder track: ${track.name}',
                    child: const SizedBox(
                      width: 25,
                      height: 44,
                      child: Icon(
                        Icons.drag_handle_rounded,
                        size: 16,
                        color: Colors.white38,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _selectedTrackId = track.id;
                        _selectedClipId = track.clips.isEmpty
                            ? null
                            : track.clips.first.id;
                      });
                    },
                    onLongPress: () => _renameSelectedTrack(track.id),
                    child: Container(
                      padding: const EdgeInsets.only(left: 2, right: 3),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: trackSelected
                            ? Colors.white10
                            : Colors.transparent,
                        border: const Border(
                          bottom: BorderSide(color: Colors.white10),
                        ),
                      ),
                      child: Text(
                        track.name.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                          color: trackSelected ? _accent : Colors.white54,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final visibleWidth = constraints.maxWidth;
                final contentWidth = visibleWidth * _timelineZoom;
                return ClipRect(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: contentWidth,
                      height: 54,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (details) =>
                            _setPlayhead(details.localPosition.dx, contentWidth),
                        onHorizontalDragUpdate: (details) => _setPlayhead(
                          details.localPosition.dx,
                          contentWidth,
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: Container(
                                decoration: const BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(color: Colors.white10),
                                  ),
                                ),
                              ),
                            ),
                            ...track.clips.map((clip) {
                              final isSelected = clip.id == _selectedClipId &&
                                  track.id == _selectedTrackId;
                              final left = clip.startFrame /
                                  _durationFrames *
                                  contentWidth;
                              final clipWidth = math.max(
                                26.0,
                                clip.durationFrames /
                                    _durationFrames *
                                    contentWidth,
                              ).toDouble();
                              return Positioned(
                                left: left,
                                top: 7,
                                bottom: 7,
                                width: clipWidth,
                                child: GestureDetector(
                                  onTap: () => _selectClip(track.id, clip.id),
                                  onHorizontalDragStart: (_) {
                                    _selectClip(track.id, clip.id);
                                    _beginClipDrag();
                                  },
                                  onHorizontalDragUpdate: (details) =>
                                      _moveClipDuringDrag(
                                    track.id,
                                    clip.id,
                                    details.delta.dx,
                                    contentWidth,
                                  ),
                                  onHorizontalDragEnd: (_) =>
                                      _finishClipDrag(),
                                  child: Container(
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _trackColor(track.kind).withValues(
                                        alpha: isSelected ? 0.95 : 0.62,
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                      border: isSelected
                                          ? Border.all(
                                              color: Colors.white,
                                              width: 1.3,
                                            )
                                          : null,
                                    ),
                                    child: Text(
                                      track.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.clip,
                                      style: const TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                            Positioned(
                              left: (_safePlayhead /
                                      _durationFrames *
                                      contentWidth)
                                  .clamp(0, contentWidth - 1),
                              top: 0,
                              bottom: 0,
                              child: IgnorePointer(
                                child: Container(
                                  width: 2,
                                  color: const Color(0xFFFF6F91),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolBar() {
    const tools = [
      ('Transform', Icons.open_with_rounded),
      ('Effects', Icons.auto_awesome_rounded),
      ('Keyframes', Icons.diamond_outlined),
      ('Text', Icons.title_rounded),
      ('Layers', Icons.layers_outlined),
    ];
    return Container(
      height: 70,
      decoration: const BoxDecoration(
        color: _panel,
        border: Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: tools.map((tool) {
          final selected = _activeTool == tool.$1;
          return InkWell(
            onTap: () {
              setState(() => _activeTool = tool.$1);
              switch (tool.$1) {
                case 'Transform':
                  _showInspector();
                  break;
                case 'Text':
                  _addTrack(TrackKind.text);
                  break;
                case 'Effects':
                case 'Keyframes':
                  _showMessage(
                    tool.$1 + ' editor akan dibangun pada Phase 5.',
                  );
                  break;
                case 'Layers':
                  _showMessage('Pilih track pada timeline untuk mengelolanya.');
                  break;
              }
            },
            child: SizedBox(
              width: 66,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    tool.$2,
                    size: 20,
                    color: selected ? _accent : Colors.white54,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    tool.$1,
                    style: TextStyle(
                      fontSize: 9,
                      color: selected ? Colors.white : Colors.white54,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Color _trackColor(TrackKind kind) {
    return switch (kind) {
      TrackKind.text => const Color(0xFF8B7CFF),
      TrackKind.shape => const Color(0xFF4FB7B0),
      TrackKind.video => const Color(0xFF4D83C7),
      TrackKind.image => const Color(0xFF4D9B88),
      TrackKind.audio => const Color(0xFFB778C8),
      TrackKind.adjustment => const Color(0xFF777B88),
    };
  }

  String _formatFrame(int frame) {
    final seconds = frame * _project.frameRateDenominator /
        _project.frameRateNumerator;
    final whole = seconds.floor();
    final frames = frame % _fps;
    return (whole ~/ 60).toString().padLeft(2, '0') +
        ':' +
        (whole % 60).toString().padLeft(2, '0') +
        ':' +
        frames.toString().padLeft(2, '0');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
