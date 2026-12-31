import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode, kProfileMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/indonesian_text.dart';

import '../data/media_import_service.dart';
import '../data/project_repository.dart';
import '../data/clip_preset_repository.dart';
import '../data/content_bundle_repository.dart';
import '../domain/clip_attribute_model.dart';
import '../domain/animation_effect_model.dart';
import '../domain/project_model.dart';
import '../domain/timeline_editing.dart';
import '../engine/android_frame_provider.dart';
import '../engine/native_hardware_buffer_playback.dart';
import '../engine/native_renderer_texture.dart';
import '../engine/playback_frame_driver.dart';
import '../engine/playback_scheduler.dart';
import '../engine/persistent_preview_playback_controller.dart';
import '../engine/preview_frame_controller.dart';
import 'persistent_playback_diagnostics_sheet.dart';
import 'persistent_preview_playback_sheet.dart';
import '../widgets/project_setup_dialog.dart';
import '../widgets/clip_preset_library_sheet.dart';
import '../widgets/content_bundle_manager_sheet.dart';
import '../widgets/editor_preset_thumbnail.dart';


EffectGraph _effectGraphFor(String preset, double intensity) {
  if (preset == 'none') return const EffectGraph();
  final kind = switch (preset) {
    'blur' => EffectNodeKind.blur,
    'opacity' || 'fade' => EffectNodeKind.opacity,
    _ => EffectNodeKind.colorAdjust,
  };
  final params = switch (preset) {
    'blur' => {'sigma': 2 + intensity * 14},
    'brightness' => {'brightness': intensity * .8 - .4},
    'opacity' || 'fade' => {'opacity': 1 - intensity * .65},
    'mono' => {'saturation': 0.0},
    'warm' => {'temperature': .32},
    'cool' => {'temperature': -.32},
    'contrast' => {'contrast': 1.28},
    _ => const <String, double>{},
  };
  return EffectGraph(nodes: [
    const EffectGraphNode(id: 'source', kind: EffectNodeKind.source),
    EffectGraphNode(id: 'effect', kind: kind, inputs: const ['source'], parameters: params),
    const EffectGraphNode(id: 'output', kind: EffectNodeKind.output, inputs: ['effect']),
  ], outputNodeId: 'output');
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    this.repository,
    this.initialProject,
    this.initialProjectName,
    this.initialProjectSettings,
    this.autoSaveNewProject = false,
    this.mediaImporter,
  });

  final ProjectStore? repository;
  final EditorProject? initialProject;
  final String? initialProjectName;
  final ProjectSetupData? initialProjectSettings;
  final bool autoSaveNewProject;
  final MediaImportService? mediaImporter;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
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
  final Set<String> _selectedClipIds = {};
  bool _multiSelectMode = false;
  ClipAttributeSnapshot? _attributeClipboard;
  String? _focusedTimelineCategory;
  int _playheadFrame = 72;
  String _activeTool = 'Transform';
  double _timelineZoom = 1;
  final ScrollController _rulerScrollController = ScrollController();
  final Map<String, ScrollController> _trackScrollControllers = {};
  bool _syncingTimelineScroll = false;
  bool _timelineInitialPositionScheduled = false;
  double _timelineLaneWidth = 320;
  double _timelineHeight = 300;
  final TransformationController _previewTransformationController =
      TransformationController();
  EditorProject? _objectDragBefore;
  bool _objectDragChanged = false;
  TransformData? _objectGestureStartTransform;
  String? _objectGestureTrackId;
  String? _objectGestureClipId;
  TransformData? _transformHandleStart;
  final GlobalKey _previewSelectedObjectKey = GlobalKey();
  Offset? _transformHandleStartPointer;
  Offset? _transformHandleStartCenter;
  double _transformHandleStartRadius = 0;
  double _transformHandleStartAngle = 0;
  int? _transformHandlePointerId;
  final Map<int, Offset> _objectPointers = {};
  Map<int, Offset> _objectGestureStartPointers = {};
  double _previewZoom = 1;
  bool _previewPanMode = false;
  bool _previewToolsExpanded = false;
  bool _previewGridVisible = false;
  bool _previewCenterGuidesVisible = false;
  bool _previewSafeAreaVisible = false;
  bool _previewSnapXActive = false;
  bool _previewSnapYActive = false;
  final Map<String, AndroidFrameSource> _previewFrameSources = {};
  late final AndroidFrameProvider _androidFrameProvider;
  late final NativeFirstPersistentPlaybackFrameSource _persistentPlaybackFrameSource;
  late final PreviewFrameController _previewFrameController;
  late final PersistentPreviewPlaybackController _persistentPreviewPlaybackController;
  bool _previewSyncScheduled = false;
  late final Ticker _playbackTicker;
  PlaybackFrameDriver? _playbackFrameDriver;
  bool _isPlaying = false;
  bool _playbackRequested = false;
  bool _playbackHandoffQueued = false;
  bool _persistentSegmentTransitionQueued = false;
  int _playbackSessionToken = 0;
  int _persistentSegmentEndFrame = 0;
  String? _persistentPlaybackFailureClipId;
  OverlayEntry? _clipInspectorOverlay;
  double? _playbackScrollNotificationTarget;

  final List<EditorProject> _undoStack = [];
  final List<EditorProject> _redoStack = [];
  EditorProject? _dragBefore;
  bool _dragChanged = false;
  double _dragFrameRemainder = 0;
  String? _clipDragAxis;
  String? _clipDragTrackId;
  String? _clipDragClipId;
  String? _clipDragCategory;
  int _clipDragStartLaneIndex = -1;
  List<String> _clipDragStartLaneIds = [];
  int _clipDragLastTargetIndex = -1;
  double _clipDragLastDx = 0;
  final Map<int, Offset> _timelinePointers = {};
  final Map<int, Offset> _timelinePointerOrigins = {};
  double _pinchStartDistance = 0;
  double _pinchStartZoom = 1;
  bool _pinchConsumedDrag = false;

  static const _accent = Color(0xFFB9AEFF);
  static const _panel = Color(0xFF181A22);
  static const double _previewCenterSnapRadius = 5.0;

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
  double get _timelineScaleWidth =>
      math.max(1.0, _timelineLaneWidth * _timelineZoom).toDouble();

  // Target roughly 8 logical pixels per frame at maximum zoom so the ruler
  // can expose individual frames while keeping the zoom limit project-aware.
  double get _maxTimelineZoom =>
      (8.0 * _durationFrames / math.max(90.0, _timelineLaneWidth))
          .clamp(4.0, 128.0)
          .toDouble();
  static const double _timelineGutterWidth = 64;
  bool _trackHeadersVisible = true;

  double get _timelineGutter =>
      _trackHeadersVisible ? _timelineGutterWidth : 8;

  double get _timelineCenterOffset =>
      math.max(0.0, (_timelineLaneWidth - _timelineGutter) / 2)
          .toDouble();
  double get _timelineContentWidth =>
      _timelineLaneWidth + _timelineScaleWidth;

  ScrollController _trackScrollController(String trackId) {
    return _trackScrollControllers.putIfAbsent(
      trackId,
      () => ScrollController(
        initialScrollOffset: _rulerScrollController.hasClients
            ? _rulerScrollController.offset
            : 0,
      ),
    );
  }

  void _syncTimelineScroll(double offset, {bool fromPlayback = false}) {
    if (_syncingTimelineScroll) return;
    final scaleWidth = _timelineScaleWidth;
    final resolvedOffset = offset.clamp(0.0, scaleWidth).toDouble();
    final frame = (resolvedOffset / scaleWidth * _durationFrames)
        .round()
        .clamp(0, _durationFrames)
        .toInt();

    // Timeline interaction is intentionally non-magnetic: the playhead
    // follows the requested scroll position without snapping to clip edges.
    if (fromPlayback) {
      _playbackScrollNotificationTarget = resolvedOffset;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_playbackScrollNotificationTarget == resolvedOffset) {
          _playbackScrollNotificationTarget = null;
        }
      });
    }
    _syncingTimelineScroll = true;
    final visibleTrackIds =
        _timelineTracksForDisplay.map((track) => track.id).toSet();
    final controllers = <ScrollController>[
      _rulerScrollController,
      for (final entry in _trackScrollControllers.entries)
        if (visibleTrackIds.contains(entry.key)) entry.value,
    ];
    for (final controller in controllers) {
      if (!controller.hasClients) continue;
      final target = resolvedOffset
          .clamp(0.0, controller.position.maxScrollExtent)
          .toDouble();
      if ((controller.offset - target).abs() > 0.5) {
        controller.jumpTo(target);
      }
    }
    _syncingTimelineScroll = false;
    if (mounted && frame != _safePlayhead) {
      debugPrint(
        '[FlutterFrameTimeline] scroll '
        'offset_px=${resolvedOffset.toStringAsFixed(1)} playhead_frame=$frame '
        'previous_frame=$_safePlayhead',
      );
      setState(() => _playheadFrame = frame);
    }
  }

  void _scheduleVisibleLaneSync() {
    final targetOffset =
        _rulerScrollController.hasClients ? _rulerScrollController.offset : 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncTimelineScroll(targetOffset);
    });
  }

  bool _handleTimelineScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.horizontal) {
      final playbackTarget = _playbackScrollNotificationTarget;
      final isPlaybackDriven = playbackTarget != null &&
          (notification.metrics.pixels - playbackTarget).abs() <= 1.0;
      if (!_syncingTimelineScroll && !isPlaybackDriven) _pausePlayback();
      _syncTimelineScroll(notification.metrics.pixels);
    }
    return false;
  }

  void _scrollTimelineToFrame(int frame) {
    _pausePlayback();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = frame.clamp(0, _durationFrames) /
          _durationFrames *
          _timelineScaleWidth;
      _syncTimelineScroll(target);
    });
  }

  void _changeTimelineZoom(double zoom) {
    _pausePlayback();
    final frameAtCenter = _safePlayhead;
    setState(() => _timelineZoom = zoom.clamp(0.5, _maxTimelineZoom).toDouble());
    _scrollTimelineToFrame(frameAtCenter);
  }

  double _rulerMajorStep(double scaleWidth) {
    final pixelsPerSecond = scaleWidth / math.max(0.001, _durationSeconds);
    for (final step in <double>[
      0.25, 0.5, 1, 2, 3, 5, 10, 15, 30, 60, 120, 300, 600,
    ]) {
      if (step * pixelsPerSecond >= 58) return step;
    }
    return 1800;
  }

  int _rulerFrameTickStep(double scaleWidth) {
    final pixelsPerFrame =
        scaleWidth / math.max(1, _durationFrames).toDouble();
    if (pixelsPerFrame >= 7) return 1;
    if (pixelsPerFrame >= 3.5) return 2;
    if (pixelsPerFrame >= 1.5) return 5;
    return 0;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _playbackTicker = createTicker((_) {
      final persistent = _persistentPreviewPlaybackController;
      if (persistent.isActive) {
        if (!persistent.onVsync()) _playbackTicker.stop();
        return;
      }
      final driver = _playbackFrameDriver;
      if (driver == null || !driver.onVsync()) {
        _playbackTicker.stop();
      }
    });
    final initialSettings = widget.initialProjectSettings;
    _project = widget.initialProject ??
        _starterProject(
          id: 'project_' + DateTime.now().microsecondsSinceEpoch.toString(),
          name: widget.initialProjectName ?? 'Komposisi Tanpa Judul',
          width: initialSettings?.width ?? 1080,
          height: initialSettings?.height ?? 1920,
          frameRate: initialSettings?.frameRate ?? 30,
        );
    final frameSourceResolver = MapAndroidFrameSourceResolver(_previewFrameSources);
    _androidFrameProvider = AndroidFrameProvider(
      sourceResolver: frameSourceResolver,
    );
    _persistentPlaybackFrameSource = NativeFirstPersistentPlaybackFrameSource(
      sourceResolver: frameSourceResolver,
      fallback: _androidFrameProvider,
    );
    _previewFrameController = PreviewFrameController(
      frameProvider: _androidFrameProvider,
    );
    _previewFrameController.addListener(_onPreviewFramesChanged);
    _persistentPreviewPlaybackController = PersistentPreviewPlaybackController(
      source: _persistentPlaybackFrameSource,
      preview: _previewFrameController,
      onPosition: _onPlaybackSnapshot,
    )..addListener(_onPersistentPlaybackStateChanged);
    _initializeStorage();
  }

  EditorProject _starterProject({
    required String id,
    required String name,
    required int width,
    required int height,
    required int frameRate,
  }) {
    final fps = frameRate;
    final duration = fps * 15;
    return EditorProject(
      id: id,
      name: name,
      width: width,
      height: height,
      frameRateNumerator: fps,
      durationFrames: duration,
      tracks: [
        TimelineTrack(
          id: id + '_track_text',
          name: 'Teks • Judul',
          kind: TrackKind.text,
          clips: [
            TimelineClip(
              id: id + '_clip_text',
              startFrame: 0,
              durationFrames: fps * 5 + fps ~/ 2,
              text: 'Judul Anda',
            ),
          ],
        ),
        TimelineTrack(
          id: id + '_track_shape',
          name: 'Bentuk • Aksen',
          kind: TrackKind.shape,
          clips: [
            TimelineClip(
              id: id + '_clip_shape',
              startFrame: fps + fps ~/ 5,
              durationFrames: fps * 7,
            ),
          ],
        ),
        TimelineTrack(
          id: id + '_track_video',
          name: 'Video utama',
          kind: TrackKind.video,
          isPrimaryVideo: true,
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
    _pausePlayback();
    _undoStack.add(_project);
    if (_undoStack.length > 100) _undoStack.removeAt(0);
    _redoStack.clear();
    setState(() => _project = next);
    _scheduleAutosave();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _pausePlayback();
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
    _pausePlayback();
    final next = _redoStack.removeLast();
    _undoStack.add(_project);
    setState(() {
      _project = next;
      _repairSelection();
    });
    _scheduleAutosave();
  }

  void _repairSelection() {
    final validIds = _project.tracks.expand((track) => track.clips).map((clip) => clip.id).toSet();
    _selectedClipIds.removeWhere((id) => !validIds.contains(id));
    if (_selectedTrackId == null) return;
    final selectedTrack = _findTrack(_selectedTrackId);
    if (selectedTrack == null) {
      _selectedTrackId = null;
      _selectedClipId = null;
      return;
    }
    if (_selectedClipId == null ||
        _findClip(_selectedTrackId, _selectedClipId) != null) {
      return;
    }
    // Undo/redo can invalidate a previously selected split/deleted clip.
    // Restore selection inside the same track; an intentional track-only
    // state remains null until the user explicitly selects a clip.
    _selectedClipId = selectedTrack.clips.isEmpty
        ? null
        : selectedTrack.clips.first.id;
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

  Future<void> _showEditorActions() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
              decoration: const BoxDecoration(
                color: Color(0xFF1D1A27),
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                border: Border(top: BorderSide(color: Colors.white12)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white30,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFF9D5BEA).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(Icons.folder_special_outlined,
                        color: Color(0xFFD6B2FF)),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PROJECT SPACE',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                                fontSize: 11)),
                        SizedBox(height: 3),
                        Text('Manage your creative work',
                            style: TextStyle(
                                color: Colors.white54, fontSize: 11)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: translateUiText('Close project menu'),
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _editorActionTile(
                context: sheetContext,
                value: 'open',
                icon: Icons.folder_open_rounded,
                title: 'Open project',
                subtitle: 'Continue an existing edit',
              ),
              _editorActionTile(
                context: sheetContext,
                value: 'media',
                icon: Icons.perm_media_outlined,
                title: 'Media library',
                subtitle: 'Browse imported videos, photos and audio',
              ),
              if (kDebugMode || kProfileMode)
                _editorActionTile(
                  context: sheetContext,
                  value: 'playback-diagnostics',
                  icon: Icons.speed_rounded,
                  title: 'Playback diagnostics',
                  subtitle: 'Measure persistent MediaCodec frame output',
                ),
              if (kDebugMode || kProfileMode)
                _editorActionTile(
                  context: sheetContext,
                  value: 'persistent-preview-playback',
                  icon: Icons.play_circle_outline_rounded,
                  title: 'Persistent Preview playback test',
                  subtitle: 'Connect scheduler, MediaCodec and Preview; show cadence/drop metrics',
                ),
              _editorActionTile(
                context: sheetContext,
                value: 'save',
                icon: Icons.save_outlined,
                title: 'Save project',
                subtitle: 'Save the current editing session',
              ),
              _editorActionTile(
                context: sheetContext,
                value: 'new',
                icon: Icons.add_box_outlined,
                title: 'New project',
                subtitle: 'Start with a fresh canvas and frame rate',
              ),
              const Divider(color: Colors.white12, height: 22),
              _editorActionTile(context: sheetContext, value: 'bundle-manager',
                icon: Icons.inventory_2_outlined, title: 'Content Bundle Manager',
                subtitle: 'Install offline effects, animations, transitions, text and shapes'),
              _editorActionTile(context: sheetContext, value: 'preset-library',
                icon: Icons.bookmarks_outlined, title: 'Clip Preset Library',
                subtitle: 'Save, favorite and reuse clip attributes'),
              _editorActionTile(context: sheetContext, value: 'multi-select',
                icon: Icons.library_add_check_outlined, title: 'Multi-selection',
                subtitle: _multiSelectMode ? 'Turn off multi-selection' : 'Select multiple timeline clips'),
              _editorActionTile(context: sheetContext, value: 'copy-attributes',
                icon: Icons.copy_all_outlined, title: 'Copy Attributes',
                subtitle: 'Copy visual style from the selected clip'),
              _editorActionTile(context: sheetContext, value: 'paste-attributes',
                icon: Icons.content_paste_go_outlined, title: 'Paste Attributes',
                subtitle: 'Apply copied style to compatible selected clips'),
              _editorActionTile(context: sheetContext, value: 'delete-selected',
                icon: Icons.delete_sweep_outlined, title: 'Delete Selected Clips',
                subtitle: 'Batch delete all unlocked selected clips'),
              _editorActionTile(context: sheetContext, value: 'duplicate-selected',
                icon: Icons.control_point_duplicate, title: 'Duplicate Selected Clips',
                subtitle: 'Duplicate into free space in each lane'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        if (_storageReady && !_storageBusy) _openProject();
        break;
      case 'media':
        _showMediaLibrary();
        break;
      case 'playback-diagnostics':
        _showPlaybackDiagnostics();
        break;
      case 'persistent-preview-playback':
        _showPersistentPreviewPlayback();
        break;
      case 'save':
        if (_storageReady && !_storageBusy) _saveProject();
        break;
      case 'new':
        if (_storageReady && !_storageBusy) _newProject();
        break;
      case 'bundle-manager':
        _showBundleManager();
        break;
      case 'preset-library':
        _showPresetLibrary();
        break;
      case 'multi-select':
        setState(() {
          _multiSelectMode = !_multiSelectMode;
          if (!_multiSelectMode) {
            _selectedClipIds
              ..clear()
              ..addAll(_selectedClipId == null ? const [] : [_selectedClipId!]);
          }
        });
        _showMessage(_multiSelectMode ? 'Multi-selection aktif. Tap klip untuk memilih beberapa.' : 'Multi-selection nonaktif.');
        break;
      case 'copy-attributes':
        _copySelectedAttributes();
        break;
      case 'paste-attributes':
        _pasteSelectedAttributes();
        break;
      case 'delete-selected':
        _deleteSelectedClips();
        break;
      case 'duplicate-selected':
        _duplicateSelectedClips();
        break;
    }
  }

  Future<void> _showPersistentPreviewPlayback() async {
    if (!(kDebugMode || kProfileMode)) return;
    _pausePlayback();
    final activeVideos = _project
        .evaluateAtFrame(_safePlayhead)
        .where((item) =>
            item.track.kind == TrackKind.video &&
            item.clip.assetId != null)
        .toList(growable: false);
    if (activeVideos.length != 1) {
      _showMessage(
        'Untuk tes 4.7, posisikan playhead pada tepat satu video aktif. Komposisi multi-video belum termasuk gate ini.',
      );
      return;
    }

    final evaluated = activeVideos.single;
    final asset = _findAsset(evaluated.clip.assetId);
    if (asset == null || asset.kind != TrackKind.video || asset.uri.trim().isEmpty) {
      _showMessage('Source video pada clip ini tidak tersedia.');
      return;
    }
    _previewFrameSources
      ..clear()
      ..addEntries(
        _project.assets
            .where((item) => item.kind == TrackKind.video)
            .map((item) => MapEntry(
                  item.id,
                  AndroidFrameSource(path: item.uri),
                )),
      );

    final controller = _persistentPreviewPlaybackController;
    try {
      await controller.start(
        clipId: evaluated.clip.id,
        assetId: asset.id,
        clipStartFrame: evaluated.clip.startFrame,
        clipEndFrame: evaluated.clip.endFrame,
        initialTimelineFrame: _safePlayhead,
        sourceFrameAtStart: evaluated.sourceFrame,
        frameRateNumerator: _project.frameRateNumerator,
        frameRateDenominator: _project.frameRateDenominator,
        projectDurationFrames: _durationFrames,
      );
      if (!mounted) {
        await controller.stop();
        return;
      }
      if (controller.isRunning && !_playbackTicker.isActive) {
        _playbackTicker.start();
      }
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF1D1C26),
        builder: (_) => PersistentPreviewPlaybackSheet(
          controller: controller,
          onStop: () => Navigator.of(context).pop(),
          onSeekForward: () {
            final target = (_safePlayhead + _fps)
                .clamp(evaluated.clip.startFrame, evaluated.clip.endFrame - 1)
                .toInt();
            unawaited(
              controller.seekToFrame(target).then((_) {
                if (mounted &&
                    controller.isRunning &&
                    !_playbackTicker.isActive) {
                  _playbackTicker.start();
                }
              }).catchError((error) {
                _showMessage('Persistent seek failed: ' + error.toString());
              }),
            );
          },
        ),
      );
    } catch (error) {
      _showMessage('Persistent Preview test gagal: ' + error.toString());
    } finally {
      if (_playbackTicker.isActive) _playbackTicker.stop();
      await controller.stop();
      _schedulePreviewFrameSync();
    }
  }
  Future<void> _showPlaybackDiagnostics() async {
    _pausePlayback();
    final videoAssets = _project.assets
        .where((asset) =>
            asset.kind == TrackKind.video && asset.uri.trim().isNotEmpty)
        .toList(growable: false);
    if (videoAssets.isEmpty) {
      _showMessage('Import a video before opening playback diagnostics.');
      return;
    }

    _previewFrameSources
      ..clear()
      ..addEntries(
        videoAssets.map(
          (asset) => MapEntry(
            asset.id,
            AndroidFrameSource(path: asset.uri),
          ),
        ),
      );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (_) => PersistentPlaybackDiagnosticsSheet(
        provider: _androidFrameProvider,
        videoAssets: videoAssets,
      ),
    );
  }

  Widget _editorActionTile({
    required BuildContext context,
    required String value,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: Colors.white.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: () => Navigator.pop(context, value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFAE79E8).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon,
                      color: const Color(0xFFD0A4FF), size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 10)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: Colors.white38, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }


  List<(TimelineTrack, TimelineClip)> get _selectedClipEntries {
    final ids = _selectedClipIds.isNotEmpty ? _selectedClipIds :
      (_selectedClipId == null ? <String>{} : {_selectedClipId!});
    return [
      for (final track in _project.tracks)
        for (final clip in track.clips)
          if (ids.contains(clip.id)) (track, clip),
    ];
  }

  void _copySelectedAttributes() {
    final entries = _selectedClipEntries;
    if (entries.isEmpty) { _showMessage('Pilih klip untuk menyalin atribut.'); return; }
    final source = entries.first;
    setState(() => _attributeClipboard = ClipAttributeSnapshot.fromClip(source.$1.kind, source.$2));
    _showMessage('Attributes copied.');
  }

  void _pasteSelectedAttributes() {
    final attributes = _attributeClipboard;
    final entries = _selectedClipEntries;
    if (attributes == null) { _showMessage('Clipboard atribut masih kosong.'); return; }
    if (entries.isEmpty) { _showMessage('Pilih klip tujuan terlebih dahulu.'); return; }
    var next = _project;
    var count = 0;
    for (final entry in entries) {
      if (entry.$1.kind != attributes.kind) continue;
      final changed = TimelineEditing.pasteClipAttributes(next,
        trackId: entry.$1.id, clipId: entry.$2.id, attributes: attributes);
      if (!identical(changed, next)) count++;
      next = changed;
    }
    _applyEdit(next);
    _showMessage(count == 0 ? 'Tidak ada klip kompatibel.' : 'Attributes ditempel ke $count klip.');
  }

  void _deleteSelectedClips() {
    final ids = _selectedClipEntries.map((e) => e.$2.id).toSet();
    if (ids.isEmpty) { _showMessage('Belum ada klip yang dipilih.'); return; }
    final lockedCount = _selectedClipEntries.where((e) => e.$1.locked || e.$2.locked).length;
    final next = TimelineEditing.deleteClips(_project, clipIds: ids);
    _applyEdit(next);
    setState(() {
      _selectedClipIds.removeWhere((id) =>
        !_project.tracks.any((track) => track.clips.any((clip) => clip.id == id)));
      _selectedClipId = _selectedClipIds.firstOrNull;
      if (_selectedClipId == null) _selectedTrackId = null;
    });
    _showMessage('Batch delete selesai. $lockedCount klip terkunci dilewati.');
  }

  void _duplicateSelectedClips() {
    final entries = List<(TimelineTrack,TimelineClip)>.from(_selectedClipEntries);
    if (entries.isEmpty) { _showMessage('Pilih klip yang ingin diduplikasi.'); return; }
    var next = _project;
    var count = 0;
    final nonce = DateTime.now().microsecondsSinceEpoch;
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final changed = TimelineEditing.duplicateClip(next,
        trackId: e.$1.id, clipId: e.$2.id,
        newClipId: '${e.$2.id}_copy_${nonce}_$i');
      if (!identical(changed, next)) count++;
      next = changed;
    }
    _applyEdit(next);
    _showMessage(count == 0 ? 'Tidak ada ruang kosong untuk duplikasi.' : '$count klip berhasil diduplikasi.');
  }

  Future<void> _showBundleManager() async {
    final documents = await getApplicationDocumentsDirectory();
    if (!mounted) return;
    final repository = ContentBundleRepository(
      directory: Directory('${documents.path}/flutter_frame/content_bundles'),
    );
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (_) => ContentBundleManagerSheet(repository: repository),
    );
  }

  Future<void> _showPresetLibrary() async {
    final entries = _selectedClipEntries;
    if (entries.isEmpty) { _showMessage('Pilih klip terlebih dahulu untuk membuka preset.'); return; }
    final selected = entries.first;
    final documents = await getApplicationDocumentsDirectory();
    if (!mounted) return;
    final repository = ClipPresetRepository(
      directory: Directory('${documents.path}/flutter_frame/presets'),
    );
    final applied = await showModalBottomSheet<ClipAttributeSnapshot>(
      context: context, isScrollControlled: true,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (_) => ClipPresetLibrarySheet(
        repository: repository, currentKind: selected.$1.kind,
        currentSnapshot: ClipAttributeSnapshot.fromClip(selected.$1.kind, selected.$2),
      ),
    );
    if (applied == null || !mounted) return;
    _applyEdit(TimelineEditing.pasteClipAttributes(_project,
      trackId: selected.$1.id, clipId: selected.$2.id, attributes: applied));
  }

  Future<void> _newProject() async {
    _pausePlayback();
    final setup = await showProjectSetupDialog(
      context: context,
      title: 'New project',
      initialWidth: _project.width,
      initialHeight: _project.height,
      initialFrameRate: _fps,
    );
    if (setup == null || !mounted) return;
    await _saveProject();
    final next = _starterProject(
      id: 'project_' + DateTime.now().microsecondsSinceEpoch.toString(),
      name: setup.name,
      width: setup.width,
      height: setup.height,
      frameRate: setup.frameRate,
    );
    setState(() {
      _project = next;
      _undoStack.clear();
      _redoStack.clear();
      _playheadFrame = 0;
      _selectedTrackId = null;
      _selectedClipId = null;
      _focusedTimelineCategory = null;
    });
    _scrollTimelineToFrame(0);
    await _writeCurrentProject(notify: false);
  }

  Future<void> _openProject() async {
    if (!_storageReady || _storageBusy) return;
    _pausePlayback();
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
                            title: Text(project.name, translate: false),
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
        _selectedTrackId = null;
        _selectedClipId = null;
        _selectedClipIds.clear();
        _focusedTimelineCategory = null;
      });
      _scrollTimelineToFrame(0);
    } catch (error) {
      _showMessage('Gagal membuka project: ' + error.toString());
    } finally {
      if (mounted) setState(() => _storageBusy = false);
    }
  }

  void _selectClip(String trackId, String clipId) {
    _closeClipInspector();
    final track = _findTrack(trackId);
    setState(() {
      _selectedTrackId = trackId;
      _selectedClipId = clipId;
      if (_multiSelectMode) {
        if (_selectedClipIds.contains(clipId)) {
          _selectedClipIds.remove(clipId);
        } else {
          _selectedClipIds.add(clipId);
        }
      } else {
        _selectedClipIds..clear()..add(clipId);
      }
      _focusedTimelineCategory =
          track == null ? null : _timelineCategoryForTrack(track);
      _activeTool = 'Transform';
    });
    _scheduleVisibleLaneSync();
  }

  bool _hasTransformKeyframeAtPlayhead(TimelineClip clip) {
    final localFrame = _safePlayhead - clip.startFrame;
    if (localFrame < 0 || localFrame >= clip.durationFrames) return false;
    return clip.animationTracks.any((track) =>
        track.propertyPath.startsWith('transform.') &&
        track.keyframes.any((keyframe) => keyframe.frame == localFrame));
  }

  void _addTransformKeyframeForClip(String trackId, String clipId) {
    final clip = _findClip(trackId, clipId);
    if (clip == null) {
      _showMessage('Pilih klip visual terlebih dahulu.');
      return;
    }
    final localFrame = _safePlayhead - clip.startFrame;
    if (localFrame < 0 || localFrame >= clip.durationFrames) {
      _showMessage('Playhead harus berada di dalam klip untuk membuat keyframe.');
      return;
    }
    final next = TimelineEditing.setTransformKeyframesAtFrame(
      _project,
      trackId: trackId,
      clipId: clipId,
      timelineFrame: _safePlayhead,
      transform: clip.transformAtFrame(_safePlayhead),
    );
    if (next.encode() == _project.encode()) {
      _showMessage('Keyframe transform sudah tersimpan di frame ini.');
      return;
    }
    _applyEdit(next);
    _showMessage('6 transform keyframes tersimpan di frame $localFrame.');
  }

  void _addSelectedTransformKeyframe() {
    final trackId = _selectedTrackId;
    final clipId = _selectedClipId;
    if (trackId == null || clipId == null) {
      _showMessage('Pilih klip visual terlebih dahulu.');
      return;
    }
    _addTransformKeyframeForClip(trackId, clipId);
  }

  void _removeTransformKeyframeForClip(String trackId, String clipId) {
    final next = TimelineEditing.removeTransformKeyframesAtFrame(
      _project,
      trackId: trackId,
      clipId: clipId,
      timelineFrame: _safePlayhead,
    );
    if (next.encode() == _project.encode()) {
      _showMessage('Tidak ada keyframe pada playhead saat ini.');
      return;
    }
    _applyEdit(next);
    _showMessage('Transform keyframe pada frame ini dihapus.');
  }

  void _onTimelinePointerDown(PointerDownEvent event) {
    _pausePlayback();
    _timelinePointers[event.pointer] = event.position;
    _timelinePointerOrigins[event.pointer] = event.position;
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
    _timelinePointers[event.pointer] = event.position;

    // The timeline-level Listener owns the pointer stream after a long press.
    // This keeps clip movement alive when the pointer leaves the narrow
    // 33px-high category clip widget or is reparented into another lane.
    if (_timelinePointers.length == 1 &&
        !_pinchConsumedDrag &&
        _clipDragTrackId != null &&
        _clipDragClipId != null) {
      final origin = _timelinePointerOrigins[event.pointer];
      if (origin != null) {
        final offset = event.position - origin;
        // Long-press already arms movement; avoid the old 12px dead zone.
        if (_clipDragAxis == null && offset.distance >= 2) {
          _clipDragAxis =
              offset.dy.abs() > offset.dx.abs() ? 'vertical' : 'horizontal';
        }
        if (_clipDragAxis == 'vertical') {
          _moveClipToLaneFromOffset(offset.dy);
        } else if (_clipDragAxis == 'horizontal') {
          final deltaDx = offset.dx - _clipDragLastDx;
          _clipDragLastDx = offset.dx;
          _moveClipDuringDrag(
            _clipDragTrackId!,
            _clipDragClipId!,
            deltaDx,
            _timelineScaleWidth,
          );
        }
      }
      return;
    }

    if (_timelinePointers.length < 2 || _pinchStartDistance <= 0) return;

    final points = _timelinePointers.values.take(2).toList();
    final currentDistance = (points[0] - points[1]).distance;
    if (currentDistance <= 0) return;
    final nextZoom = (_pinchStartZoom * currentDistance / _pinchStartDistance)
        .clamp(0.5, _maxTimelineZoom)
        .toDouble();
    if ((nextZoom - _timelineZoom).abs() < 0.005) return;
    _changeTimelineZoom(nextZoom);
  }

  void _onTimelinePointerEnd(PointerEvent event) {
    // Finalize at the timeline surface, not only at the clip recognizer: a
    // clip can be reparented or its emptied source lane can be removed while
    // the pointer is still down, which may detach the original recognizer.
    if (!_pinchConsumedDrag &&
        (_dragBefore != null || _clipDragTrackId != null)) {
      _finishClipDragAndFocus();
    }
    _timelinePointers.remove(event.pointer);
    _timelinePointerOrigins.remove(event.pointer);
    if (_timelinePointers.isEmpty) {
      _pinchStartDistance = 0;
      _pinchConsumedDrag = false;
    } else if (_timelinePointers.length < 2) {
      _pinchStartDistance = 0;
    }
  }

  void _beginClipDrag({String? trackId, String? clipId}) {
    if (_pinchConsumedDrag) return;
    HapticFeedback.selectionClick();
    _dragBefore = _project;
    _dragChanged = false;
    _dragFrameRemainder = 0;
    _clipDragAxis = null;
    _clipDragTrackId = trackId;
    _clipDragClipId = clipId;
    _clipDragCategory = null;
    _clipDragStartLaneIndex = -1;
    _clipDragStartLaneIds = [];
    _clipDragLastTargetIndex = -1;
    _clipDragLastDx = 0;
    if (trackId == null || clipId == null) return;
    final track = _findTrack(trackId);
    if (track == null || _isPrimaryVideoTrack(track)) return;
    final draggedClip = _findClip(trackId, clipId);
    if (track.locked || draggedClip?.locked == true) return;
    final category = _timelineCategoryForTrack(track);
    final lanes = _orderedTimelineTracks.where(
      (item) =>
          _timelineCategoryForTrack(item) == category &&
          !_isPrimaryVideoTrack(item),
    );
    _clipDragCategory = category;
    _clipDragStartLaneIds = lanes.map((item) => item.id).toList();
    _clipDragStartLaneIndex = _clipDragStartLaneIds.indexOf(trackId);
  }

  String _laneNameForCategory(String category, TrackKind kind, int index) {
    final prefix = switch (category) {
      'overlay' => kind == TrackKind.video ? 'Overlay video' : 'Overlay',
      'audio' => 'Audio',
      'text' => 'Text',
      'captions' => 'Caption',
      'effects' => 'Effect',
      'filter' => 'Filter',
      _ => kind.name,
    };
    return '$prefix $index';
  }

  void _moveClipToLaneFromOffset(double offsetY) {
    final category = _clipDragCategory;
    final sourceTrackId = _clipDragTrackId;
    final clipId = _clipDragClipId;
    if (category == null ||
        sourceTrackId == null ||
        clipId == null ||
        _clipDragStartLaneIndex < 0) {
      return;
    }
    const laneExtent = 33.0;
    final laneDelta = (offsetY / laneExtent).round();
    if (laneDelta == 0) return;

    final source = _findTrack(sourceTrackId);
    final clip = _findClip(sourceTrackId, clipId);
    if (source == null || clip == null) return;

    final targetIndex = (_clipDragStartLaneIndex + laneDelta)
        .clamp(0, _clipDragStartLaneIds.length)
        .toInt();
    if (targetIndex == _clipDragLastTargetIndex) return;

    // Overlay may contain image and video tracks. Preserve row geometry but
    // only consider a target lane with the same media kind as the source.
    final candidateIndices = <int>[];
    if (laneDelta > 0) {
      for (var i = targetIndex; i < _clipDragStartLaneIds.length; i++) {
        candidateIndices.add(i);
      }
    } else {
      for (var i = targetIndex; i >= 0; i--) {
        candidateIndices.add(i);
      }
    }
    final candidates = candidateIndices
        .map((index) => _clipDragStartLaneIds[index])
        .where((id) => id != sourceTrackId)
        .where((id) => _findTrack(id)?.kind == source.kind)
        .toList();

    final freeTrackId = TimelineEditing.findAvailableTrackId(
      _project,
      candidateTrackIds: candidates,
      startFrame: clip.startFrame,
      durationFrames: clip.durationFrames,
      excludingClipId: clipId,
    );
    final newTrackId =
        'track_' + DateTime.now().microsecondsSinceEpoch.toString();
    final targetTrackId = freeTrackId ?? newTrackId;
    final next = TimelineEditing.moveClipToTrack(
      _project,
      sourceTrackId: sourceTrackId,
      clipId: clipId,
      targetTrackId: freeTrackId,
      newTrackId: freeTrackId == null ? newTrackId : null,
      newTrackName: freeTrackId == null
          ? _laneNameForCategory(
              category,
              source.kind,
              _project.tracks
                      .where((item) =>
                          _timelineCategoryForTrack(item) == category &&
                          item.kind == source.kind)
                      .length +
                  1,
            )
          : null,
    );
    if (next.encode() == _project.encode()) {
      return;
    }

    _clipDragLastTargetIndex = targetIndex;
    setState(() {
      _project = next;
      _selectedTrackId = targetTrackId;
      _selectedClipId = clipId;
      _clipDragTrackId = targetTrackId;
      _dragChanged = true;
      if (freeTrackId == null &&
          !_clipDragStartLaneIds.contains(newTrackId)) {
        _clipDragStartLaneIds.add(newTrackId);
      }
    });
    HapticFeedback.selectionClick();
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
    final currentTrackId = _clipDragTrackId ?? trackId;
    final currentClipId = _clipDragClipId ?? clipId;
    final clip = _findClip(currentTrackId, currentClipId);
    final track = _findTrack(currentTrackId);
    if (clip == null || track == null || track.locked || clip.locked) return;
    // Timeline movement is intentionally non-magnetic. Keep the exact
    // pointer-derived frame delta; overlap and composition bounds are enforced
    // by TimelineEditing.moveClip. Preview centre alignment is independent.
    final proposedStartFrame = clip.startFrame + deltaFrames;
    final next = TimelineEditing.moveClip(
      _project, trackId: currentTrackId, clipId: currentClipId,
      startFrame: proposedStartFrame,
    );
    if (next.encode() == _project.encode()) return;
    setState(() => _project = next);
    _dragChanged = true;
  }

  void _finishClipDrag() {
    final before = _dragBefore;
    _dragBefore = null;
    if (!_pinchConsumedDrag && before != null && _dragChanged) {
      _undoStack.add(before);
      if (_undoStack.length > 100) _undoStack.removeAt(0);
      _redoStack.clear();
      _scheduleAutosave();
    }
    _dragChanged = false;
    _clipDragAxis = null;
    _clipDragTrackId = null;
    _clipDragClipId = null;
    _clipDragCategory = null;
    _clipDragStartLaneIndex = -1;
    _clipDragStartLaneIds = [];
    _clipDragLastTargetIndex = -1;
    _clipDragLastDx = 0;
  }

  void _finishClipDragAndFocus() {
    if (_dragBefore == null && _clipDragTrackId == null) return;
    _finishClipDrag();
    final selectedTrack = _findTrack(_selectedTrackId);
    if (selectedTrack != null) {
      _focusTimelineCategory(
        _timelineCategoryForTrack(selectedTrack),
        trackId: selectedTrack.id,
      );
    }
  }

  void _trimClipStartDuringDrag(
    String trackId,
    String clipId,
    double deltaDx,
    double scaleWidth,
  ) {
    if (_pinchConsumedDrag || scaleWidth <= 0) return;
    _dragFrameRemainder += deltaDx / scaleWidth * _durationFrames;
    final deltaFrames = _dragFrameRemainder.truncate();
    _dragFrameRemainder -= deltaFrames;
    if (deltaFrames == 0) return;
    final next = TimelineEditing.trimClipStart(
      _project,
      trackId: trackId,
      clipId: clipId,
      deltaFrames: deltaFrames,
    );
    if (next.encode() != _project.encode()) {
      setState(() => _project = next);
      _dragChanged = true;
    }
  }

  void _trimClipEndDuringDrag(
    String trackId,
    String clipId,
    double deltaDx,
    double scaleWidth,
  ) {
    if (_pinchConsumedDrag || scaleWidth <= 0) return;
    _dragFrameRemainder += deltaDx / scaleWidth * _durationFrames;
    final deltaFrames = _dragFrameRemainder.truncate();
    _dragFrameRemainder -= deltaFrames;
    if (deltaFrames == 0) return;
    final next = TimelineEditing.trimClipEnd(
      _project,
      trackId: trackId,
      clipId: clipId,
      durationDeltaFrames: deltaFrames,
    );
    if (next.encode() != _project.encode()) {
      setState(() => _project = next);
      _dragChanged = true;
    }
  }

  void _beginObjectDrag() {
    _objectDragBefore = _project;
    _objectDragChanged = false;
    HapticFeedback.selectionClick();
  }

  void _updateSelectedTransform(
    TransformData transform, {
    String? trackId,
    String? clipId,
    bool? previewSnapX,
    bool? previewSnapY,
  }) {
    final targetTrackId = trackId ?? _selectedTrackId;
    final targetClipId = clipId ?? _selectedClipId;
    if (targetTrackId == null || targetClipId == null) return;
    final next = TimelineEditing.updateClipTransformAtFrame(
      _project,
      trackId: targetTrackId,
      clipId: targetClipId,
      timelineFrame: _safePlayhead,
      transform: transform,
    );
    final changed = next.encode() != _project.encode();
    if (!changed &&
        previewSnapX == null &&
        previewSnapY == null) {
      return;
    }
    setState(() {
      _project = next;
      if (previewSnapX != null) _previewSnapXActive = previewSnapX;
      if (previewSnapY != null) _previewSnapYActive = previewSnapY;
    });
    if (changed) _objectDragChanged = true;
  }

  void _handleObjectPointerDown(
    PointerDownEvent event,
    String trackId,
    String clipId,
  ) {
    if (_previewPanMode) return;
    final clip = _findClip(trackId, clipId);
    if (clip == null) return;
    if (_objectPointers.isNotEmpty &&
        (_objectGestureTrackId != trackId ||
            _objectGestureClipId != clipId)) {
      return;
    }
    if (_objectPointers.isEmpty) {
      _objectGestureTrackId = trackId;
      _objectGestureClipId = clipId;
      _beginObjectDrag();
      setState(() {
        _previewSnapXActive = false;
        _previewSnapYActive = false;
        if (_selectedTrackId != trackId ||
            _selectedClipId != clipId ||
            _activeTool != 'Transform') {
          _selectedTrackId = trackId;
          _selectedClipId = clipId;
          _activeTool = 'Transform';
          _previewPanMode = false;
        }
      });
    }
    _objectPointers[event.pointer] = event.position;
    _objectGestureStartTransform = clip.transform;
    _objectGestureStartPointers = Map<int, Offset>.from(_objectPointers);
  }

  void _handleObjectPointerMove(PointerMoveEvent event) {
    if (_activeTool != 'Transform' ||
        _previewPanMode ||
        !_objectPointers.containsKey(event.pointer)) {
      return;
    }
    final start = _objectGestureStartTransform;
    final targetTrackId = _objectGestureTrackId;
    final targetClipId = _objectGestureClipId;
    if (start == null || targetTrackId == null || targetClipId == null) {
      return;
    }
    _objectPointers[event.pointer] = event.position;
    final pointerIds = _objectPointers.keys.take(2).toList();
    if (pointerIds.isEmpty) return;

    final zoom = _previewTransformationController.value
        .getMaxScaleOnAxis()
        .clamp(0.1, 10.0);
    var x = start.x;
    var y = start.y;
    var scale = 1.0;
    var rotation = 0.0;

    if (pointerIds.length == 1) {
      final pointerId = pointerIds.first;
      final origin = _objectGestureStartPointers[pointerId];
      final current = _objectPointers[pointerId];
      if (origin == null || current == null) return;
      x += (current.dx - origin.dx) / zoom;
      y += (current.dy - origin.dy) / zoom;
    } else {
      final firstId = pointerIds[0];
      final secondId = pointerIds[1];
      final startFirst = _objectGestureStartPointers[firstId];
      final startSecond = _objectGestureStartPointers[secondId];
      final currentFirst = _objectPointers[firstId];
      final currentSecond = _objectPointers[secondId];
      if (startFirst == null ||
          startSecond == null ||
          currentFirst == null ||
          currentSecond == null) {
        return;
      }

      final startVector = startSecond - startFirst;
      final currentVector = currentSecond - currentFirst;
      if (startVector.distance < 1) return;
      final startCenter = (startFirst + startSecond) / 2;
      final currentCenter = (currentFirst + currentSecond) / 2;
      x += (currentCenter.dx - startCenter.dx) / zoom;
      y += (currentCenter.dy - startCenter.dy) / zoom;
      scale = (currentVector.distance / startVector.distance)
          .clamp(0.25, 4.0)
          .toDouble();
      rotation = math.atan2(currentVector.dy, currentVector.dx) -
          math.atan2(startVector.dy, startVector.dx);
    }

    // TransformData x/y are offsets from the canvas centre. Keep the magnet
    // precise: snap only inside a 5 logical-pixel radius on each axis.
    final snapThreshold = _previewCenterSnapRadius / zoom;
    final snapX = x.abs() <= snapThreshold;
    final snapY = y.abs() <= snapThreshold;
    if (snapX) x = 0;
    if (snapY) y = 0;
    _updateSelectedTransform(
      TransformData(
        x: x,
        y: y,
        scaleX: (start.scaleX * scale).clamp(0.25, 4.0).toDouble(),
        scaleY: (start.scaleY * scale).clamp(0.25, 4.0).toDouble(),
        rotationDegrees: start.rotationDegrees + rotation * 180 / math.pi,
        opacity: start.opacity,
      ),
      trackId: targetTrackId,
      clipId: targetClipId,
      previewSnapX: snapX,
      previewSnapY: snapY,
    );
  }

  void _handleObjectPointerEnd(PointerEvent event) {
    if (!_objectPointers.containsKey(event.pointer)) return;
    _objectPointers.remove(event.pointer);
    if (_objectPointers.isEmpty) {
      _objectGestureStartTransform = null;
      _objectGestureStartPointers.clear();
      _finishObjectDrag();
      if (mounted && (_previewSnapXActive || _previewSnapYActive)) {
        setState(() {
          _previewSnapXActive = false;
          _previewSnapYActive = false;
        });
      }
      _objectGestureTrackId = null;
      _objectGestureClipId = null;
      return;
    }

    final clip = _findClip(_objectGestureTrackId, _objectGestureClipId);
    _objectGestureStartTransform = clip?.transformAtFrame(_safePlayhead);
    _objectGestureStartPointers = Map<int, Offset>.from(_objectPointers);
  }

  void _activateTransformHandle() {
    setState(() {
      _activeTool = 'Transform';
      _previewPanMode = false;
    });
    _showMessage('Transform mode active');
  }

  void _startTransformHandleDrag(PointerDownEvent details) {
    if (_transformHandlePointerId != null) return;
    final clip = _findClip(_selectedTrackId, _selectedClipId);
    if (clip == null) return;

    final objectContext = _previewSelectedObjectKey.currentContext;
    final objectRenderObject = objectContext?.findRenderObject();
    if (objectRenderObject is! RenderBox || !objectRenderObject.hasSize) {
      return;
    }

    // PointerEvent.position and localToGlobal() are both in global logical
    // pixels. Keep the object's screen-space center fixed for this gesture.
    final objectCenter = objectRenderObject.localToGlobal(
      objectRenderObject.size.center(Offset.zero),
    );
    final startVector = details.position - objectCenter;
    final startRadius = startVector.distance;
    if (startRadius < 12) return;

    setState(() {
      _activeTool = 'Transform';
      _previewPanMode = false;
    });
    _transformHandleStart = clip.transformAtFrame(_safePlayhead);
    _transformHandlePointerId = details.pointer;
    _transformHandleStartPointer = details.position;
    _transformHandleStartCenter = objectCenter;
    _transformHandleStartRadius = startRadius;
    _transformHandleStartAngle = math.atan2(startVector.dy, startVector.dx);
    _beginObjectDrag();
  }

  void _updateTransformHandleDrag(PointerMoveEvent details) {
    if (_transformHandlePointerId != details.pointer) return;
    final start = _transformHandleStart;
    final startPointer = _transformHandleStartPointer;
    final center = _transformHandleStartCenter;
    final startRadius = _transformHandleStartRadius;
    if (start == null ||
        startPointer == null ||
        center == null ||
        startRadius < 12) {
      return;
    }

    // A single corner drag can resize and rotate at the same time. Radial
    // distance controls uniform scale; angular movement around the fixed
    // object center controls rotation. No direction guessing or mode locking.
    if ((details.position - startPointer).distance < 1.5) return;
    final currentVector = details.position - center;
    final currentRadius = currentVector.distance;
    if (currentRadius < 1) return;

    final scaleFactor = (currentRadius / startRadius)
        .clamp(0.25, 4.0)
        .toDouble();
    final currentAngle = math.atan2(currentVector.dy, currentVector.dx);
    final rawAngleDelta = currentAngle - _transformHandleStartAngle;
    // Normalize across the -pi / +pi boundary to avoid a 360-degree jump.
    final angleDelta = math.atan2(
      math.sin(rawAngleDelta),
      math.cos(rawAngleDelta),
    );
    final nextScaleX =
        (start.scaleX * scaleFactor).clamp(0.25, 4.0).toDouble();
    final nextScaleY =
        (start.scaleY * scaleFactor).clamp(0.25, 4.0).toDouble();
    final nextRotation = start.rotationDegrees + angleDelta * 180 / math.pi;

    _updateSelectedTransform(
      TransformData(
        x: start.x,
        y: start.y,
        scaleX: nextScaleX,
        scaleY: nextScaleY,
        rotationDegrees: nextRotation,
        opacity: start.opacity,
      ),
    );
  }

  void _finishTransformHandleDrag(PointerEvent event) {
    _endTransformHandleGesture(event, activateTap: true);
  }

  void _cancelTransformHandleDrag(PointerEvent event) {
    _endTransformHandleGesture(event, activateTap: false);
  }

  void _endTransformHandleGesture(
    PointerEvent event, {
    required bool activateTap,
  }) {
    if (_transformHandlePointerId != event.pointer) return;
    final startPointer = _transformHandleStartPointer;
    final movement = startPointer == null
        ? 0.0
        : (event.position - startPointer).distance;
    _transformHandlePointerId = null;
    _transformHandleStart = null;
    _transformHandleStartPointer = null;
    _transformHandleStartCenter = null;
    _transformHandleStartRadius = 0;
    _transformHandleStartAngle = 0;
    _finishObjectDrag();
    if (activateTap && movement < 8) _activateTransformHandle();
  }

  void _finishObjectDrag() {
    final before = _objectDragBefore;
    _objectDragBefore = null;
    if (before == null || !_objectDragChanged) return;
    _undoStack.add(before);
    if (_undoStack.length > 100) _undoStack.removeAt(0);
    _redoStack.clear();
    _objectDragChanged = false;
    _scheduleAutosave();
  }

  Future<void> _editSelectedText() async {
    final trackId = _selectedTrackId;
    final clipId = _selectedClipId;
    final track = _findTrack(trackId);
    final clip = _findClip(trackId, clipId);
    if (trackId == null || clipId == null || track == null || clip == null) {
      _showMessage('Pilih text clip terlebih dahulu.');
      return;
    }
    if (track.kind != TrackKind.text) {
      _addTrack(TrackKind.text);
      return;
    }
    final controller = TextEditingController(
      text: clip.text ?? 'Your title',
    );
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit text'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: translateUiText('Type your text'),
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    _applyEdit(
      TimelineEditing.updateClipText(
        _project,
        trackId: trackId,
        clipId: clipId,
        text: value,
      ),
    );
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

  Future<void> _deleteSelectedTrack() async {
    final trackId = _selectedTrackId;
    final track = _findTrack(trackId);
    if (trackId == null || track == null) return;
    final clipCount = track.clips.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete track?'),
        content: Text(
          'Delete "${track.name}" and its $clipCount timeline '
          '${clipCount == 1 ? 'clip' : 'clips'}? Imported files remain in '
          'Project Assets and can be added again later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            key: const ValueKey('confirm-delete-track'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete track'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final next = TimelineEditing.deleteTrack(_project, trackId: trackId);
    if (next.encode() == _project.encode()) return;
    _applyEdit(next);
    setState(() {
      _selectedTrackId = null;
      _selectedClipId = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = _trackScrollControllers.remove(trackId);
      controller?.dispose();
    });
  }

  void _addTrack(
    TrackKind kind, {
    String? nameOverride,
    String? initialText,
    bool isPrimaryVideo = false,
  }) {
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
      name: nameOverride ?? label + ' ' + (existing + 1).toString(),
      kind: kind,
      initialClip: TimelineClip(
        id: clipId,
        startFrame: start,
        durationFrames: math.max(1, duration).toInt(),
        text: initialText,
      ),
      isPrimaryVideo: isPrimaryVideo,
    );
    _applyEdit(next);
    _selectClip(id, clipId);
  }

  void _addGeneratedClip({
    required TrackKind kind,
    required String category,
    required String laneName,
    String? text,
  }) {
    final start = _safePlayhead.clamp(0, _durationFrames - 1).toInt();
    final duration = math.max(1, math.min(90, _durationFrames - start)).toInt();
    final candidateIds = _orderedTimelineTracks
        .where((track) =>
            _timelineCategoryForTrack(track) == category &&
            track.kind == kind &&
            !_isPrimaryVideoTrack(track))
        .map((track) => track.id)
        .toList();
    final targetTrackId = TimelineEditing.findAvailableTrackId(
      _project,
      candidateTrackIds: candidateIds,
      startFrame: start,
      durationFrames: duration,
    );
    final clipId = 'clip_' + DateTime.now().microsecondsSinceEpoch.toString();
    final clip = TimelineClip(
      id: clipId,
      startFrame: start,
      durationFrames: duration,
      text: text,
    );
    late final EditorProject next;
    late final String selectedTrackId;
    if (targetTrackId != null) {
      selectedTrackId = targetTrackId;
      next = TimelineEditing.addClipToTrack(
        _project,
        trackId: targetTrackId,
        clip: clip,
      );
    } else {
      selectedTrackId =
          'track_' + DateTime.now().microsecondsSinceEpoch.toString();
      next = TimelineEditing.addTrack(
        _project,
        trackId: selectedTrackId,
        name: '$laneName ${candidateIds.length + 1}',
        kind: kind,
        initialClip: clip,
      );
    }
    _applyEdit(next);
    _selectClip(selectedTrackId, clipId);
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

  void _placeAssetOnTimeline(
    AssetReference asset, {
    String? category,
  }) {
    final requested = category ?? _focusedTimelineCategory ?? 'edit';
    final targetCategory = asset.kind == TrackKind.audio
        ? 'audio'
        : asset.kind == TrackKind.image
            ? 'overlay'
            : asset.kind == TrackKind.video && requested == 'overlay'
                ? 'overlay'
                : 'edit';
    final isPrimaryVideo =
        asset.kind == TrackKind.video && targetCategory == 'edit';
    final duration = asset.durationFrames ?? _fps * 5;
    var start = _safePlayhead.clamp(0, _durationFrames - 1).toInt();
    final candidateIds = _orderedTimelineTracks
        .where((track) =>
            _timelineCategoryForTrack(track) == targetCategory &&
            track.kind == asset.kind &&
            _isPrimaryVideoTrack(track) == isPrimaryVideo)
        .map((track) => track.id)
        .toList();

    var placementProject = _project;
    String? targetTrackId;
    if (isPrimaryVideo && candidateIds.isNotEmpty) {
      // Starter compositions contain an empty main-video placeholder. The
      // first real video replaces that slot instead of being placed after it.
      final mainTrack = placementProject.tracks
          .where((track) => track.id == candidateIds.first)
          .firstOrNull;
      final emptyClipIds = mainTrack == null
          ? <String>[]
          : mainTrack.clips
              .where((clip) => clip.assetId == null)
              .map((clip) => clip.id)
              .toList();
      for (final emptyClipId in emptyClipIds) {
        placementProject = TimelineEditing.deleteClip(
          placementProject,
          trackId: candidateIds.first,
          clipId: emptyClipId,
        );
      }
    }

    targetTrackId = TimelineEditing.findAvailableTrackId(
      placementProject,
      candidateTrackIds: candidateIds,
      startFrame: start,
      durationFrames: duration,
    );
    if (isPrimaryVideo &&
        targetTrackId == null &&
        candidateIds.isNotEmpty) {
      final mainTrack = placementProject.tracks
          .where((track) => track.id == candidateIds.first)
          .firstOrNull;
      if (mainTrack != null && mainTrack.clips.isNotEmpty) {
        start = mainTrack.clips
            .map((clip) => clip.endFrame)
            .reduce(math.max);
      }
      targetTrackId = candidateIds.first;
    }

    final clipId = 'clip_' + DateTime.now().microsecondsSinceEpoch.toString();
    final clip = TimelineClip(
      id: clipId,
      startFrame: start,
      durationFrames: duration,
      assetId: asset.id,
      text: (asset.displayName ?? asset.id).toUpperCase(),
    );
    late final EditorProject next;
    late final String selectedTrackId;
    if (targetTrackId != null) {
      selectedTrackId = targetTrackId;
      next = TimelineEditing.addClipToTrack(
        placementProject,
        trackId: targetTrackId,
        clip: clip,
      );
    } else {
      selectedTrackId =
          'track_' + DateTime.now().microsecondsSinceEpoch.toString();
      final laneName = targetCategory == 'edit'
          ? 'Main video'
          : _laneNameForCategory(
              targetCategory,
              asset.kind,
              candidateIds.length + 1,
            );
      next = TimelineEditing.addTrack(
        placementProject,
        trackId: selectedTrackId,
        name: laneName,
        kind: asset.kind,
        initialClip: clip,
        isPrimaryVideo: isPrimaryVideo,
      );
    }
    if (next.encode() == _project.encode()) {
      _showMessage('Media tidak dapat ditambahkan ke timeline.');
      return;
    }
    _applyEdit(next);
    _selectClip(selectedTrackId, clipId);
    _showMessage('Media ditambahkan ke timeline.');
  }

  void _showMediaLibrary({String? placementCategory}) {
    final targetCategory =
        placementCategory ?? _focusedTimelineCategory;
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
                height: MediaQuery.of(context).size.height * 0.68,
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
                            tooltip: translateUiText('Close media library'),
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const Text(
                        'Select several files in one picker session. Imports are copied into this project; Flutter Frame does not need all-files storage access.',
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
                                      translate: false,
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
                                      tooltip: translateUiText(
                                        sourceExists
                                            ? 'Add to timeline'
                                            : 'Source file missing',
                                      ),
                                      onPressed: sourceExists
                                          ? () {
                                              _placeAssetOnTimeline(asset, category: targetCategory);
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
          decoration: InputDecoration(labelText: translateUiText('Track name')),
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

  void _showLayerPanel() {
    final trackId = _selectedTrackId;
    final track = _findTrack(trackId);
    final clip = _findClip(trackId, _selectedClipId);
    if (track == null) { _showMessage('Pilih track atau clip terlebih dahulu.'); return; }
    final canStack = clip != null && track.kind != TrackKind.audio && track.kind != TrackKind.adjustment;
    void apply(EditorProject next, BuildContext sheetContext) {
      Navigator.pop(sheetContext);
      _applyEdit(next);
    }
    showModalBottomSheet<void>(
      context: context, backgroundColor: _panel, isScrollControlled: true,
      builder: (sheetContext) => SafeArea(child: Wrap(children: [
        const ListTile(
          title: Text('Layer & visibility', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          subtitle: Text('Visual Stack is independent from Timeline Group Lane.', style: TextStyle(color: Colors.white54, fontSize: 11)),
        ),
        if (canStack) ...[
          ListTile(leading: const Icon(Icons.vertical_align_top, color: Colors.white70), title: const Text('Bring to Front', style: TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.bringClipToFront(_project, clip.id), sheetContext)),
          ListTile(leading: const Icon(Icons.vertical_align_bottom, color: Colors.white70), title: const Text('Send to Back', style: TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.sendClipToBack(_project, clip.id), sheetContext)),
          ListTile(leading: const Icon(Icons.arrow_upward, color: Colors.white70), title: const Text('Move Forward', style: TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.moveClipForward(_project, clip.id), sheetContext)),
          ListTile(leading: const Icon(Icons.arrow_downward, color: Colors.white70), title: const Text('Move Backward', style: TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.moveClipBackward(_project, clip.id), sheetContext)),
        ],
        ListTile(leading: Icon(track.visible ? Icons.visibility_off : Icons.visibility, color: Colors.white70), title: Text(track.visible ? 'Hide Track' : 'Show Track', style: const TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.setTrackVisibility(_project, trackId: track.id, visible: !track.visible), sheetContext)),
        ListTile(leading: Icon(track.locked ? Icons.lock_open : Icons.lock, color: Colors.white70), title: Text(track.locked ? 'Unlock Track' : 'Lock Track', style: const TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.setTrackLocked(_project, trackId: track.id, locked: !track.locked), sheetContext)),
        if (clip != null) ...[
          ListTile(leading: Icon(clip.visible ? Icons.visibility_off : Icons.visibility, color: Colors.white70), title: Text(clip.visible ? 'Hide Clip' : 'Show Clip', style: const TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.setClipVisibility(_project, trackId: track.id, clipId: clip.id, visible: !clip.visible), sheetContext)),
          ListTile(leading: Icon(clip.locked ? Icons.lock_open : Icons.lock, color: Colors.white70), title: Text(clip.locked ? 'Unlock Clip' : 'Lock Clip', style: const TextStyle(color: Colors.white)), onTap: () => apply(TimelineEditing.setClipLocked(_project, trackId: track.id, clipId: clip.id, locked: !clip.locked), sheetContext)),
        ],
        const SizedBox(height: 8),
      ])),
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
    _closeClipInspector();
    late final OverlayEntry inspectorEntry;
    inspectorEntry = OverlayEntry(
      builder: (overlayContext) {
        final media = MediaQuery.of(overlayContext);
        return Positioned(
          left: 8,
          right: 8,
          bottom: media.padding.bottom + 72,
          child: Material(
            color: const Color(0xFF1D1C26),
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(media.size.height * 0.70, 620),
              ),
              child: StatefulBuilder(
          builder: (context, setSheetState) {
            final currentTrack = _findTrack(trackId);
            final currentClip = _findClip(trackId, clipId);
            if (currentTrack == null || currentClip == null) {
              return const SizedBox.shrink();
            }
            final currentTransform = currentClip.transformAtFrame(_safePlayhead);
            void updateTextStyle({
              String? fontFamily,
              double? fontSize,
              int? fontWeight,
              int? textColor,
              String? textAlign,
              double? letterSpacing,
              bool? isItalic,
            }) {
              setSheetState(() {
                _applyEdit(TimelineEditing.updateClipTextStyle(
                  _project,
                  trackId: trackId,
                  clipId: clipId,
                  fontFamily: fontFamily,
                  fontSize: fontSize,
                  fontWeight: fontWeight,
                  textColor: textColor,
                  textAlign: textAlign,
                  letterSpacing: letterSpacing,
                  isItalic: isItalic,
                ));
              });
            }
            final start = currentClip.startFrame / _fps;
            final end = currentClip.endFrame / _fps;
            return SafeArea(
              child: SingleChildScrollView(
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
                          tooltip: translateUiText('Rename track'),
                          onPressed: () {
                            _closeClipInspector();
                            _renameSelectedTrack(trackId);
                          },
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: translateUiText('Tutup inspector'),
                          onPressed: _closeClipInspector,
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    Text(
                      currentTrack.name,
                      translate: false,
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
                    if ({TrackKind.video, TrackKind.image, TrackKind.text, TrackKind.shape}.contains(currentTrack.kind)) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'OBJECT TRANSFORM',
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.white54,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton(
                          onPressed: () => setSheetState(() {
                            final t = currentTransform;
                            _applyEdit(
                              TimelineEditing.updateClipTransformAtFrame(
                                 _project, trackId: trackId, clipId: clipId,
                                 timelineFrame: _safePlayhead,
                                 transform: TransformData(
                                  x: t.x,
                                  y: t.y,
                                  scaleX: (t.scaleX - 0.1).clamp(0.25, 4.0).toDouble(),
                                  scaleY: (t.scaleY - 0.1).clamp(0.25, 4.0).toDouble(),
                                  rotationDegrees: t.rotationDegrees,
                                  opacity: t.opacity,
                                ),
                              ),
                            );
                          }),
                          child: const Text('Scale −'),
                        ),
                        OutlinedButton(
                          onPressed: () => setSheetState(() {
                            final t = currentTransform;
                            _applyEdit(
                              TimelineEditing.updateClipTransformAtFrame(
                                 _project, trackId: trackId, clipId: clipId,
                                 timelineFrame: _safePlayhead,
                                 transform: TransformData(
                                  x: t.x,
                                  y: t.y,
                                  scaleX: (t.scaleX + 0.1).clamp(0.25, 4.0).toDouble(),
                                  scaleY: (t.scaleY + 0.1).clamp(0.25, 4.0).toDouble(),
                                  rotationDegrees: t.rotationDegrees,
                                  opacity: t.opacity,
                                ),
                              ),
                            );
                          }),
                          child: const Text('Scale +'),
                        ),
                        OutlinedButton(
                          onPressed: () => setSheetState(() {
                            final t = currentTransform;
                            _applyEdit(
                              TimelineEditing.updateClipTransformAtFrame(
                                 _project, trackId: trackId, clipId: clipId,
                                 timelineFrame: _safePlayhead,
                                 transform: TransformData(
                                  x: t.x,
                                  y: t.y,
                                  scaleX: t.scaleX,
                                  scaleY: t.scaleY,
                                  rotationDegrees: t.rotationDegrees - 15,
                                  opacity: t.opacity,
                                ),
                              ),
                            );
                          }),
                          child: const Text('Rotate −15°'),
                        ),
                        OutlinedButton(
                          onPressed: () => setSheetState(() {
                            final t = currentTransform;
                            _applyEdit(
                              TimelineEditing.updateClipTransformAtFrame(
                                 _project, trackId: trackId, clipId: clipId,
                                 timelineFrame: _safePlayhead,
                                 transform: TransformData(
                                  x: t.x,
                                  y: t.y,
                                  scaleX: t.scaleX,
                                  scaleY: t.scaleY,
                                  rotationDegrees: t.rotationDegrees + 15,
                                  opacity: t.opacity,
                                ),
                              ),
                            );
                          }),
                          child: const Text('Rotate +15°'),
                        ),
                        if (currentTrack.kind == TrackKind.text)
                          FilledButton.tonal(
                            onPressed: () {
                              _closeClipInspector();
                              _editSelectedText();
                            },
                            child: const Text('Edit text'),
                          ),
                      ],
                    ),
                    ],
                    if ({TrackKind.video, TrackKind.image, TrackKind.text, TrackKind.shape}.contains(currentTrack.kind)) ...[
                      const SizedBox(height: 18),
                      const Text('ANIMATION • TRANSFORM KEYFRAMES', style: TextStyle(
                        fontSize: 10, color: Colors.white54, letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text(
                        '${currentClip.animationTracks.fold<int>(0, (count, item) => count + item.keyframes.length)} points • ${currentClip.animationTracks.length} properties',
                        style: const TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8, runSpacing: 6,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () {
                              _addTransformKeyframeForClip(trackId, clipId);
                              setSheetState(() {});
                            },
                            icon: const Icon(Icons.diamond_rounded, size: 16),
                            label: const Text('Add / update keyframe'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _hasTransformKeyframeAtPlayhead(currentClip)
                                ? () {
                                    _removeTransformKeyframeForClip(trackId, clipId);
                                    setSheetState(() {});
                                  }
                                : null,
                            icon: const Icon(Icons.remove_circle_outline, size: 16),
                            label: const Text('Remove at playhead'),
                          ),
                        ],
                      ),
                    ],
                    if (currentTrack.kind == TrackKind.text) ...[
                      const SizedBox(height: 18),
                      const Text('TEXT STYLE', style: TextStyle(
                        fontSize: 10, color: Colors.white54, letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 7, runSpacing: 7,
                        children: [
                          for (final family in const <(String, String)>[
                            ('sans-serif', 'Sans'), ('serif', 'Serif'),
                            ('monospace', 'Mono'), ('cursive', 'Cursive'),
                            ('sans-serif-condensed', 'Condensed'),
                          ])
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => updateTextStyle(fontFamily: family.$1),
                              child: Container(
                                width: 86,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: currentClip.fontFamily == family.$1
                                      ? _accent.withValues(alpha: .12)
                                      : const Color(0xFF282633),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: currentClip.fontFamily == family.$1
                                        ? _accent : Colors.white12,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    EditorPresetThumbnail(
                                      style: PresetThumbnailStyle.font,
                                      presetId: family.$1,
                                      fontFamily: family.$1,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(family.$2, style: const TextStyle(fontSize: 10)),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Expanded(child: Text('Font size', style: TextStyle(color: Colors.white70))),
                          Text('${currentClip.fontSize.toStringAsFixed(0)} px',
                            style: const TextStyle(color: Colors.white54, fontSize: 11)),
                        ],
                      ),
                      Slider(
                        value: currentClip.fontSize.clamp(8.0, 96.0).toDouble(),
                        min: 8, max: 96, divisions: 44,
                        onChanged: (_) {},
                        onChangeEnd: (value) => updateTextStyle(fontSize: value),
                      ),
                      Row(
                        children: [
                          const Expanded(child: Text('Weight', style: TextStyle(color: Colors.white70))),
                          OutlinedButton(
                            onPressed: () => updateTextStyle(fontWeight: 400),
                            child: const Text('Regular'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: () => updateTextStyle(fontWeight: 800),
                            child: const Text('Bold'),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const Expanded(child: Text('Italic', style: TextStyle(color: Colors.white70))),
                          Switch.adaptive(
                            value: currentClip.isItalic,
                            onChanged: (value) => updateTextStyle(isItalic: value),
                            activeColor: _accent,
                          ),
                        ],
                      ),
                      const Text('Alignment', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final alignment in const ['left', 'center', 'right'])
                            ChoiceChip(
                              label: Text(alignment.toUpperCase()),
                              selected: currentClip.textAlign == alignment,
                              onSelected: (_) => updateTextStyle(textAlign: alignment),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text('Text color', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        children: [
                          for (final colorValue in const [
                            0xFFFFFFFF, 0xFFFFD166, 0xFFFF6B6B,
                            0xFF7BDFF2, 0xFFB2F7EF, 0xFFCDB4DB,
                            0xFF111111,
                          ])
                            InkWell(
                              onTap: () => updateTextStyle(textColor: colorValue),
                              borderRadius: BorderRadius.circular(20),
                              child: Container(
                                width: 28, height: 28,
                                decoration: BoxDecoration(
                                  color: Color(colorValue),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: currentClip.textColor == colorValue
                                      ? _accent : Colors.white38,
                                    width: currentClip.textColor == colorValue ? 3 : 1,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Expanded(child: Text('Letter spacing', style: TextStyle(color: Colors.white70))),
                          Text(currentClip.letterSpacing.toStringAsFixed(1),
                            style: const TextStyle(color: Colors.white54, fontSize: 11)),
                        ],
                      ),
                      Slider(
                        value: currentClip.letterSpacing.clamp(-4.0, 12.0).toDouble(),
                        min: -4, max: 12, divisions: 32,
                        onChanged: (_) {},
                        onChangeEnd: (value) => updateTextStyle(letterSpacing: value),
                      ),
                    ],

                    if (currentTrack.kind == TrackKind.shape) ...[
                      const SizedBox(height: 18),
                      const Text('SHAPE STYLE', style: TextStyle(
                        fontSize: 10, color: Colors.white54, letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: currentClip.shapeType,
                        decoration: InputDecoration(labelText: translateUiText('Geometry'), isDense: true, border: OutlineInputBorder()),
                        dropdownColor: const Color(0xFF282633),
                        items: const [
                          DropdownMenuItem(value:'rectangle',child:Text('Rectangle')),
                          DropdownMenuItem(value:'roundedRectangle',child:Text('Rounded rectangle')),
                          DropdownMenuItem(value:'ellipse',child:Text('Ellipse')),
                        ],
                        onChanged: (value) {
                          if (value != null) setSheetState(() => _applyEdit(TimelineEditing.updateClipShapeStyle(
                            _project,trackId:trackId,clipId:clipId,shapeType:value)));
                        },
                      ),
                      const SizedBox(height: 10),
                      const Text('Fill color',style:TextStyle(color:Colors.white70,fontSize:12)),
                      const SizedBox(height: 7),
                      Wrap(spacing:9,children:[
                        for(final value in const [0xFF8B7CFF,0xFFFFD166,0xFFFF6B6B,0xFF7BDFF2,0xFF48C78E,0xFFFFFFFF,0xFF171717])
                          InkWell(onTap:()=>setSheetState(()=>_applyEdit(TimelineEditing.updateClipShapeStyle(
                            _project,trackId:trackId,clipId:clipId,fillColor:value))),
                            child:Container(width:27,height:27,decoration:BoxDecoration(
                              color:Color(value),shape:BoxShape.circle,
                              border:Border.all(color:currentClip.shapeFillColor==value?_accent:Colors.white38,
                                width:currentClip.shapeFillColor==value?3:1)))),
                      ]),
                      Row(children:[
                        const Expanded(child:Text('Stroke width',style:TextStyle(color:Colors.white70))),
                        Text(currentClip.shapeStrokeWidth.toStringAsFixed(1),style:const TextStyle(color:Colors.white54,fontSize:11)),
                      ]),
                      Slider(value:currentClip.shapeStrokeWidth.clamp(0.0,20.0).toDouble(),
                        min:0,max:20,divisions:20,onChanged:(_){},
                        onChangeEnd:(v)=>setSheetState(()=>_applyEdit(TimelineEditing.updateClipShapeStyle(
                          _project,trackId:trackId,clipId:clipId,strokeWidth:v)))),
                      if(currentClip.shapeType!='ellipse') ...[
                        Row(children:[
                          const Expanded(child:Text('Corner radius',style:TextStyle(color:Colors.white70))),
                          Text(currentClip.shapeCornerRadius.toStringAsFixed(0),style:const TextStyle(color:Colors.white54,fontSize:11)),
                        ]),
                        Slider(value:currentClip.shapeCornerRadius.clamp(0.0,120.0).toDouble(),
                          min:0,max:120,divisions:24,onChanged:(_){},
                          onChangeEnd:(v)=>setSheetState(()=>_applyEdit(TimelineEditing.updateClipShapeStyle(
                            _project,trackId:trackId,clipId:clipId,cornerRadius:v)))),
                      ],
                    ],
                    if ({TrackKind.video, TrackKind.image, TrackKind.text, TrackKind.shape, TrackKind.adjustment}.contains(currentTrack.kind)) ...[
                      const SizedBox(height: 18),
                      const Text('EFFECT PRESETS', style: TextStyle(
                        fontSize: 10, color: Colors.white54, letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8, runSpacing: 8,
                        children: [
                          for (final preset in const <(String, String)>[
                            ('blur', 'Soft blur'), ('brightness', 'Brightness'), ('opacity', 'Fade'),
                          ])
                            InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () => setSheetState(() => _applyEdit(
                                TimelineEditing.updateClipEffectGraph(
                                  _project, trackId: trackId, clipId: clipId,
                                  effectGraph: _effectGraphFor(preset.$1, .35),
                                ),
                              )),
                              child: SizedBox(
                                width: 94,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    EditorPresetThumbnail(style: PresetThumbnailStyle.effect, presetId: preset.$1),
                                    const SizedBox(height: 4),
                                    Text(preset.$2, style: const TextStyle(fontSize: 10)),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text('FILTER PRESETS', style: TextStyle(
                        fontSize: 10, color: Colors.white54, letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8, runSpacing: 8,
                        children: [
                          for (final preset in const <(String, String)>[
                            ('mono', 'Mono'), ('warm', 'Warm'), ('cool', 'Cool'), ('contrast', 'Contrast'),
                          ])
                            InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () => setSheetState(() => _applyEdit(
                                TimelineEditing.updateClipEffectGraph(
                                  _project, trackId: trackId, clipId: clipId,
                                  effectGraph: _effectGraphFor(preset.$1, .35),
                                ),
                              )),
                              child: SizedBox(
                                width: 94,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    EditorPresetThumbnail(style: PresetThumbnailStyle.filter, presetId: preset.$1),
                                    const SizedBox(height: 4),
                                    Text(preset.$2, style: const TextStyle(fontSize: 10)),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Graphs are stored in this project; adjustment-layer graphs affect the composited Preview.',
                        style: TextStyle(color: Colors.white38, fontSize: 10),
                      ),
                    ],
                    if (currentTrack.kind == TrackKind.audio) ...[
                      const SizedBox(height: 16),
                      const Text('AUDIO TRACK', style: TextStyle(
                        fontSize: 10, color: Colors.white54, letterSpacing: 1.2,
                        fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: () => setSheetState(() => _applyEdit(
                          TimelineEditing.setTrackMuted(
                            _project, trackId: trackId,
                            muted: !currentTrack.muted,
                          ),
                        )),
                        icon: Icon(currentTrack.muted ? Icons.volume_off : Icons.volume_up),
                        label: Text(currentTrack.muted ? 'Unmute track' : 'Mute track'),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Mute state is saved with the track; audible Preview/export routing remains part of the audio pipeline.',
                        style: TextStyle(color: Colors.white38, fontSize: 10),
                      ),
                    ],
                    if (currentTrack.kind == TrackKind.video ||
                        currentTrack.kind == TrackKind.image ||
                        currentTrack.kind == TrackKind.shape) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          const Expanded(child: Text('Opacity', style: TextStyle(color: Colors.white70))),
                          Text('${(currentTransform.opacity * 100).round()}%',
                            style: const TextStyle(color: Colors.white54, fontSize: 11)),
                          IconButton(
                            tooltip: translateUiText('Reduce opacity'),
                            onPressed: () {
                              final t = currentTransform;
                              setSheetState(() => _applyEdit(TimelineEditing.updateClipTransformAtFrame(
                                 _project, trackId: trackId, clipId: clipId,
                                 timelineFrame: _safePlayhead,
                                 transform: TransformData(
                                  x: t.x, y: t.y, scaleX: t.scaleX,
                                  scaleY: t.scaleY, rotationDegrees: t.rotationDegrees,
                                  opacity: (t.opacity - 0.1).clamp(0.0, 1.0).toDouble(),
                                ),
                              )));
                            },
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          IconButton(
                            tooltip: translateUiText('Increase opacity'),
                            onPressed: () {
                              final t = currentTransform;
                              setSheetState(() => _applyEdit(TimelineEditing.updateClipTransformAtFrame(
                                 _project, trackId: trackId, clipId: clipId,
                                 timelineFrame: _safePlayhead,
                                 transform: TransformData(
                                  x: t.x, y: t.y, scaleX: t.scaleX,
                                  scaleY: t.scaleY, rotationDegrees: t.rotationDegrees,
                                  opacity: (t.opacity + 0.1).clamp(0.0, 1.0).toDouble(),
                                ),
                              )));
                            },
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Text(
                      'Changes are saved automatically.',
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                  ),
                ),
              ),
            );
          },
              ),
            ),
          ),
        );
      },
    );
    _clipInspectorOverlay = inspectorEntry;
    Overlay.of(context).insert(inspectorEntry);
  }

  void _closeClipInspector() {
    final entry = _clipInspectorOverlay;
    _clipInspectorOverlay = null;
    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
  }

  void _togglePlayback() {
    if (_playbackRequested ||
        _isPlaying ||
        (_playbackFrameDriver?.isRunning ?? false)) {
      _pausePlayback();
      return;
    }

    if (_safePlayhead >= _durationFrames) {
      setState(() => _playheadFrame = 0);
      _syncTimelineScroll(0, fromPlayback: true);
    }
    setState(() {
      _playbackRequested = true;
      _isPlaying = true;
    });
    _playbackSessionToken++;
    _persistentPlaybackFailureClipId = null;
    _playbackHandoffQueued = false;
    _persistentSegmentTransitionQueued = false;
    unawaited(_startPlaybackAtFrame(_safePlayhead, _playbackSessionToken));
  }

  EvaluatedClip? _activeVideoClipAt(int frame) {
    final active = _project.evaluateAtFrame(frame).where((item) {
      if (item.track.kind != TrackKind.video || item.clip.assetId == null) {
        return false;
      }
      final asset = _findAsset(item.clip.assetId);
      return asset != null &&
          asset.kind == TrackKind.video &&
          asset.uri.trim().isNotEmpty;
    }).toList(growable: false);
    if (active.isEmpty) return null;
    for (final item in active) {
      if (item.track.isPrimaryVideo) return item;
    }
    return active.first;
  }

  Future<void> _startPlaybackAtFrame(int timelineFrame, int token) async {
    if (!mounted || !_playbackRequested || token != _playbackSessionToken) return;
    final frame = timelineFrame
        .clamp(0, math.max(0, _durationFrames - 1))
        .toInt();
    if (frame != _safePlayhead) {
      _playheadFrame = frame;
      _syncTimelineScroll(
        frame / math.max(1, _durationFrames) * _timelineScaleWidth,
        fromPlayback: true,
      );
    }

    final video = _activeVideoClipAt(frame);
    final assetId = video?.clip.assetId;
    if (Platform.isAndroid &&
        video != null &&
        assetId != null &&
        _persistentPlaybackFailureClipId != video.clip.id) {
      _playbackFrameDriver?.dispose();
      _playbackFrameDriver = null;
      if (_playbackTicker.isActive) _playbackTicker.stop();
      _previewFrameSources
        ..clear()
        ..addEntries(
          _project.assets
              .where((asset) => asset.kind == TrackKind.video)
              .map((asset) => MapEntry(
                    asset.id,
                    AndroidFrameSource(path: asset.uri),
                  )),
        );
      final clipEndFrame = video.clip.endFrame
          .clamp(video.clip.startFrame + 1, _durationFrames)
          .toInt();
      _persistentSegmentEndFrame = clipEndFrame;
      try {
        await _persistentPreviewPlaybackController.start(
          clipId: video.clip.id,
          assetId: assetId,
          clipStartFrame: video.clip.startFrame,
          clipEndFrame: clipEndFrame,
          initialTimelineFrame: frame,
          sourceFrameAtStart: video.sourceFrame,
          frameRateNumerator: _project.frameRateNumerator,
          frameRateDenominator: _project.frameRateDenominator,
          projectDurationFrames: _durationFrames,
        );
        if (!mounted ||
            !_playbackRequested ||
            token != _playbackSessionToken) {
          await _persistentPreviewPlaybackController.stop();
          return;
        }
        if (!_playbackTicker.isActive) _playbackTicker.start();
        if (!_isPlaying) setState(() => _isPlaying = true);
        return;
      } catch (error) {
        _persistentPlaybackFailureClipId = video.clip.id;
        debugPrint('[FlutterFramePlayback] persistent decoder fallback: $error');
      }
    }

    if (!mounted || !_playbackRequested || token != _playbackSessionToken) return;
    _startTimelineFrameDriver(frame);
  }

  void _startTimelineFrameDriver(int frame) {
    _playbackFrameDriver?.dispose();
    final scheduler = PlaybackScheduler(
      clock: StopwatchMonotonicClock(),
      frameRateNumerator: _project.frameRateNumerator,
      frameRateDenominator: _project.frameRateDenominator,
      durationFrames: _durationFrames,
      initialFrame: frame,
    );
    final driver = PlaybackFrameDriver(
      scheduler: scheduler,
      onFrame: _onPlaybackSnapshot,
    );
    _playbackFrameDriver = driver;
    driver.play();
    if (driver.isRunning && !_playbackTicker.isActive) {
      _playbackTicker.start();
    }
  }

  void _queuePersistentHandoff(int frame, int token) {
    if (_playbackHandoffQueued) return;
    _playbackHandoffQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_playbackRequested || token != _playbackSessionToken) {
        _playbackHandoffQueued = false;
        return;
      }
      if (_playbackTicker.isActive) _playbackTicker.stop();
      _playbackFrameDriver?.pause();
      _playbackFrameDriver?.dispose();
      _playbackFrameDriver = null;
      _playbackHandoffQueued = false;
      await _startPlaybackAtFrame(frame, token);
    });
  }

  void _queuePersistentSegmentContinue(int token) {
    if (_persistentSegmentTransitionQueued) return;
    _persistentSegmentTransitionQueued = true;
    final nextFrame = _persistentSegmentEndFrame;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_playbackTicker.isActive) _playbackTicker.stop();
      await _persistentPreviewPlaybackController.stop();
      if (!mounted || !_playbackRequested || token != _playbackSessionToken) {
        _persistentSegmentTransitionQueued = false;
        return;
      }
      _persistentSegmentTransitionQueued = false;
      _persistentSegmentEndFrame = 0;
      if (nextFrame >= _durationFrames) {
        _finishPlayback();
        return;
      }
      await _startPlaybackAtFrame(nextFrame, token);
    });
  }

  void _queuePersistentFallback(int frame, int token) {
    if (_playbackHandoffQueued) return;
    _playbackHandoffQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_playbackTicker.isActive) _playbackTicker.stop();
      await _persistentPreviewPlaybackController.stop();
      if (!mounted || !_playbackRequested || token != _playbackSessionToken) {
        _playbackHandoffQueued = false;
        return;
      }
      _playbackHandoffQueued = false;
      _startTimelineFrameDriver(frame);
    });
  }

  void _onPersistentPlaybackStateChanged() {
    if (!mounted ||
        !_playbackRequested ||
        !_persistentPreviewPlaybackController.isActive) {
      return;
    }
    final snapshot = _persistentPreviewPlaybackController.snapshot;
    if (snapshot.error != null) {
      final failedClipId = _persistentPreviewPlaybackController.clipId;
      if (failedClipId != null) {
        _persistentPlaybackFailureClipId = failedClipId;
      }
      _queuePersistentFallback(_safePlayhead, _playbackSessionToken);
    } else if (snapshot.isAtEndOfStream) {
      _queuePersistentSegmentContinue(_playbackSessionToken);
    }
  }

  void _pausePlayback() {
    _playbackRequested = false;
    _playbackSessionToken++;
    _playbackHandoffQueued = false;
    _persistentSegmentTransitionQueued = false;
    if (_playbackTicker.isActive) _playbackTicker.stop();
    if (_persistentPreviewPlaybackController.isActive) {
      unawaited(_persistentPreviewPlaybackController.stop());
    }
    _playbackFrameDriver?.pause();
    if (mounted && _isPlaying) setState(() => _isPlaying = false);
  }

  void _finishPlayback() {
    _playbackRequested = false;
    _playbackHandoffQueued = false;
    _persistentSegmentTransitionQueued = false;
    if (_playbackTicker.isActive) _playbackTicker.stop();
    _playbackFrameDriver?.dispose();
    _playbackFrameDriver = null;
    if (mounted && _isPlaying) setState(() => _isPlaying = false);
  }

  void _onPlaybackSnapshot(PlaybackSnapshot snapshot) {
    if (!mounted) return;
    final frame = snapshot.frame.clamp(0, _durationFrames).toInt();
    if (frame != _safePlayhead) {
      final target = frame / math.max(1, _durationFrames) * _timelineScaleWidth;
      _syncTimelineScroll(target, fromPlayback: true);
    }

    final persistent = _persistentPreviewPlaybackController;
    if (_playbackRequested &&
        persistent.isActive &&
        !snapshot.isPlaying &&
        frame >= _persistentSegmentEndFrame - 1 &&
        !_persistentSegmentTransitionQueued) {
      _queuePersistentSegmentContinue(_playbackSessionToken);
    } else if (_playbackRequested &&
        !persistent.isActive &&
        snapshot.isPlaying &&
        !_playbackHandoffQueued &&
        Platform.isAndroid) {
      final activeVideo = _activeVideoClipAt(frame);
      if (activeVideo != null &&
          activeVideo.clip.id != _persistentPlaybackFailureClipId) {
        _queuePersistentHandoff(frame, _playbackSessionToken);
      }
    } else if (_playbackRequested &&
        !snapshot.isPlaying &&
        !persistent.isActive &&
        !_playbackHandoffQueued &&
        !_persistentSegmentTransitionQueued &&
        frame >= _durationFrames) {
      _finishPlayback();
    }

    final shouldShowPlaying = _playbackRequested &&
        (snapshot.isPlaying ||
            persistent.isActive ||
            _playbackHandoffQueued ||
            _persistentSegmentTransitionQueued);
    if (_isPlaying != shouldShowPlaying) {
      setState(() => _isPlaying = shouldShowPlaying);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _pausePlayback();
    }
  }

  void _onPreviewFramesChanged() {
    if (!mounted) return;
    if (_persistentPreviewPlaybackController.hasPendingPreviewSubmission) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _persistentPreviewPlaybackController.recordPreviewFrameSubmitted();
        }
      });
    }
    debugPrint(
      '[FlutterFramePreviewUI] controller_notified '
      'playhead_frame=$_safePlayhead',
    );
    setState(() {});
  }

  void _schedulePreviewFrameSync() {
    if (_previewSyncScheduled) return;
    _previewSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _previewSyncScheduled = false;
      if (!mounted) return;
      _previewFrameSources
        ..clear()
        ..addEntries(
          _project.assets
              .where((asset) => asset.kind == TrackKind.video)
              .map((asset) => MapEntry(
                    asset.id,
                    AndroidFrameSource(path: asset.uri),
                  )),
        );
      debugPrint(
        '[FlutterFramePreviewUI] synchronize '
        'project=${_project.id} timeline_frame=$_safePlayhead '
        'video_assets=${_previewFrameSources.length}',
      );
      _previewFrameController.synchronize(
        project: _project,
        timelineFrame: _safePlayhead,
      );
    });
  }

  AssetReference? _findAsset(String? assetId) {
    if (assetId == null) return null;
    for (final asset in _project.assets) {
      if (asset.id == assetId) return asset;
    }
    return null;
  }

  Widget _previewTransformHandleControl() {
    return Tooltip(
      message: translateUiText('Drag outward or inward to resize • Move around the center to rotate'),
      child: Listener(
        key: const ValueKey('preview-transform-handle-hitbox'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: _startTransformHandleDrag,
        onPointerMove: _updateTransformHandleDrag,
        onPointerUp: _finishTransformHandleDrag,
        onPointerCancel: _cancelTransformHandleDrag,
        child: SizedBox(
          width: 56,
          height: 56,
          child: Center(
            child: Container(
              key: const ValueKey('preview-unified-transform-control'),
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                border: Border.all(color: Colors.white, width: 1.2),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.open_in_full_rounded,
                size: 16,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewMediaFallback(AssetReference asset) {
    return ColoredBox(
      color: const Color(0xFF15161B),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight =
              constraints.maxHeight.isFinite ? constraints.maxHeight : 80.0;
          final iconSize =
              (availableHeight * 0.42).clamp(16.0, 30.0).toDouble();
          final spacing = math.min(7.0, availableHeight * 0.08);
          final fontSize = availableHeight < 48 ? 8.0 : 10.0;
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.movie_outlined,
                  color: Colors.white38,
                  size: iconSize,
                ),
                SizedBox(height: spacing),
                Text(
                  asset.displayName ?? translateUiText('Preparing preview'),
                  translate: false,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: fontSize,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }


  Widget _applyClipEffectGraph(Widget child, TimelineClip clip) {
    if (clip.effectGraph.nodes.isEmpty || clip.effectGraph.validate().isNotEmpty) return child;
    for (final node in clip.effectGraph.topologicalOrder()) {
      switch (node.kind) {
        case EffectNodeKind.source:
        case EffectNodeKind.output:
        case EffectNodeKind.blend:
          break;
        case EffectNodeKind.blur:
          final sigma = (node.parameters['sigma'] ?? 4).clamp(0.0,24.0).toDouble();
          child = ImageFiltered(imageFilter:ui.ImageFilter.blur(sigmaX:sigma,sigmaY:sigma),child:child);
          break;
        case EffectNodeKind.opacity:
          child = Opacity(opacity:(node.parameters['opacity'] ?? 1).clamp(0.0,1.0).toDouble(),child:child);
          break;
        case EffectNodeKind.colorAdjust:
          final brightness = (node.parameters['brightness'] ?? 0).clamp(-1.0, 1.0).toDouble();
          final contrast = (node.parameters['contrast'] ?? 1).clamp(0.0, 2.5).toDouble();
          final saturation = (node.parameters['saturation'] ?? 1).clamp(0.0, 2.5).toDouble();
          final temperature = (node.parameters['temperature'] ?? 0).clamp(-1.0, 1.0).toDouble();
          final inverse = 1 - saturation;
          final red = .213 * inverse;
          final green = .715 * inverse;
          final blue = .072 * inverse;
          final offset = (0.5 - contrast * .5 + brightness) * 255;
          child = ColorFiltered(
            colorFilter: ColorFilter.matrix([
              contrast * (red + saturation), contrast * green, contrast * blue, 0, offset + temperature * 22,
              contrast * red, contrast * (green + saturation), contrast * blue, 0, offset + temperature * 7,
              contrast * red, contrast * green, contrast * (blue + saturation), 0, offset - temperature * 22,
              0, 0, 0, 1, 0,
            ]),
            child: child,
          );
          break;
      }
    }
    return child;
  }

  Widget _previewComposition(List<EvaluatedClip> evaluatedLayers) {
    Widget composition = Stack(
      children: [
        for (final evaluated in evaluatedLayers)
          if (evaluated.track.kind == TrackKind.video ||
              evaluated.track.kind == TrackKind.image)
            _previewMediaLayer(evaluated)
          else if (evaluated.track.kind == TrackKind.text ||
              evaluated.track.kind == TrackKind.shape)
            _previewGeneratedLayer(evaluated),
      ],
    );
    for (final adjustment in evaluatedLayers.where(
      (item) => item.track.kind == TrackKind.adjustment,
    )) {
      composition = _applyClipEffectGraph(composition, adjustment.clip);
    }
    return composition;
  }

  Widget _previewMediaLayer(EvaluatedClip evaluated) {
    final asset = _findAsset(evaluated.clip.assetId);
    if (asset == null) return const SizedBox.shrink();
    final isSelected = evaluated.track.id == _selectedTrackId &&
        evaluated.clip.id == _selectedClipId;
    final transform = evaluated.clip.transformAtFrame(_safePlayhead);
    final decoded =
        _previewFrameController.displayedFrameForClip(evaluated.clip.id);
    var rotationDegrees = 0;
    var mediaWidth = asset.width ?? _project.width;
    var mediaHeight = asset.height ?? _project.height;
    late final Widget media;

    if (evaluated.track.kind == TrackKind.video &&
        decoded is NativeTextureVideoFrame) {
      rotationDegrees = decoded.rotationDegrees;
      mediaWidth = decoded.width;
      mediaHeight = decoded.height;
      media = FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: decoded.width.toDouble(),
          height: decoded.height.toDouble(),
          child: NativeRendererTextureView(textureId: decoded.textureId),
        ),
      );
    } else if (evaluated.track.kind == TrackKind.video &&
        decoded is AndroidEncodedVideoFrame) {
      rotationDegrees = decoded.rotationDegrees;
      mediaWidth = decoded.width;
      mediaHeight = decoded.height;
      media = Image.memory(
        decoded.encodedBytes,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _previewMediaFallback(asset),
      );
    } else {
      final mediaPath = evaluated.track.kind == TrackKind.image
          ? asset.uri
          : asset.thumbnailUri;
      if (mediaPath != null) {
        media = Image.file(
          File(mediaPath),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => _previewMediaFallback(asset),
        );
      } else {
        media = _previewMediaFallback(asset);
      }
    }

    final quarterTurns = (rotationDegrees ~/ 90) % 4;
    final displayAspectRatio =
        quarterTurns.isOdd && mediaHeight > 0 && mediaWidth > 0
            ? mediaHeight / mediaWidth
            : mediaWidth > 0 && mediaHeight > 0
                ? mediaWidth / mediaHeight
                : _project.width / _project.height;
    final orientedMedia = quarterTurns == 0
        ? media
        : RotatedBox(quarterTurns: quarterTurns, child: media);

    return Positioned.fill(
      child: Center(
        child: Transform.translate(
          offset: Offset(transform.x, transform.y),
          child: Transform.rotate(
            angle: transform.rotationDegrees * math.pi / 180,
            child: Transform.scale(
              scaleX: transform.scaleX,
              scaleY: transform.scaleY,
              child: Opacity(
                opacity: transform.opacity.clamp(0.0, 1.0).toDouble(),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    IgnorePointer(
                      ignoring: false,
                      child: Listener(
                        key: ValueKey(
                          'preview-object-interaction-' + evaluated.clip.id,
                        ),
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (event) => _handleObjectPointerDown(event, evaluated.track.id, evaluated.clip.id),
                        onPointerMove: _handleObjectPointerMove,
                        onPointerUp: _handleObjectPointerEnd,
                        onPointerCancel: _handleObjectPointerEnd,
                        child: KeyedSubtree(
                          key: isSelected
                              ? const ValueKey('preview-selected-object')
                              : null,
                          child: Container(
                            key: isSelected ? _previewSelectedObjectKey : null,
                          decoration: isSelected
                              ? BoxDecoration(
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.2,
                                  ),
                                )
                              : null,
                          child: AspectRatio(
                            aspectRatio: displayAspectRatio.isFinite &&
                                    displayAspectRatio > 0
                                ? displayAspectRatio
                                : 1,
                            child: _applyClipEffectGraph(orientedMedia, evaluated.clip),
                          ),
                        ),
                        ),
                      ),
                    ),
                    if (isSelected)
                      Positioned(
                        right: -28,
                        bottom: -28,
                        child: _previewTransformHandleControl(),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
  Widget _previewGeneratedLayer(EvaluatedClip evaluated) {
    final kind = evaluated.track.kind;
    final isText = kind == TrackKind.text;
    if (!isText && kind != TrackKind.shape) {
      return const SizedBox.shrink();
    }

    final clipText = evaluated.clip.text?.trim();
    // An empty text clip has no visual content. Never substitute a track name
    // or an editor empty-state prompt into the composition.
    if (isText && (clipText == null || clipText.isEmpty)) {
      return const SizedBox.shrink();
    }

    final isSelected = evaluated.track.id == _selectedTrackId &&
        evaluated.clip.id == _selectedClipId;
    final transform = evaluated.clip.transformAtFrame(_safePlayhead);
    final Widget content = isText
        ? ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 100,
              maxWidth: 340,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              child: Text(
                clipText!,
                textAlign: switch (evaluated.clip.textAlign) {
                  'left' => TextAlign.left,
                  'right' => TextAlign.right,
                  _ => TextAlign.center,
                },
                style: TextStyle(
                  fontFamily: evaluated.clip.fontFamily,
                  fontSize: evaluated.clip.fontSize,
                  height: 1.08,
                  fontWeight: FontWeight.values.firstWhere(
                    (weight) => weight.value == evaluated.clip.fontWeight,
                    orElse: () => FontWeight.w800,
                  ),
                  fontStyle: evaluated.clip.isItalic ? FontStyle.italic : FontStyle.normal,
                  letterSpacing: evaluated.clip.letterSpacing,
                  color: Color(evaluated.clip.textColor),
                  shadows: const [
                    Shadow(
                      color: Colors.black87,
                      blurRadius: 4,
                      offset: Offset(1, 1),
                    ),
                  ],
                ),
              ),
            ),
          )
        : SizedBox(
            key: ValueKey('preview-shape-content-${evaluated.clip.id}'),
            width: 220,
            height: 120,
            child: Center(
              child: clipText == null || clipText.isEmpty
                  ? const SizedBox.shrink()
                  : Text(
                      clipText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          );

    return Positioned.fill(
      child: Center(
        child: Transform.translate(
          offset: Offset(transform.x, transform.y),
          child: Transform.rotate(
            angle: transform.rotationDegrees * math.pi / 180,
            child: Transform.scale(
              scaleX: transform.scaleX,
              scaleY: transform.scaleY,
              child: Opacity(
                opacity: transform.opacity.clamp(0.0, 1.0).toDouble(),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    IgnorePointer(
                      ignoring: false,
                      child: Listener(
                        key: ValueKey(
                          'preview-object-interaction-' + evaluated.clip.id,
                        ),
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (event) => _handleObjectPointerDown(
                          event,
                          evaluated.track.id,
                          evaluated.clip.id,
                        ),
                        onPointerMove: _handleObjectPointerMove,
                        onPointerUp: _handleObjectPointerEnd,
                        onPointerCancel: _handleObjectPointerEnd,
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: KeyedSubtree(
                            key: isSelected
                                ? const ValueKey('preview-selected-object')
                                : null,
                            child: Container(
                              key: isSelected ? _previewSelectedObjectKey : null,
                              width: isText ? null : 220,
                              decoration: BoxDecoration(
                                color: isText
                                    ? Colors.transparent
                                    : Color(evaluated.clip.shapeFillColor),
                                shape: evaluated.clip.shapeType == 'ellipse'
                                    ? BoxShape.circle
                                    : BoxShape.rectangle,
                                borderRadius: evaluated.clip.shapeType == 'ellipse'
                                    ? null
                                    : BorderRadius.circular(
                                        evaluated.clip.shapeType == 'rectangle'
                                            ? 0
                                            : evaluated.clip.shapeCornerRadius,
                                      ),
                                border: evaluated.clip.shapeStrokeWidth > 0
                                    ? Border.all(
                                        color: Color(evaluated.clip.shapeStrokeColor),
                                        width: evaluated.clip.shapeStrokeWidth,
                                      )
                                    : isSelected
                                        ? Border.all(
                                            color: Colors.white,
                                            width: 1.2,
                                          )
                                        : null,
                              ),
                              child: _applyClipEffectGraph(
                                content,
                                evaluated.clip,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (isSelected)
                      Positioned(
                        right: 3.1,
                        bottom: 8,
                        child: _previewTransformHandleControl(),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _closeClipInspector();
    _persistentPreviewPlaybackController.removeListener(_onPersistentPlaybackStateChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (_playbackTicker.isActive) _playbackTicker.stop();
    _playbackFrameDriver?.dispose();
    final playbackStop = _persistentPreviewPlaybackController.stop();
    _persistentPreviewPlaybackController.dispose();
    unawaited(playbackStop.whenComplete(_persistentPlaybackFrameSource.dispose));
    _playbackTicker.dispose();
    _previewFrameController.removeListener(_onPreviewFramesChanged);
    _previewFrameController.dispose();
    _autosaveTimer?.cancel();
    _rulerScrollController.dispose();
    for (final controller in _trackScrollControllers.values) {
      controller.dispose();
    }
    _previewTransformationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _schedulePreviewFrameSync();
    return Scaffold(
      backgroundColor: const Color(0xFF101116),
      appBar: AppBar(
        toolbarHeight: 44,
        backgroundColor: const Color(0xFF101116),
        titleSpacing: 8,
        title: Row(
          children: [
            const Text(
              'FLUTTER FRAME',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 8),
            Container(width: 1, height: 16, color: Colors.white24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _project.name,
                translate: false,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: Colors.white54),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: translateUiText('Undo'),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            padding: EdgeInsets.zero,
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded, size: 18),
          ),
          IconButton(
            tooltip: translateUiText('Redo'),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            padding: EdgeInsets.zero,
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo_rounded, size: 18),
          ),
          IconButton(
            tooltip: translateUiText('More editor actions'),
            visualDensity: VisualDensity.compact,
            onPressed: _showEditorActions,
            icon: const Icon(Icons.more_vert_rounded, size: 21),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 2, right: 6),
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(54, 30),
                padding: const EdgeInsets.symmetric(horizontal: 9),
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(fontSize: 10),
              ),
              onPressed: () => _showMessage(
                'Export video belum tersedia; pipeline masuk Phase 7.',
              ),
              child: const Text('Export'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minTimelineHeight = math.min(170.0, constraints.maxHeight);
            final maxTimelineHeight =
                math.max(minTimelineHeight, constraints.maxHeight * 0.72);
            final timelineHeight = _timelineHeight
                .clamp(minTimelineHeight, maxTimelineHeight)
                .toDouble();
            return Column(
              children: [
                Expanded(child: _preview()),
                _transport(),
                GestureDetector(
                  key: const ValueKey('timeline-height-resize-handle'),
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (details) {
                    setState(() {
                      _timelineHeight = (_timelineHeight - details.delta.dy)
                          .clamp(minTimelineHeight, maxTimelineHeight)
                          .toDouble();
                    });
                  },
                  child: SizedBox(
                    width: double.infinity,
                    height: 12,
                    child: ColoredBox(
                      color: _panel,
                      child: Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white38,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: timelineHeight, child: _timeline()),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: _toolBar(),
      ),
    );
  }

  void _changePreviewZoom(double delta) {
    setState(() {
      _previewZoom = (_previewZoom + delta).clamp(0.5, 4.0).toDouble();
      _previewTransformationController.value = Matrix4.identity()
        ..scale(_previewZoom);
    });
  }

  Widget _preview() {
    final evaluatedLayers = _project.evaluateAtFrame(_safePlayhead).toList()
      ..sort((a, b) {
        int layerRank(EvaluatedClip item) {
          if (_isPrimaryVideoTrack(item.track)) return 0;
          if (item.track.kind == TrackKind.video ||
              item.track.kind == TrackKind.image) return 1;
          if (item.track.kind == TrackKind.adjustment) return 2;
          if (item.track.kind == TrackKind.shape) return 3;
          if (item.track.kind == TrackKind.text) return 4;
          return 5;
        }
        return layerRank(a).compareTo(layerRank(b));
      });

    return Container(
      key: const ValueKey('preview-workspace'),
      width: double.infinity,
      height: double.infinity,
      color: const Color(0xFF202124),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final aspect = _project.width / _project.height;
          var canvasWidth = constraints.maxWidth;
          var canvasHeight = canvasWidth / aspect;
          if (canvasHeight > constraints.maxHeight) {
            canvasHeight = constraints.maxHeight;
            canvasWidth = canvasHeight * aspect;
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: SizedBox(
                  key: const ValueKey('preview-canvas'),
                  width: canvasWidth,
                  height: canvasHeight,
                  child: ClipRect(
                    child: InteractiveViewer(
                      key: const ValueKey('preview-viewport'),
                      transformationController:
                          _previewTransformationController,
                      minScale: 0.5,
                      maxScale: 4,
                      panEnabled: _previewPanMode,
                      scaleEnabled: false,
                      boundaryMargin: const EdgeInsets.all(120),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF050505),
                          border: Border.all(
                            color: Colors.white12,
                            width: 0.7,
                          ),
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: _previewComposition(evaluatedLayers),
                            ),
                            if (_previewGridVisible ||
                                _previewCenterGuidesVisible ||
                                _previewSafeAreaVisible ||
                                _previewSnapXActive ||
                                _previewSnapYActive)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    key: const ValueKey('preview-guide-overlay'),
                                    painter: _PreviewGuidePainter(
                                      showGrid: _previewGridVisible,
                                      showCenter: _previewCenterGuidesVisible,
                                      showSafeArea: _previewSafeAreaVisible,
                                      snapX: _previewSnapXActive,
                                      snapY: _previewSnapYActive,
                                    ),
                                  ),
                                ),
                              ),
                            if (_previewSnapXActive && _previewSnapYActive)
                              Positioned(
                                top: 7,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: Container(
                                    key: const ValueKey(
                                      'preview-center-snap-indicator',
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE8FCFF),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      'CENTER',
                                      style: TextStyle(
                                        color: Color(0xFF18232A),
                                        fontSize: 8,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.8,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: _previewSmartPanel(
                  maxPanelHeight: math.max(56.0, constraints.maxHeight - 64),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _previewSmartPanel({required double maxPanelHeight}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_previewToolsExpanded)
          Container(
            key: const ValueKey('preview-smart-panel'),
            width: 204,
            decoration: BoxDecoration(
              color: const Color(0xF0181A22),
              border: Border.all(color: Colors.white24, width: 0.8),
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black45,
                  blurRadius: 14,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(228.0, maxPanelHeight),
              ),
              child: SingleChildScrollView(
                key: const ValueKey('preview-smart-panel-scroll'),
                padding: const EdgeInsets.all(9),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(4, 1, 4, 5),
                      child: Text(
                        'PREVIEW TOOLS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    _previewPanelAction(
                      keyName: 'preview-tool-grid',
                      icon: _previewGridVisible
                          ? Icons.grid_on_rounded
                          : Icons.grid_off_rounded,
                      label: _previewGridVisible
                          ? 'Hide 3×3 grid'
                          : 'Show 3×3 grid',
                      active: _previewGridVisible,
                      onTap: () => setState(
                        () => _previewGridVisible = !_previewGridVisible,
                      ),
                    ),
                    _previewPanelAction(
                      keyName: 'preview-tool-center-guides',
                      icon: Icons.center_focus_strong_rounded,
                      label: _previewCenterGuidesVisible
                          ? 'Hide center guides'
                          : 'Show center guides',
                      active: _previewCenterGuidesVisible,
                      onTap: () => setState(
                        () => _previewCenterGuidesVisible =
                            !_previewCenterGuidesVisible,
                      ),
                    ),
                    _previewPanelAction(
                      keyName: 'preview-tool-safe-area',
                      icon: Icons.crop_free_rounded,
                      label: _previewSafeAreaVisible
                          ? 'Hide safe area'
                          : 'Show safe area',
                      active: _previewSafeAreaVisible,
                      onTap: () => setState(
                        () => _previewSafeAreaVisible =
                            !_previewSafeAreaVisible,
                      ),
                    ),
                    const Divider(height: 8, color: Colors.white12),
                    _previewPanelAction(
                      keyName: 'preview-tool-pan',
                      icon: _previewPanMode
                          ? Icons.lock_outline_rounded
                          : Icons.pan_tool_alt_rounded,
                      label: translateUiText(
                        _previewPanMode ? 'Lock canvas' : 'Pan canvas',
                      ),
                      active: _previewPanMode,
                      onTap: () => setState(
                        () => _previewPanMode = !_previewPanMode,
                      ),
                    ),
                    SizedBox(
                      height: 34,
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: translateUiText('Zoom preview out'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 30,
                            ),
                            onPressed: () => _changePreviewZoom(-0.25),
                            icon: const Icon(
                              Icons.remove_rounded,
                              size: 17,
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: Text(
                                'Zoom  ${(_previewZoom * 100).round()}%',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: translateUiText('Zoom preview in'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 30,
                            ),
                            onPressed: () => _changePreviewZoom(0.25),
                            icon: const Icon(
                              Icons.add_rounded,
                              size: 17,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _previewPanelAction(
                      keyName: 'preview-tool-reset',
                      icon: Icons.fit_screen_rounded,
                      label: 'Reset Preview view',
                      active: false,
                      onTap: () => setState(() {
                        _previewZoom = 1;
                        _previewPanMode = false;
                        _previewTransformationController.value =
                            Matrix4.identity();
                      }),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_previewToolsExpanded) const SizedBox(height: 6),
        IconButton.filled(
          key: const ValueKey('preview-tools-toggle'),
          tooltip: translateUiText(
            _previewToolsExpanded
                ? 'Close preview tools'
                : 'Open preview tools',
          ),
          visualDensity: VisualDensity.compact,
          onPressed: () => setState(
            () => _previewToolsExpanded = !_previewToolsExpanded,
          ),
          icon: Icon(
            _previewToolsExpanded
                ? Icons.close_rounded
                : Icons.tune_rounded,
            size: 19,
          ),
        ),
      ],
    );
  }

  Widget _previewPanelAction({
    required String keyName,
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: label,
      child: InkWell(
        key: ValueKey(keyName),
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: SizedBox(
        height: 32,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Row(
            children: [
              Icon(
                icon,
                size: 15,
                color: active ? _accent : Colors.white70,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: active ? Colors.white : Colors.white70,
                    fontWeight:
                        active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (active)
                const Icon(
                  Icons.check_rounded,
                  size: 13,
                  color: _accent,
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
      key: const ValueKey('transport-controls'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _formatFrame(_safePlayhead),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const ValueKey('transport-go-to-start'),
                    tooltip: translateUiText('Go to start'),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 36,
                      height: 36,
                    ),
                    onPressed: () => _scrollTimelineToFrame(0),
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                  IconButton.filled(
                    key: const ValueKey('transport-play'),
                    tooltip: translateUiText(
                      _isPlaying ? 'Pause playback' : 'Play',
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 40,
                    ),
                    onPressed: _togglePlayback,
                    icon: Icon(
                      _isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('transport-go-to-end'),
                    tooltip: translateUiText('Go to end'),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 36,
                      height: 36,
                    ),
                    onPressed: () => _scrollTimelineToFrame(_durationFrames),
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                _formatFrame(_durationFrames),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white54,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? get _primaryVideoTrackId {
    for (final track in _project.tracks) {
      if (track.kind == TrackKind.video && track.isPrimaryVideo) {
        return track.id;
      }
    }
    // Legacy imports created a new footage track while leaving the starter
    // placeholder empty. Prefer the first populated video track in that case.
    for (final track in _project.tracks) {
      if (track.kind == TrackKind.video &&
          track.clips.any((clip) => clip.assetId != null)) {
        return track.id;
      }
    }
    for (final track in _project.tracks) {
      if (track.kind == TrackKind.video) return track.id;
    }
    return null;
  }

  bool _isPrimaryVideoTrack(TimelineTrack track) =>
      track.kind == TrackKind.video && track.id == _primaryVideoTrackId;

  String _timelineCategoryForTrack(TimelineTrack track) {
    switch (track.kind) {
      case TrackKind.video:
        return _isPrimaryVideoTrack(track) ? 'edit' : 'overlay';
      case TrackKind.image:
        return 'overlay';
      case TrackKind.audio:
        return 'audio';
      case TrackKind.text:
        final name = track.name.toLowerCase();
        return name.contains('caption') || name.contains('subtitle')
            ? 'captions'
            : 'text';
      case TrackKind.shape:
        return 'shape';
      case TrackKind.adjustment:
        return track.name.toLowerCase().contains('effect') ? 'effects' : 'filter';
    }
  }

  String _timelineCategoryLabel(String category) {
    return switch (category) {
      'edit' => 'Edit',
      'overlay' => 'Overlay',
      'audio' => 'Audio',
      'text' => 'Text',
      'shape' => 'Shape',
      'effects' => 'Effects',
      'captions' => 'Captions',
      'filter' => 'Filter',
      _ => 'Timeline',
    };
  }

  IconData _timelineCategoryIcon(String category) {
    return switch (category) {
      'edit' => Icons.movie_outlined,
      'overlay' => Icons.layers_outlined,
      'audio' => Icons.music_note_rounded,
      'text' => Icons.title_rounded,
      'shape' => Icons.category_outlined,
      'effects' => Icons.auto_awesome_rounded,
      'captions' => Icons.subtitles_rounded,
      'filter' => Icons.tune_rounded,
      _ => Icons.movie_outlined,
    };
  }

  List<TimelineTrack> get _orderedTimelineTracks {
    // Timeline order is intentionally different from Preview compositing:
    // the primary video is the first row here, but remains the lowest layer
    // in Preview because it is painted before all overlays.
    const order = <String>[
      'edit',
      'overlay',
      'audio',
      'text',
      'shape',
      'effects',
      'captions',
      'filter',
    ];
    final hasPopulatedVideo = _project.tracks.any(
      (track) =>
          track.kind == TrackKind.video &&
          track.clips.any((clip) => clip.assetId != null),
    );
    final indexed = _project.tracks.asMap().entries.where((entry) {
      final track = entry.value;
      // Hide an unused starter video placeholder once a real main video has
      // been imported; it is not an overlay lane and has no clip content.
      if (hasPopulatedVideo &&
          track.kind == TrackKind.video &&
          track.id != _primaryVideoTrackId &&
          track.clips.every((clip) => clip.assetId == null)) {
        return false;
      }
      return true;
    }).toList();
    indexed.sort((a, b) {
      final rankA = order.indexOf(_timelineCategoryForTrack(a.value));
      final rankB = order.indexOf(_timelineCategoryForTrack(b.value));
      final comparison = rankA.compareTo(rankB);
      return comparison == 0 ? a.key.compareTo(b.key) : comparison;
    });
    return indexed.map((entry) => entry.value).toList();
  }

  List<TimelineTrack> get _timelineTracksForDisplay {
    final ordered = _orderedTimelineTracks;
    final focus = _focusedTimelineCategory;
    if (focus == null || focus == 'edit') return ordered;
    final focused = ordered.where(
      (track) => _timelineCategoryForTrack(track) == focus,
    );
    final primary = ordered
        .where((track) => _timelineCategoryForTrack(track) == 'edit')
        .take(1);
    final result = <TimelineTrack>[];
    // Keep the main-video timing reference at the top of focused timelines.
    for (final track in [...primary, ...focused]) {
      if (!result.any((item) => item.id == track.id)) result.add(track);
    }
    return result;
  }

  bool _hasTracksForCategory(String category) {
    return _project.tracks.any(
      (track) => _timelineCategoryForTrack(track) == category,
    );
  }

  void _focusTimelineCategory(String category, {String? trackId}) {
    final matching = _orderedTimelineTracks.where(
      (track) => _timelineCategoryForTrack(track) == category,
    );
    final targetTrackId =
        trackId ?? (matching.isEmpty ? null : matching.first.id);
    setState(() {
      _focusedTimelineCategory = category;
      _selectedTrackId = targetTrackId;
      _selectedClipId = null;
      _activeTool = 'Transform';
    });
    _scheduleVisibleLaneSync();
  }

  void _showAllTimelineTracks() {
    setState(() {
      _focusedTimelineCategory = null;
      _selectedTrackId = null;
      _selectedClipId = null;
      _activeTool = 'Transform';
    });
    _scheduleVisibleLaneSync();
  }

  Widget _buildTimelineTrackList(
    double contentWidth,
    double scaleWidth,
    double centerOffset,
  ) {
    final tracks = _timelineTracksForDisplay;
    final focus = _focusedTimelineCategory;
    final emptyCategory =
        focus != null && focus != 'edit' && !_hasTracksForCategory(focus);
    if (tracks.isEmpty && !emptyCategory) {
      return const Center(
        child: Text(
          'No tracks yet. Use + to add a track.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
      );
    }

    Widget emptyCategoryRow() {
      final label = _timelineCategoryLabel(focus!);
      return SizedBox(
        key: ValueKey('timeline-empty-category-$focus'),
        height: 33,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Text(
              'NO ${label.toUpperCase()} CLIPS YET • USE THE TOOLBAR BELOW',
              style: const TextStyle(
                color: Colors.white38,
                fontSize: 9,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }

    final hasCategoryLanes =
        tracks.any((track) => !_isPrimaryVideoTrack(track));
    final rows = <Widget>[];

    Widget primaryVideoSeparator() {
      return SizedBox(
        key: const ValueKey('timeline-primary-video-separator'),
        height: 14,
        child: Row(
          children: [
            SizedBox(width: _timelineGutter),
            Expanded(
              child: Container(
                height: 1,
                margin: const EdgeInsets.only(right: 8),
                color: Colors.white24,
              ),
            ),
          ],
        ),
      );
    }

    for (var index = 0; index < tracks.length; index++) {
      final track = tracks[index];
      rows.add(
        KeyedSubtree(
          key: ValueKey<String>(track.id),
          child: _trackRow(
            track,
            index,
            contentWidth,
            scaleWidth,
            centerOffset,
          ),
        ),
      );
      // The separator sits after Main Video and before every category lane.
      if (_isPrimaryVideoTrack(track) &&
          (hasCategoryLanes || emptyCategory)) {
        rows.add(primaryVideoSeparator());
      }
    }
    // Empty category content belongs below the separator and the Main Video
    // reference row, never above it.
    if (emptyCategory) rows.add(emptyCategoryRow());

    return SingleChildScrollView(
      key: const ValueKey('timeline-category-track-list'),
      scrollDirection: Axis.vertical,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: rows,
      ),
    );
  }

  Widget _timeline() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gutterWidth = _timelineGutter;
        _timelineLaneWidth =
            math.max(90.0, constraints.maxWidth - 16 - gutterWidth)
                .toDouble();
        final scaleWidth = _timelineScaleWidth;
        final contentWidth = _timelineContentWidth;
        final centerOffset = _timelineCenterOffset;
        final majorStep = _rulerMajorStep(scaleWidth);
        final majorCount = (_durationSeconds / majorStep).ceil();
        final minorStep = majorStep / 5;
        final minorCount = (_durationSeconds / minorStep).ceil();
        final frameTickStep = _rulerFrameTickStep(scaleWidth);
        final frameTickCount = frameTickStep > 0
            ? (_durationFrames / frameTickStep).floor()
            : -1;
        final keyframeClip = _findClip(_selectedTrackId, _selectedClipId);
        final keyframeFrames = <int>{
          if (keyframeClip != null)
            for (final track in keyframeClip.animationTracks.where(
              (item) => item.propertyPath.startsWith('transform.'),
            ))
              for (final keyframe in track.keyframes) keyframe.frame,
        }.toList()..sort();

        if (!_timelineInitialPositionScheduled) {
          _timelineInitialPositionScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scrollTimelineToFrame(_safePlayhead);
          });
        }

        return Listener(
          key: const ValueKey('timeline-gesture-surface'),
          onPointerDown: _onTimelinePointerDown,
          onPointerMove: _onTimelinePointerMove,
          onPointerUp: _onTimelinePointerEnd,
          onPointerCancel: _onTimelinePointerEnd,
          child: Container(
            width: double.infinity,
            height: double.infinity,
            color: _panel,
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(
                      _focusedTimelineCategory == null
                          ? 'TIMELINE'
                          : '${_timelineCategoryLabel(_focusedTimelineCategory!).toUpperCase()} TIMELINE',
                      key: const ValueKey('timeline-category-title'),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: translateUiText(
                        _trackHeadersVisible
                            ? 'Hide track headers'
                            : 'Show track headers',
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(
                        () => _trackHeadersVisible = !_trackHeadersVisible,
                      ),
                      icon: Icon(
                        _trackHeadersVisible
                            ? Icons.view_sidebar_rounded
                            : Icons.view_sidebar_outlined,
                        size: 17,
                      ),
                    ),
                    PopupMenuButton<TrackKind>(
                      tooltip: translateUiText('Add track'),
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
                      key: const ValueKey('timeline-zoom-out-control'),
                      tooltip: translateUiText('Zoom timeline out'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _changeTimelineZoom(
                        math.max(0.5, _timelineZoom - 0.5).toDouble(),
                      ),
                      icon: const Icon(Icons.zoom_out_rounded, size: 17),
                    ),
                    IconButton(
                      key: const ValueKey('timeline-zoom-control'),
                      tooltip: translateUiText('Zoom timeline in'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _changeTimelineZoom(
                        math.min(_maxTimelineZoom, _timelineZoom + 0.5).toDouble(),
                      ),
                      icon: const Icon(Icons.zoom_in_rounded, size: 17),
                    ),
                  ],
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          SizedBox(
                            key: const ValueKey('timeline-keyframe-row'),
                            height: 24,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (keyframeClip != null)
                                  for (final localFrame in keyframeFrames)
                                    Positioned(
                                      left: gutterWidth + centerOffset +
                                          ((keyframeClip.startFrame + localFrame - _safePlayhead) /
                                              math.max(1, _durationFrames)) *
                                              scaleWidth -
                                          4.5,
                                      top: 7,
                                      child: GestureDetector(
                                        key: ValueKey('timeline-keyframe-marker-$localFrame'),
                                        onTap: () => _scrollTimelineToFrame(
                                          keyframeClip.startFrame + localFrame,
                                        ),
                                        child: const Icon(
                                          Icons.diamond_rounded,
                                          size: 9,
                                          color: Color(0xFFFFD166),
                                        ),
                                      ),
                                    ),
                                Positioned(
                                  left: gutterWidth + centerOffset - 14,
                                  top: 0,
                                  child: SizedBox(
                                    width: 28,
                                    height: 24,
                                    child: IconButton(
                                      key: const ValueKey(
                                        'playhead-keyframe-control',
                                      ),
                                      tooltip: translateUiText('Keyframe at ${_formatFrame(_safePlayhead)}'),
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints:
                                          const BoxConstraints.tightFor(
                                        width: 28,
                                        height: 24,
                                      ),
                                      onPressed: _selectedClipId == null
                                          ? null
                                          : _addSelectedTransformKeyframe,
                                      icon: Icon(
                                        Icons.diamond_rounded,
                                        size: 15,
                                        color: _selectedClipId != null &&
                                                _findClip(_selectedTrackId, _selectedClipId) != null &&
                                                _hasTransformKeyframeAtPlayhead(
                                                  _findClip(_selectedTrackId, _selectedClipId)!,
                                                )
                                            ? const Color(0xFFFFD166)
                                            : _accent,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            key: const ValueKey('timeline-ruler-row'),
                            height: 25,
                            child: Row(
                              children: [
                                SizedBox(
                                  width: gutterWidth,
                                  child: Text(
                                    'TIME',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: NotificationListener<
                                      ScrollNotification>(
                                    onNotification: _handleTimelineScroll,
                                    child: SingleChildScrollView(
                                      key: const ValueKey('timeline-ruler-scroll'),
                                      controller: _rulerScrollController,
                                      scrollDirection: Axis.horizontal,
                                      child: SizedBox(
                                        width: contentWidth,
                                        height: 25,
                                        child: Stack(
                                          children: [
                                            Positioned.fill(
                                              child: Align(
                                                alignment:
                                                    Alignment.bottomCenter,
                                                child: Container(
                                                  height: 0.5,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                            if (frameTickStep > 0)
                                              for (var i = 0;
                                                  i <= frameTickCount;
                                                  i++)
                                                Positioned(
                                                  left: (centerOffset +
                                                          (i *
                                                                  frameTickStep /
                                                                  _durationFrames *
                                                                  scaleWidth))
                                                      .clamp(
                                                    0.0,
                                                    contentWidth - 1,
                                                  ).toDouble(),
                                                  bottom: 0,
                                                  child: Container(
                                                    key: ValueKey(
                                                      'timeline-frame-tick-${i * frameTickStep}',
                                                    ),
                                                    width: 0.5,
                                                    height: (i *
                                                                    frameTickStep) %
                                                                _fps ==
                                                            0
                                                        ? 12
                                                        : (i * frameTickStep) %
                                                                    5 ==
                                                                0
                                                            ? 8
                                                            : 4,
                                                    color: Colors.white,
                                                  ),
                                                )
                                            else
                                              for (var i = 0;
                                                  i <= minorCount;
                                                  i++)
                                                Positioned(
                                                  left: (centerOffset +
                                                          (i * minorStep /
                                                              _durationSeconds *
                                                              scaleWidth))
                                                      .clamp(
                                                    0.0,
                                                    contentWidth - 1,
                                                  ).toDouble(),
                                                  bottom: 0,
                                                  child: Container(
                                                    width: 0.5,
                                                    height: i % 5 == 0 ? 10 : 5,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                            for (var i = 0;
                                                i <= majorCount;
                                                i++)
                                              Positioned(
                                                left: (centerOffset +
                                                        (i * majorStep /
                                                            _durationSeconds *
                                                            scaleWidth))
                                                    .clamp(
                                                  0.0,
                                                  contentWidth - 42,
                                                ).toDouble(),
                                                top: 0,
                                                child: SizedBox(
                                                  width: 42,
                                                  child: Text(
                                                    '${(i * majorStep).toStringAsFixed(majorStep < 1 ? 2 : 0)}s',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 9,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: _buildTimelineTrackList(
                              contentWidth,
                              scaleWidth,
                              centerOffset,
                            ),
                          ),
                          const Row(children: [
                            Expanded(child: Text(
                              'Swipe to scroll • Long-press clip to move • Drag edges to trim',
                              style: TextStyle(fontSize: 9, color: Colors.white38),
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                            )),
                            SizedBox(width: 6),
                            Text('FREE MOVE', style: TextStyle(color: Colors.white54, fontSize: 9, fontWeight: FontWeight.w800)),
                          ]),
                        ],
                      ),
                      Positioned(
                        left: gutterWidth + centerOffset - 0.25,
                        top: 24,
                        bottom: 23,
                        child: IgnorePointer(
                          child: Container(
                            key: const ValueKey('timeline-center-playhead'),
                            width: 0.5,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _trackRow(
    TimelineTrack track,
    int index,
    double contentWidth,
    double scaleWidth,
    double centerOffset,
  ) {
    final category = _timelineCategoryForTrack(track);
    final isPrimaryVideo = _isPrimaryVideoTrack(track);
    final rowHeight = isPrimaryVideo ? 47.0 : 33.0;
    final clipVerticalInset = isPrimaryVideo ? 5.0 : 3.0;
    final trackSelected = track.id == _selectedTrackId;
    final controller = _trackScrollController(track.id);
    return SizedBox(
      height: rowHeight,
      child: Row(
        children: [
          SizedBox(
            width: _timelineGutter,
            child: _trackHeadersVisible
                ? InkWell(
                    key: ValueKey('timeline-track-header-${track.id}'),
                    onTap: () => _focusTimelineCategory(
                      category,
                      trackId: track.id,
                    ),
                    child: Container(
                      padding: const EdgeInsets.only(left: 2, right: 4),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: trackSelected
                            ? Colors.white10
                            : Colors.transparent,
                        border: const Border(
                          bottom: BorderSide(color: Colors.white10),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _timelineCategoryIcon(category),
                            size: isPrimaryVideo ? 13 : 12,
                            color: trackSelected ? _accent : Colors.white54,
                          ),
                          SizedBox(height: isPrimaryVideo ? 2 : 1),
                          Text(
                            (isPrimaryVideo ? translateUiText('MAIN VIDEO') : track.name).toUpperCase(),
                            translate: false,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: isPrimaryVideo ? 6.5 : 7,
                              fontWeight: FontWeight.w800,
                              color: trackSelected ? _accent : Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: Stack(
              children: [
                NotificationListener<ScrollNotification>(
                  onNotification: _handleTimelineScroll,
                  child: SingleChildScrollView(
                    key: ValueKey('timeline-track-scroll-${track.id}'),
                    controller: controller,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: contentWidth,
                      height: rowHeight,
                      child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          key: ValueKey('timeline-empty-lane-${track.id}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _focusTimelineCategory(
                              category,
                              trackId: track.id,
                            ),
                            child: Container(
                              decoration: const BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(color: Colors.white10),
                                ),
                              ),
                            ),
                          ),
                      ),
                      ...track.clips.map((clip) {
                        final isSelected = _selectedClipIds.contains(clip.id) ||
                            (clip.id == _selectedClipId && track.id == _selectedTrackId);
                        final left = centerOffset +
                            clip.startFrame / _durationFrames * scaleWidth;
                        final clipWidth = math.max(
                          26.0,
                          clip.durationFrames /
                              _durationFrames *
                              scaleWidth,
                        ).toDouble();
                        return Positioned(
                          left: left,
                          top: clipVerticalInset,
                          bottom: clipVerticalInset,
                          width: clipWidth,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  key: GlobalObjectKey('timeline-clip-gesture-${clip.id}'),
                                  onTap: () => _selectClip(track.id, clip.id),
                                  onLongPressStart: (_) {
                                    // Begin the drag before rebuilding the
                                    // selected clip. Keep the overview lane
                                    // order stable until the gesture ends.
                                    _beginClipDrag(
                                      trackId: track.id,
                                      clipId: clip.id,
                                    );
                                    setState(() {
                                      _selectedTrackId = track.id;
                                      _selectedClipId = clip.id;
                                      if (!_multiSelectMode) {
                                        _selectedClipIds..clear()..add(clip.id);
                                      }
                                      _activeTool = 'Transform';
                                    });
                                  },
                                  onLongPressEnd: (_) =>
                                      _finishClipDragAndFocus(),
                                  onLongPressCancel: _finishClipDragAndFocus,
                                  child: Container(
                                    key: ValueKey('timeline-clip-${clip.id}'),
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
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
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (track.kind == TrackKind.video &&
                                            clip.assetId != null &&
                                            _project.assets
                                                    .where((asset) =>
                                                        asset.id ==
                                                        clip.assetId)
                                                    .firstOrNull
                                                    ?.thumbnailUri !=
                                                null)
                                          ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(5),
                                            child: Image.file(
                                              File(
                                                _project.assets
                                                    .firstWhere((asset) =>
                                                        asset.id ==
                                                        clip.assetId)
                                                    .thumbnailUri!,
                                              ),
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  const ColoredBox(
                                                color: Color(0xFF26384C),
                                              ),
                                            ),
                                          ),
                                        Container(
                                          alignment: Alignment.centerLeft,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          color: Colors.black.withValues(
                                            alpha: 0.24,
                                          ),
                                          child: Text(
                                            clip.text?.isNotEmpty == true
                                                ? clip.text!
                                                : track.name,
                                            translate: false,
                                            maxLines: 1,
                                            overflow: TextOverflow.clip,
                                            style: const TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w700,
                                              shadows: [
                                                Shadow(
                                                  color: Colors.black87,
                                                  blurRadius: 3,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (isSelected) ...[
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: 14,
                                  child: GestureDetector(
                                    key: const ValueKey('clip-trim-start-handle'),
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) =>
                                        _beginClipDrag(),
                                    onHorizontalDragUpdate: (details) =>
                                        _trimClipStartDuringDrag(
                                      track.id,
                                      clip.id,
                                      details.delta.dx,
                                      scaleWidth,
                                    ),
                                    onHorizontalDragEnd: (_) =>
                                        _finishClipDrag(),
                                    child: Center(
                                      child: Container(
                                        width: 3,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(3),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: 14,
                                  child: GestureDetector(
                                    key: const ValueKey('clip-trim-end-handle'),
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) =>
                                        _beginClipDrag(),
                                    onHorizontalDragUpdate: (details) =>
                                        _trimClipEndDuringDrag(
                                      track.id,
                                      clip.id,
                                      details.delta.dx,
                                      scaleWidth,
                                    ),
                                    onHorizontalDragEnd: (_) =>
                                        _finishClipDrag(),
                                    child: Center(
                                      child: Container(
                                        width: 3,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(3),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                      ...track.transitions.map((transition) {
                        final fromClip = track.clips
                            .where((clip) => clip.id == transition.fromClipId)
                            .firstOrNull;
                        if (fromClip == null) {
                          return const SizedBox.shrink();
                        }
                        final cutX = centerOffset +
                            fromClip.endFrame /
                                _durationFrames *
                                scaleWidth;
                        return Positioned(
                          left: cutX - 11,
                          top: rowHeight / 2 - 11,
                          width: 22,
                          height: 22,
                          child: Tooltip(
                            message: translateUiText('${transition.preset} transition'),
                            child: Container(
                              key: ValueKey(
                                'timeline-transition-${transition.id}',
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE9E6FF),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFF9B8BFF),
                                  width: 1.2,
                                ),
                              ),
                              child: const Icon(
                                Icons.compare_arrows_rounded,
                                color: Color(0xFF5B4BC2),
                                size: 15,
                              ),
                            ),
                          ),
                        );
                      }),
                      ],
                    ),
                  ),
                ),
                ),

              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showTransitionPanel() {
    final trackId = _primaryVideoTrackId;
    final track = _findTrack(trackId);
    if (track == null) {
      _showMessage('Import a main video clip before adding transitions.');
      return;
    }
    final clips = [...track.clips]
      ..sort((a, b) => a.startFrame.compareTo(b.startFrame));
    final selectedIndex =
        clips.indexWhere((clip) => clip.id == _selectedClipId);
    TimelineClip? from;
    TimelineClip? to;
    if (selectedIndex >= 0 && selectedIndex + 1 < clips.length) {
      final current = clips[selectedIndex];
      final next = clips[selectedIndex + 1];
      if (current.endFrame == next.startFrame) {
        from = current;
        to = next;
      }
    }
    if (from == null &&
        selectedIndex > 0 &&
        clips[selectedIndex - 1].endFrame == clips[selectedIndex].startFrame) {
      from = clips[selectedIndex - 1];
      to = clips[selectedIndex];
    }
    if (from == null || to == null) {
      _showMessage(
        'Place two main-video clips back-to-back, then select one to add a transition.',
      );
      return;
    }
    final transitionFrom = from;
    final transitionTo = to;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'VIDEO TRANSITIONS',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Transitions are stored independently from clip animations.',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
              const SizedBox(height: 12),
              for (final preset in const [
                'Dissolve',
                'Fade through black',
                'Wipe',
              ])
                ListTile(
                  leading: const Icon(Icons.compare_arrows_rounded),
                  title: Text(preset),
                  subtitle: const Text('Between adjacent main-video clips'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final duration = math.min(
                      15,
                      math.min(transitionFrom.durationFrames, transitionTo.durationFrames),
                    );
                    final next = TimelineEditing.addTransition(
                      _project,
                      trackId: track.id,
                      transition: TimelineTransition(
                        id: 'transition_' +
                            DateTime.now().microsecondsSinceEpoch.toString(),
                        fromClipId: transitionFrom.id,
                        toClipId: transitionTo.id,
                        durationFrames: math.max(1, duration),
                        preset: preset,
                      ),
                    );
                    if (next.encode() == _project.encode()) {
                      _showMessage('A transition already exists at this cut.');
                    } else {
                      _applyEdit(next);
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSpeedPanel(String mode) {
    const presets = ['0.25×', '0.5×', '1×', '1.5×', '2×'];
    const modes = ['Speed', 'Slow Motion', 'Speed Curve'];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (_) {
        var selectedMode = mode;
        var selectedPreset = '1×';
        return StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SPEED CONTROLS', style: const TextStyle(
                    fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                  const SizedBox(height: 8),
                  const Text(
                    'This is a UI preview. Retiming and rendered speed processing are not yet connected to the project engine.',
                    style: TextStyle(color: Colors.white54, fontSize: 11)),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 7,
                    children: modes.map((item) => ChoiceChip(
                      label: Text(item),
                      selected: selectedMode == item,
                      onSelected: (_) => setSheetState(() => selectedMode = item),
                    )).toList(),
                  ),
                  if (selectedMode != 'Speed Curve') ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      children: presets.map((preset) => ChoiceChip(
                        label: Text(preset),
                        selected: selectedPreset == preset,
                        onSelected: (_) => setSheetState(() => selectedPreset = preset),
                      )).toList(),
                    ),
                  ] else ...[
                    const SizedBox(height: 16),
                    Container(
                      height: 76,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .04),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      alignment: Alignment.center,
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.show_chart_rounded, color: _accent),
                          SizedBox(width: 8),
                          Text('Curve editor preview'),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showPresetPicker({required bool filters}) {
    final trackId = _selectedTrackId;
    final clipId = _selectedClipId;
    final track = _findTrack(trackId);
    final clip = _findClip(trackId, clipId);
    if (trackId == null || clipId == null || track == null || clip == null ||
        track.kind == TrackKind.audio) {
      _showMessage('Pilih klip visual terlebih dahulu.');
      return;
    }
    final items = filters
        ? const <(String, String, String)>[
            ('mono', 'Mono', 'Grayscale treatment'),
            ('warm', 'Warm', 'Warm colour temperature'),
            ('cool', 'Cool', 'Cool colour temperature'),
            ('contrast', 'Contrast', 'Higher contrast'),
          ]
        : const <(String, String, String)>[
            ('blur', 'Soft blur', 'Gentle gaussian blur'),
            ('brightness', 'Brightness', 'Lift or lower exposure'),
            ('opacity', 'Fade', 'Reduce visual opacity'),
          ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1D1C26),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(filters ? 'FILTER PRESETS' : 'EFFECT PRESETS',
                style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2)),
              const SizedBox(height: 6),
              const Text('Select a preset to apply it to this clip or adjustment layer.',
                style: TextStyle(color: Colors.white54, fontSize: 11)),
              const SizedBox(height: 14),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.48,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final item in items)
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        _applyEdit(TimelineEditing.updateClipEffectGraph(
                          _project, trackId: trackId, clipId: clipId,
                          effectGraph: _effectGraphFor(item.$1, .35),
                        ));
                        Navigator.pop(sheetContext);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF282633),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: EditorPresetThumbnail(
                              style: filters ? PresetThumbnailStyle.filter : PresetThumbnailStyle.effect,
                              presetId: item.$1,
                            )),
                            const SizedBox(height: 5),
                            Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            Text(item.$3, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white54, fontSize: 9)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }


  Widget _toolBar() {
    final selectedTrack = _findTrack(_selectedTrackId);
    final selectedClip = _findClip(_selectedTrackId, _selectedClipId);
    final category = selectedClip != null && selectedTrack != null
        ? _timelineCategoryForTrack(selectedTrack)
        : _focusedTimelineCategory;

    if (category == null) {
      const categories = <(String, String, IconData)>[
        ('edit', 'Edit', Icons.content_cut_rounded),
        ('audio', 'Audio', Icons.music_note_rounded),
        ('text', 'Text', Icons.title_rounded),
        ('shape', 'Shape', Icons.category_outlined),
        ('effects', 'Effects', Icons.auto_awesome_rounded),
        ('overlay', 'Overlay', Icons.layers_outlined),
        ('captions', 'Captions', Icons.subtitles_rounded),
        ('filter', 'Filter', Icons.tune_rounded),
      ];
      return Container(
        key: const ValueKey('contextual-toolbar'),
        height: 64,
        decoration: const BoxDecoration(
          color: _panel,
          border: Border(top: BorderSide(color: Colors.white10)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: categories.map((item) {
              return InkWell(
                key: ValueKey('editor-category-${item.$1}'),
                onTap: () => _focusTimelineCategory(item.$1),
                child: SizedBox(
                  width: 76,
                  height: 64,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(item.$3, size: 21, color: Colors.white70),
                      const SizedBox(height: 4),
                      Text(
                        item.$2,
                        style: const TextStyle(
                          fontSize: 9,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      );
    }

    final tools = selectedClip == null
        ? _categoryEntryTools(category)
        : _categoryClipTools(category);
    if (selectedClip == null && selectedTrack != null) {
      tools.addAll([
        ('Rename track', Icons.edit_outlined),
        ('Delete Track', Icons.delete_outline_rounded),
      ]);
    }

    return Container(
      key: const ValueKey('contextual-toolbar'),
      height: 64,
      decoration: const BoxDecoration(
        color: _panel,
        border: Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            height: 64,
            child: IconButton(
              key: const ValueKey('contextual-toolbar-back'),
              tooltip: translateUiText('Back to all timeline categories'),
              onPressed: _showAllTimelineTracks,
              icon: const Icon(Icons.keyboard_double_arrow_left_rounded),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: tools.map((tool) {
                  final selected = _activeTool == tool.$1;
                  return Tooltip(
                    message: translateUiText(
                      tool.$1 == 'Split'
                          ? 'Split clip'
                          : tool.$1 == 'Delete'
                              ? 'Delete clip'
                              : tool.$1 == 'Delete Track'
                                  ? 'Delete selected track and its clips'
                                  : tool.$1,
                    ),
                    child: InkWell(
                      key: ValueKey(
                        'editor-tool-' + tool.$1.toLowerCase(),
                      ),
                      onTap: () => _runCategoryTool(tool.$1),
                      child: SizedBox(
                        width: 72,
                        height: 64,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              tool.$2,
                              size: 19,
                              color: selected ? _accent : Colors.white54,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tool.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9,
                                color: selected ? Colors.white : Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<(String, IconData)> _categoryEntryTools(String category) {
    return switch (category) {
      'edit' => [('Import video', Icons.video_library_outlined)],
      'overlay' => [('Add overlay', Icons.add_photo_alternate_outlined)],
      'audio' => [('Add audio', Icons.audio_file_rounded)],
      'text' => [('Add text', Icons.add_rounded)],
      'shape' => [('Add shape', Icons.category_outlined)],
      'effects' => [('Add effect', Icons.auto_awesome_rounded)],
      'captions' => [('Add caption', Icons.subtitles_rounded)],
      'filter' => [('Add filter', Icons.tune_rounded)],
      _ => [],
    };
  }

  List<(String, IconData)> _categoryClipTools(String category) {
    final common = <(String, IconData)>[
      ('Split', Icons.content_cut_rounded),
      ('Duplicate', Icons.content_copy_rounded),
      ('Delete', Icons.delete_outline_rounded),
    ];
    return switch (category) {
      'edit' => [...common, ('Transitions', Icons.compare_arrows_rounded),
        ('Clip settings', Icons.tune_rounded), ('Speed preview', Icons.speed_rounded)],
      'overlay' => [...common, ('Transform', Icons.transform_rounded),
        ('Layer order', Icons.layers_outlined), ('Effect presets', Icons.auto_awesome_rounded),
        ('Filter presets', Icons.color_lens_outlined)],
      'audio' => [('Split', Icons.content_cut_rounded),
        ('Mute / unmute', Icons.volume_up_rounded),
        ('Delete', Icons.delete_outline_rounded)],
      'text' => [...common, ('Edit text', Icons.edit_rounded),
        ('Text style', Icons.text_fields_rounded),
        ('Effect presets', Icons.auto_awesome_rounded), ('Filter presets', Icons.color_lens_outlined)],
      'shape' => [...common, ('Transform', Icons.transform_rounded),
        ('Shape style', Icons.category_outlined),
        ('Effect presets', Icons.auto_awesome_rounded), ('Filter presets', Icons.color_lens_outlined),
        ('Layer order', Icons.layers_outlined)],
      'effects' => [...common, ('Effect presets', Icons.auto_awesome_rounded)],
      'captions' => [...common, ('Edit caption', Icons.edit_rounded),
        ('Caption style', Icons.text_fields_rounded)],
      'filter' => [('Filter presets', Icons.color_lens_outlined),
        ('Split', Icons.content_cut_rounded), ('Duplicate', Icons.content_copy_rounded),
        ('Delete', Icons.delete_outline_rounded)],
      _ => [],
    };
  }

  void _runCategoryTool(String tool) {
    setState(() => _activeTool = tool);
    switch (tool) {
      case 'Import video':
        _showMediaLibrary(placementCategory: 'edit');
        break;
      case 'Add overlay':
        _showMediaLibrary(placementCategory: 'overlay');
        break;
      case 'Add audio':
        _showMediaLibrary(placementCategory: 'audio');
        break;
      case 'Add text':
        _addGeneratedClip(
          kind: TrackKind.text,
          category: 'text',
          laneName: 'Text',
          text: 'Teks baru',
        );
        _editSelectedText();
        break;
      case 'Add caption':
        _addGeneratedClip(
          kind: TrackKind.text,
          category: 'captions',
          laneName: 'Caption',
          text: 'Takarir baru',
        );
        _editSelectedText();
        break;
      case 'Add shape':
        _addGeneratedClip(kind: TrackKind.shape, category: 'shape', laneName: 'Shape');
        break;
      case 'Add effect':
        _addGeneratedClip(kind: TrackKind.adjustment, category: 'effects', laneName: 'Effect');
        break;
      case 'Add filter':
        _addGeneratedClip(
          kind: TrackKind.adjustment,
          category: 'filter',
          laneName: 'Filter',
        );
        break;
      case 'Split':
        if (_selectedClipId != null) _splitSelectedClip();
        break;
      case 'Delete':
        if (_selectedClipId != null) _deleteSelectedClip();
        break;
      case 'Delete Track':
        if (_selectedTrackId != null) _deleteSelectedTrack();
        break;
      case 'Rename track':
        if (_selectedTrackId != null) _renameSelectedTrack(_selectedTrackId!);
        break;
      case 'Clip settings':
      case 'Text style':
      case 'Caption style':
      case 'Shape style':
        _showInspector();
        break;
      case 'Effect presets':
        _showPresetPicker(filters: false);
        break;
      case 'Filter presets':
        _showPresetPicker(filters: true);
        break;
      case 'Edit text':
      case 'Edit caption':
        _editSelectedText();
        break;
      case 'Duplicate':
        _duplicateSelectedClips();
        break;
      case 'Transform':
        _activateTransformHandle();
        break;
      case 'Mute / unmute':
        final selected = _findTrack(_selectedTrackId);
        if (selected != null) {
          _applyEdit(TimelineEditing.setTrackMuted(
            _project, trackId: selected.id, muted: !selected.muted));
        }
        break;
      case 'Transitions':
        _showTransitionPanel();
        break;
      case 'Speed preview':
        _showSpeedPanel('Speed');
        break;
      case 'Layer order':
        _showLayerPanel();
        break;
      default:
        _showMessage('$tool is not available yet.');
    }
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


class _PreviewGuidePainter extends CustomPainter {
  const _PreviewGuidePainter({
    required this.showGrid,
    required this.showCenter,
    required this.showSafeArea,
    this.snapX = false,
    this.snapY = false,
  });

  final bool showGrid;
  final bool showCenter;
  final bool showSafeArea;
  final bool snapX;
  final bool snapY;

  @override
  void paint(Canvas canvas, Size size) {
    final guidePaint = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    if (showGrid) {
      for (final fraction in <double>[1 / 3, 2 / 3]) {
        final dx = size.width * fraction;
        final dy = size.height * fraction;
        canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), guidePaint);
        canvas.drawLine(Offset(0, dy), Offset(size.width, dy), guidePaint);
      }
    }

    if (showCenter) {
      final centerPaint = Paint()
        ..color = const Color(0x99B9AEFF)
        ..strokeWidth = 1;
      canvas.drawLine(
        Offset(size.width / 2, 0),
        Offset(size.width / 2, size.height),
        centerPaint,
      );
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        centerPaint,
      );
    }

    if (snapX || snapY) {
      final snapPaint = Paint()
        ..color = const Color(0xFFE8FCFF)
        ..strokeWidth = 0.8;
      final center = Offset(size.width / 2, size.height / 2);
      if (snapX) {
        canvas.drawLine(
          Offset(center.dx, 0),
          Offset(center.dx, size.height),
          snapPaint,
        );
      }
      if (snapY) {
        canvas.drawLine(
          Offset(0, center.dy),
          Offset(size.width, center.dy),
          snapPaint,
        );
      }
      if (snapX && snapY) {
        final markerPaint = Paint()
          ..color = const Color(0xFFE8FCFF)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(center, 4, markerPaint);
        markerPaint
          ..color = const Color(0xFF202124)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
        canvas.drawCircle(center, 6, markerPaint);
      }
    }

    if (showSafeArea) {
      final safeRect = Rect.fromLTWH(
        size.width * 0.1,
        size.height * 0.1,
        size.width * 0.8,
        size.height * 0.8,
      );
      canvas.drawRect(safeRect, guidePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewGuidePainter oldDelegate) {
    return showGrid != oldDelegate.showGrid ||
        showCenter != oldDelegate.showCenter ||
        showSafeArea != oldDelegate.showSafeArea ||
        snapX != oldDelegate.snapX ||
        snapY != oldDelegate.snapY;
  }
}
