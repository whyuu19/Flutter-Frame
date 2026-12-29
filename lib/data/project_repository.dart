import 'dart:io';

import '../domain/project_model.dart';

/// Storage contract used by the editor and replaceable in tests.
abstract interface class ProjectStore {
  Future<void> save(EditorProject project);
  Future<EditorProject?> load(String projectId);
  Future<List<String>> listProjectIds();
  Future<bool> delete(String projectId);
}

/// Stores each project as a versioned JSON document in an app-owned directory.
class ProjectRepository implements ProjectStore {
  ProjectRepository({required this.directory});
  final Directory directory;

  @override
  Future<void> save(EditorProject project) async {
    final errors = project.validate();
    if (errors.isNotEmpty) {
      throw ArgumentError.value(errors, 'project', 'Project is invalid');
    }
    _validateProjectId(project.id);
    await directory.create(recursive: true);
    final destination = _projectFile(project.id);
    final temporary = await _createTemporaryFile(project.id);
    try {
      await temporary.writeAsString(project.encode(), flush: true);
      // Same-directory rename prevents readers seeing a partially written file.
      await temporary.rename(destination.path);
    } catch (_) {
      if (await temporary.exists()) await temporary.delete();
      rethrow;
    }
  }

  /// Returns null when the project does not exist.
  @override
  Future<EditorProject?> load(String projectId) async {
    _validateProjectId(projectId);
    final file = _projectFile(projectId);
    if (!await file.exists()) return null;
    final project = EditorProject.decode(await file.readAsString());
    if (project.id != projectId) {
      throw const FormatException('Stored project ID does not match its file.');
    }
    final errors = project.validate();
    if (errors.isNotEmpty) {
      throw FormatException('Stored project is invalid: ' + errors.join(' '));
    }
    return project;
  }

  @override
  Future<List<String>> listProjectIds() async {
    if (!await directory.exists()) return const [];
    final ids = <String>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith('.ffproj')) {
        final name = entity.uri.pathSegments.last;
        final id = name.substring(0, name.length - '.ffproj'.length);
        try {
          _validateProjectId(id);
          ids.add(id);
        } on ArgumentError {
          // Ignore unrelated files.
        }
      }
    }
    ids.sort();
    return ids;
  }

  @override
  Future<bool> delete(String projectId) async {
    _validateProjectId(projectId);
    final file = _projectFile(projectId);
    if (!await file.exists()) return false;
    await file.delete();
    return true;
  }

  File _projectFile(String id) =>
      File(directory.path + Platform.pathSeparator + id + '.ffproj');

  Future<File> _createTemporaryFile(String id) async {
    for (var attempt = 0; attempt < 10; attempt++) {
      final suffix = DateTime.now().microsecondsSinceEpoch.toString() +
          '.' + attempt.toString();
      final file = File(directory.path + Platform.pathSeparator +
          '.' + id + '.' + suffix + '.tmp');
      try {
        await file.create(exclusive: true);
        return file;
      } on FileSystemException {
        // Retry with a different name if a concurrent save claimed this one.
      }
    }
    throw FileSystemException('Could not allocate a temporary project file.');
  }

  void _validateProjectId(String id) {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError.value(id, 'projectId', 'Invalid project ID.');
    }
  }
}
