import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'data/project_repository.dart';
import 'domain/project_model.dart';

void main() {
  runApp(const FlutterFrameApp());
}

class FlutterFrameApp extends StatelessWidget {
  const FlutterFrameApp({super.key});


  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Frame',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101116),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9B35F5),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}


class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.repository});
  final ProjectStore? repository;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ProjectStore? _repository;
  List<EditorProject> _projects = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final store = widget.repository ??
          ProjectRepository(
            directory: Directory(
              (await getApplicationDocumentsDirectory()).path +
                  '/flutter_frame/projects',
            ),
          );
      final projects = await _readProjects(store);
      if (!mounted) return;
      setState(() {
        _repository = store;
        _projects = projects;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<List<EditorProject>> _readProjects(ProjectStore store) async {
    final ids = await store.listProjectIds();
    final projects = <EditorProject>[];
    for (final id in ids) {
      try {
        final project = await store.load(id);
        if (project != null) projects.add(project);
      } catch (_) {
        // A damaged draft should not hide every other saved project.
      }
    }
    return projects.reversed.toList();
  }

  Future<void> _refreshProjects() async {
    final store = _repository;
    if (store == null) return;
    try {
      final projects = await _readProjects(store);
      if (!mounted) return;
      setState(() {
        _projects = projects;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _createProject() async {
    final store = _repository;
    if (store == null) return;
    var draftName = 'Untitled composition';
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create a project'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Project name',
            hintText: 'Give your next idea a name',
          ),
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
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          repository: store,
          initialProjectName: name.trim(),
          autoSaveNewProject: true,
        ),
      ),
    );
    await _refreshProjects();
  }

  Future<void> _openProject(EditorProject project) async {
    final store = _repository;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          repository: store,
          initialProject: project,
        ),
      ),
    );
    await _refreshProjects();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF09090F),
      body: SafeArea(
        child: RefreshIndicator(
          color: const Color(0xFFB34BFF),
          onRefresh: _refreshProjects,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.asset(
                      'assets/app_icon.png',
                      width: 54,
                      height: 54,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'FLUTTER FRAME',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.5,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'YOUR CREATIVE STUDIO',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 9,
                            letterSpacing: 1.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white10),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      size: 19,
                      color: Color(0xFFC58AFF),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Container(
                height: 274,
                padding: const EdgeInsets.all(23),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF7624C7),
                      Color(0xFF44127F),
                      Color(0xFF1D1239),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF8A29D7).withValues(alpha: 0.22),
                      blurRadius: 34,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: -28,
                      top: -42,
                      child: Container(
                        width: 174,
                        height: 174,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                            width: 24,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 16,
                      bottom: 26,
                      child: Icon(
                        Icons.play_circle_outline_rounded,
                        size: 88,
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Text(
                            'MAKE EVERY FRAME COUNT',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Bring your\\nideas to life.',
                          style: TextStyle(
                            fontSize: 34,
                            height: 1.02,
                            letterSpacing: -1.3,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const Spacer(),
                        SizedBox(
                          height: 48,
                          child: FilledButton.icon(
                            onPressed: _repository == null
                                ? null
                                : _createProject,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF38105E),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            icon: const Icon(Icons.add_rounded, size: 20),
                            label: const Text(
                              'Create New Project',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'YOUR WORKSPACE',
                          style: TextStyle(
                            color: Color(0xFFC58AFF),
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.8,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Recent projects',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _projects.length.toString() + ' PROJECTS',
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFFB34BFF),
                    ),
                  ),
                )
              else if (_error != null)
                _homeNotice(
                  icon: Icons.cloud_off_outlined,
                  title: 'Projects unavailable',
                  subtitle: _error!,
                )
              else if (_projects.isEmpty)
                _homeNotice(
                  icon: Icons.movie_creation_outlined,
                  title: 'Your next edit starts here',
                  subtitle:
                      'Create a project and it will appear here automatically.',
                )
              else
                ..._projects.take(8).map(_projectCard),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(17),
                decoration: BoxDecoration(
                  color: const Color(0xFF15141D),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white10),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.bolt_rounded,
                      color: Color(0xFFC58AFF),
                      size: 23,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Made for motion.',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'A fresh space for every idea.',
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: Colors.white38,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _homeNotice({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 25),
      decoration: BoxDecoration(
        color: const Color(0xFF14131B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Icon(icon, size: 34, color: const Color(0xFFB981F2)),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _projectCard(EditorProject project) {
    final durationSeconds =
        project.durationFrames ~/ project.frameRateNumerator;
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Material(
        color: const Color(0xFF15141D),
        borderRadius: BorderRadius.circular(19),
        child: InkWell(
          borderRadius: BorderRadius.circular(19),
          onTap: () => _openProject(project),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 76,
                  height: 70,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF6C2CB5),
                        Color(0xFF25203D),
                        Color(0xFF101018),
                      ],
                    ),
                  ),
                  child: const Icon(
                    Icons.movie_filter_outlined,
                    color: Colors.white70,
                    size: 29,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        project.width.toString() +
                            ' × ' +
                            project.height.toString() +
                            '  •  ' +
                            durationSeconds.toString() +
                            ' sec',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'OPEN PROJECT',
                        style: TextStyle(
                          color: Color(0xFFC58AFF),
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white38,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    this.repository,
    this.initialProject,
    this.initialProjectName,
    this.autoSaveNewProject = false,
  });

  /// Optional repository injection keeps project lifecycle testable.
  final ProjectStore? repository;
  final EditorProject? initialProject;
  final String? initialProjectName;
  final bool autoSaveNewProject;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  double _duration = 15.0;
  bool _storageReady = false;
  bool _storageBusy = false;
  late ProjectStore _repository;
  String _projectId = '';
  String _projectName = 'Untitled composition';
  double _playhead = 2.4;
  bool _playing = false;
  int _selectedLayer = 0;
  String _activeTool = 'Transform';

  final List<_EditorLayer> _layers = [
    _EditorLayer(name: 'Text • Title', type: 'TEXT', start: 0, length: 5.5),
    _EditorLayer(name: 'Shape • Accent', type: 'SHAPE', start: 1.2, length: 7.0),
    _EditorLayer(name: 'Footage', type: 'VIDEO', start: 0, length: 15),
    _EditorLayer(name: 'Background', type: 'COLOR', start: 0, length: 15),
  ];

  @override
  void initState() {
    super.initState();
    _initializeStorage();
  }

  Future<void> _initializeStorage() async {
    try {
      if (widget.repository != null) {
        _repository = widget.repository!;
      } else {
        final documents = await getApplicationDocumentsDirectory();
        _repository = ProjectRepository(
          directory: Directory(documents.path + '/flutter_frame/projects'),
        );
      }
      if (widget.initialProject != null) {
        _applyProject(widget.initialProject!);
      } else {
        _projectId = 'project_' + DateTime.now().microsecondsSinceEpoch.toString();
        if (widget.initialProjectName != null) {
          _projectName = widget.initialProjectName!;
        }
      }
      if (mounted) setState(() => _storageReady = true);
      if (widget.autoSaveNewProject && widget.initialProject == null) {
        await _saveProject();
      }
    } catch (error) {
      _showMessage('Penyimpanan belum siap: ' + error.toString());
    }
  }

  EditorProject _createProjectModel() {
    const fps = 30;
    final totalFrames = (_duration * fps).round();
    final tracks = <TimelineTrack>[];
    for (var i = 0; i < _layers.length; i++) {
      final layer = _layers[i];
      final kind = switch (layer.type) {
        'VIDEO' => TrackKind.video,
        'AUDIO' => TrackKind.audio,
        'IMAGE' => TrackKind.image,
        'TEXT' => TrackKind.text,
        'SHAPE' => TrackKind.shape,
        _ => TrackKind.adjustment,
      };
      final start = (layer.start * fps).round().clamp(0, totalFrames - 1).toInt();
      final length = (layer.length * fps).round().clamp(1, totalFrames - start).toInt();
      tracks.add(TimelineTrack(
        id: _projectId + '_track_' + i.toString(),
        name: layer.name,
        kind: kind,
        clips: [TimelineClip(
          id: _projectId + '_clip_' + i.toString(),
          startFrame: start,
          durationFrames: length,
        )],
      ));
    }
    return EditorProject(
      id: _projectId,
      name: _projectName,
      width: 1920,
      height: 1080,
      frameRateNumerator: fps,
      durationFrames: totalFrames,
      tracks: tracks,
    );
  }

  void _applyProject(EditorProject project) {
    _projectId = project.id;
    _projectName = project.name;
    _duration = project.durationFrames /
        project.frameRateNumerator * project.frameRateDenominator;
    _layers
      ..clear()
      ..addAll(project.tracks.map((track) {
        final clip = track.clips.isEmpty ? null : track.clips.first;
        return _EditorLayer(
          name: track.name,
          type: track.kind.name.toUpperCase(),
          start: (clip?.startFrame ?? 0) /
              project.frameRateNumerator * project.frameRateDenominator,
          length: (clip?.durationFrames ?? project.durationFrames) /
              project.frameRateNumerator * project.frameRateDenominator,
        );
      }));
    _playhead = 0;
    _selectedLayer = 0;
  }

  Future<void> _saveProject() async {
    if (!_storageReady || _storageBusy) return;
    setState(() => _storageBusy = true);
    try {
      await _repository.save(_createProjectModel());
      _showMessage('Project tersimpan: ' + _projectName);
    } catch (error) {
      _showMessage('Gagal menyimpan project: ' + error.toString());
    } finally {
      if (mounted) setState(() => _storageBusy = false);
    }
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
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, draftName.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await _saveProject();
    setState(() {
      _projectId = 'project_' + DateTime.now().microsecondsSinceEpoch.toString();
      _projectName = name;
      _duration = 15;
      _playhead = 0;
      _selectedLayer = 0;
      _layers
        ..clear()
        ..addAll([
          _EditorLayer(name: 'Text • Title', type: 'TEXT', start: 0, length: 5.5),
          _EditorLayer(name: 'Shape • Accent', type: 'SHAPE', start: 1.2, length: 7.0),
          _EditorLayer(name: 'Footage', type: 'VIDEO', start: 0, length: 15),
          _EditorLayer(name: 'Background', type: 'COLOR', start: 0, length: 15),
        ]);
    });
    await _saveProject();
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
                    children: projects.reversed.map((project) => ListTile(
                      title: Text(project.name),
                      subtitle: Text(project.width.toString() + ' × ' +
                          project.height.toString() + ' • ' +
                          (project.durationFrames ~/ project.frameRateNumerator).toString() + 's'),
                      onTap: () => Navigator.pop(context, project),
                    )).toList(),
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ],
        ),
      );
      if (selected == null) return;
      setState(() => _applyProject(selected));
      _showMessage('Project dibuka: ' + selected.name);
    } catch (error) {
      _showMessage('Gagal membuka project: ' + error.toString());
    } finally {
      if (mounted) setState(() => _storageBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('FLUTTER FRAME', style: TextStyle(fontSize: 13, letterSpacing: 1.8, fontWeight: FontWeight.w800)),
            Text(_projectName, style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Open project', onPressed: (!_storageReady || _storageBusy) ? null : _openProject, icon: const Icon(Icons.folder_open_outlined)),
          IconButton(tooltip: 'Save project', onPressed: (!_storageReady || _storageBusy) ? null : _saveProject, icon: const Icon(Icons.save_outlined)),
          IconButton(tooltip: 'New project', onPressed: (!_storageReady || _storageBusy) ? null : _newProject, icon: const Icon(Icons.add_box_outlined)),
          IconButton(tooltip: 'Undo', onPressed: () {}, icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Redo', onPressed: () {}, icon: const Icon(Icons.redo)),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonal(onPressed: () => _showMessage('Export pipeline belum dipasang.'), child: const Text('Export')),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(flex: 5, child: _preview()),
            _transport(),
            Expanded(flex: 4, child: _timeline()),
            _toolBar(),
          ],
        ),
      ),
    );
  }

  Widget _preview() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF08090D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Center(
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF24233B), Color(0xFF101116), Color(0xFF32234A)],
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              children: [
                const Positioned(
                  left: 18,
                  bottom: 20,
                  child: Text('YOUR NEXT\nFRAME STARTS HERE',
                    style: TextStyle(fontSize: 20, height: 1.05, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(6)),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: Text('PREVIEW • 16:9', style: TextStyle(fontSize: 9, letterSpacing: 1.1)),
                    ),
                  ),
                ),
                const Positioned(right: 18, bottom: 18, child: Icon(Icons.movie_creation_outlined, size: 28, color: Colors.white38)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _transport() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Text(_formatTime(_playhead), style: const TextStyle(fontFeatures: [] , fontSize: 12, fontWeight: FontWeight.w700)),
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _playhead = 0),
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          IconButton.filled(
            onPressed: () => setState(() => _playing = !_playing),
            icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _playhead = _duration),
            icon: const Icon(Icons.skip_next_rounded),
          ),
          const Spacer(),
          Text(_formatTime(_duration), style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ),
    );
  }

  Widget _timeline() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF181A22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Text('TIMELINE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _showMessage('Penambahan layer akan masuk pada tahap model project.'),
                icon: const Icon(Icons.add, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _playhead = 0),
                icon: const Icon(Icons.my_location, size: 16),
              ),
            ],
          ),
          SizedBox(
            height: 22,
            child: Row(
              children: List.generate(6, (i) => Expanded(
                child: Text('${i * 3}s', style: const TextStyle(fontSize: 9, color: Colors.white38)),
              )),
            ),
          ),
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: 82,
                  child: Column(
                    children: _layers.asMap().entries.map((entry) {
                      final i = entry.key;
                      final layer = entry.value;
                      return Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _selectedLayer = i),
                          child: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.only(left: 4),
                            decoration: BoxDecoration(
                              color: _selectedLayer == i ? Colors.white10 : Colors.transparent,
                              border: const Border(bottom: BorderSide(color: Colors.white10)),
                            ),
                            child: Text(layer.type, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800,
                              color: _selectedLayer == i ? const Color(0xFFB9AEFF) : Colors.white54)),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (details) => setState(() => _playhead = (details.localPosition.dx / width * _duration).clamp(0, _duration)),
                        onHorizontalDragUpdate: (details) => setState(() => _playhead = (_playhead + details.delta.dx / width * _duration).clamp(0, _duration)),
                        child: Stack(
                          children: [
                            Column(
                              children: _layers.asMap().entries.map((entry) {
                                final i = entry.key;
                                final layer = entry.value;
                                return Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white10))),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: layer.length / _duration,
                                        child: FractionalTranslation(
                                          translation: Offset(layer.start / layer.length, 0),
                                          child: Container(
                                            margin: const EdgeInsets.symmetric(vertical: 5),
                                            decoration: BoxDecoration(
                                              color: _layerColor(i).withValues(alpha: _selectedLayer == i ? 0.95 : 0.55),
                                              borderRadius: BorderRadius.circular(5),
                                              border: _selectedLayer == i ? Border.all(color: Colors.white70) : null,
                                            ),
                                            alignment: Alignment.centerLeft,
                                            padding: const EdgeInsets.symmetric(horizontal: 6),
                                            child: Text(layer.name, maxLines: 1, overflow: TextOverflow.clip,
                                              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600)),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            Positioned(
                              left: (width * (_playhead / _duration)).clamp(0, width - 1),
                              top: 0,
                              bottom: 0,
                              child: Container(width: 2, color: const Color(0xFFFF6F91)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolBar() {
    const tools = [
      ('Transform', Icons.open_with),
      ('Effects', Icons.auto_awesome),
      ('Keyframes', Icons.diamond_outlined),
      ('Text', Icons.title),
      ('Layers', Icons.layers_outlined),
    ];
    return Container(
      height: 72,
      decoration: const BoxDecoration(color: Color(0xFF181A22), border: Border(top: BorderSide(color: Colors.white10))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: tools.map((tool) {
          final selected = _activeTool == tool.$1;
          return InkWell(
            onTap: () => setState(() => _activeTool = tool.$1),
            child: SizedBox(
              width: 66,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(tool.$2, size: 20, color: selected ? const Color(0xFFB9AEFF) : Colors.white54),
                  const SizedBox(height: 5),
                  Text(tool.$1, style: TextStyle(fontSize: 9, color: selected ? Colors.white : Colors.white54)),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Color _layerColor(int index) {
    const colors = [Color(0xFF8B7CFF), Color(0xFF4FB7B0), Color(0xFF4D83C7), Color(0xFF777B88)];
    return colors[index % colors.length];
  }

  String _formatTime(double seconds) {
    final whole = seconds.floor();
    final frames = ((seconds - whole) * 30).floor();
    return '${(whole ~/ 60).toString().padLeft(2, '0')}:${(whole % 60).toString().padLeft(2, '0')}:${frames.toString().padLeft(2, '0')}';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _EditorLayer {
  const _EditorLayer({required this.name, required this.type, required this.start, required this.length});

  final String name;
  final String type;
  final double start;
  final double length;
}
