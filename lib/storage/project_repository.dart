import 'dart:convert';
import 'dart:io';

import '../models/project_models.dart';

/// SQLite index DDL matching the TRD (SQLite index + JSON project files).
const String kProjectIndexSchemaSql = '''
CREATE TABLE IF NOT EXISTS projects (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  file_path TEXT NOT NULL,
  duration_ms INTEGER NOT NULL DEFAULT 0,
  track_count INTEGER NOT NULL DEFAULT 4,
  schema_version INTEGER NOT NULL DEFAULT 1,
  dirty_autosave INTEGER NOT NULL DEFAULT 0,
  created_ms INTEGER NOT NULL,
  modified_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_projects_modified ON projects(modified_ms DESC);
''';

/// Lightweight offline repository storing each project as an atomic JSON file
/// plus an index manifest (`index.json`) and app settings (`settings.json`).
class ProjectRepository {
  ProjectRepository({Directory? rootDir}) : _rootDir = rootDir ?? _defaultRoot();

  final Directory _rootDir;

  static Directory _defaultRoot() {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return Directory('$home/.soundslice');
    }
    return Directory('${Directory.systemTemp.path}/soundslice');
  }

  Directory get rootDir => _rootDir;
  Directory get projectsDir => Directory('${_rootDir.path}/projects');
  Directory get audioDir => Directory('${_rootDir.path}/audio');
  Directory get exportsDir => Directory('${_rootDir.path}/exports');
  File get settingsFile => File('${_rootDir.path}/settings.json');
  File get indexFile => File('${_rootDir.path}/index.json');

  Future<void> ensureInitialized() async {
    for (final d in [_rootDir, projectsDir, audioDir, exportsDir]) {
      if (!await d.exists()) {
        await d.create(recursive: true);
      }
    }
  }

  String projectPath(String projectId) => '${projectsDir.path}/$projectId.json';

  Future<void> _writeAtomic(File target, String contents) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(contents, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  Future<List<Project>> loadAllProjects() async {
    await ensureInitialized();
    final entries = await projectsDir.list().toList();
    final projects = <Project>[];
    for (final entity in entries) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final raw = await entity.readAsString();
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        projects.add(Project.fromJson(decoded));
      } catch (_) {
        // Leave corrupted file untouched rather than crashing project list.
      }
    }
    projects.sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));
    return projects;
  }

  Future<void> saveProject(Project project) async {
    await ensureInitialized();
    final target = File(projectPath(project.id));
    await _writeAtomic(target, jsonEncode(project.toJson()));
    await _refreshIndex();
  }

  Future<void> deleteProject(String projectId) async {
    await ensureInitialized();
    final target = File(projectPath(projectId));
    if (await target.exists()) {
      await target.delete();
    }
    await _refreshIndex();
  }

  Future<void> _refreshIndex() async {
    final projects = await loadAllProjects();
    final indexPayload = {
      'schemaVersion': kSchemaVersion,
      'sqlSchema': kProjectIndexSchemaSql,
      'projects': projects
          .map((p) => {
                'id': p.id,
                'name': p.name,
                'durationMs': p.totalDurationMs,
                'trackCount': p.tracks.length,
                'dirtyAutosave': p.dirtyAutosave,
                'modifiedMs': p.modifiedMs,
              })
          .toList(),
    };
    await _writeAtomic(indexFile, jsonEncode(indexPayload));
  }

  Future<AppSettings> loadSettings() async {
    await ensureInitialized();
    if (!await settingsFile.exists()) return AppSettings();
    try {
      final raw = await settingsFile.readAsString();
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    await ensureInitialized();
    await _writeAtomic(settingsFile, jsonEncode(settings.toJson()));
  }

  Future<int> computeStorageBytes() async {
    await ensureInitialized();
    var total = 0;
    await for (final entity in _rootDir.list(recursive: true)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }

  Future<int> clearPeakCaches() async {
    await ensureInitialized();
    var freed = 0;
    await for (final entity in audioDir.list(recursive: true)) {
      if (entity is File && entity.path.endsWith('.peaks')) {
        freed += await entity.length();
        await entity.delete();
      }
    }
    return freed;
  }
}
