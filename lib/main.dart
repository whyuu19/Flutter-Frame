import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/indonesian_text.dart';
import 'package:path_provider/path_provider.dart';

import 'data/project_repository.dart';
import 'domain/project_model.dart';
import 'editor/editor_screen.dart';
import 'widgets/project_setup_dialog.dart';

export 'editor/editor_screen.dart';

void main() {
  runApp(const FlutterFrameApp());
}

class FlutterFrameApp extends StatelessWidget {
  const FlutterFrameApp({super.key});


  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Frame',
      locale: const Locale('id'),
      supportedLocales: const [Locale('id'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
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
  String _searchQuery = '';

  List<EditorProject> get _visibleProjects {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return _projects;
    return _projects.where((project) =>
      project.name.toLowerCase().contains(query) ||
      (project.width.toString() + 'x' + project.height.toString()).contains(query)
    ).toList();
  }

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
    final setup = await showProjectSetupDialog(
      context: context,
      title: 'Create a project',
    );
    if (setup == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          repository: store,
          initialProjectName: setup.name,
          initialProjectSettings: setup,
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
    final totalTracks = _projects.fold<int>(0, (sum, project) => sum + project.tracks.length);
    final totalClips = _projects.fold<int>(
      0,
      (sum, project) => sum + project.tracks.fold<int>(
        0, (trackSum, track) => trackSum + track.clips.length,
      ),
    );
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
                          'Ready to get started?',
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
              Row(
                children: [
                  Expanded(child: _workspaceMetric('PROJECTS', _projects.length.toString(), Icons.folder_copy_outlined)),
                  const SizedBox(width: 8),
                  Expanded(child: _workspaceMetric('TRACKS', totalTracks.toString(), Icons.view_timeline_outlined)),
                  const SizedBox(width: 8),
                  Expanded(child: _workspaceMetric('CLIPS', totalClips.toString(), Icons.movie_filter_outlined)),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('home-project-search-field'),
                onChanged: (value) => setState(() => _searchQuery = value),
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: InputDecoration(
                  hintText: translateUiText('Search project name or canvas size'),
                  hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                  prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFC58AFF)),
                  filled: true,
                  fillColor: const Color(0xFF15141D),
                  contentPadding: const EdgeInsets.symmetric(vertical: 0),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide.none,
                  ),
                ),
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
              else if (_visibleProjects.isEmpty)
                _homeNotice(
                  icon: Icons.search_off_rounded,
                  title: 'No matching projects',
                  subtitle: 'Try another name or canvas size.',
                )
              else
                ..._visibleProjects.take(12).map(_projectCard),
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

  Widget _workspaceMetric(String label, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF15141D),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: const Color(0xFFC58AFF)),
          const SizedBox(height: 8),
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 1)),
        ],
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
        project.durationFrames * project.frameRateDenominator /
        project.frameRateNumerator;
    final clipCount = project.tracks.fold<int>(
      0, (sum, track) => sum + track.clips.length,
    );
    final fps = project.frameRateNumerator / project.frameRateDenominator;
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
                        translate: false,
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
                            durationSeconds.toStringAsFixed(0) +
                            ' sec  •  ' +
                            fps.toStringAsFixed(2) +
                            ' fps  •  ' +
                            project.tracks.length.toString() +
                            ' tracks  •  ' +
                            clipCount.toString() +
                            ' clips',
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

