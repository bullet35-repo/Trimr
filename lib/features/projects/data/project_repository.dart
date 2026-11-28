import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../timeline/domain/timeline_state.dart';

class ProjectSummary {
  const ProjectSummary(
      {required this.id, required this.name, required this.updatedAt});

  final String id;
  final String name;
  final DateTime updatedAt;
}

class SavedProject {
  SavedProject(
      {required this.id,
      required this.name,
      required this.state,
      List<String> missingFiles = const []})
      : missingFiles = List.unmodifiable(missingFiles);

  final String id;
  final String name;
  final TimelineState state;
  final List<String> missingFiles;
}

/// Stores timeline metadata only; imported media remains at its original path.
/// Keep one repository instance per directory to serialize editor operations.
class ProjectRepository {
  ProjectRepository(this.root);

  final Directory root;
  Future<void> _pending = Future.value();
  static final _validId = RegExp(r'^[A-Za-z0-9_-]+$');

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  void _checkId(String id) {
    if (!_validId.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Invalid project id');
    }
  }

  String _checkName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 100) {
      throw ArgumentError.value(name, 'name', 'Use 1–100 characters');
    }
    return trimmed;
  }

  File _file(String id, [String suffix = '']) =>
      File('${root.path}${Platform.pathSeparator}$id.json$suffix');

  Future<Map<String, dynamic>> _read(String id) async {
    Object? failure;
    // A valid primary is committed. Temporary/backup files recover interrupted writes.
    for (final suffix in ['', '.tmp', '.bak']) {
      final file = _file(id, suffix);
      if (!await file.exists()) continue;
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is! Map<String, dynamic> ||
            data['version'] is! int ||
            data['version'] != 1 ||
            data['id'] != id ||
            data['name'] is! String ||
            data['updatedAt'] is! String ||
            data['timeline'] is! Map<String, dynamic>) {
          throw const FormatException('Invalid or unsupported project schema');
        }
        _checkName(data['name'] as String);
        DateTime.parse(data['updatedAt'] as String);
        TimelineState.fromJson(data['timeline'] as Map<String, dynamic>);
        return data;
      } catch (error) {
        failure = error;
      }
    }
    if (failure != null) {
      throw FormatException('Cannot read project $id: $failure');
    }
    throw FileSystemException('Project does not exist', _file(id).path);
  }

  Future<void> save(
          {required String id,
          required String name,
          required TimelineState state}) =>
      _serial(() async {
        _checkId(id);
        final checkedName = _checkName(name);
        // Serialize before touching the previous draft.
        final encoded = jsonEncode({
          'version': 1,
          'id': id,
          'name': checkedName,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
          'timeline': state.toJson(),
        });
        await root.create(recursive: true);
        final primary = _file(id);
        final temporary = _file(id, '.tmp');
        final backup = _file(id, '.bak');
        await temporary.writeAsString(encoded, flush: true);
        if (await primary.exists()) {
          if (await backup.exists()) await backup.delete();
          await primary.rename(backup.path);
        }
        // If rename fails, backup and the flushed candidate remain recoverable.
        await temporary.rename(primary.path);
        // Retain the last committed snapshot for recovery from corruption.
      });

  Future<SavedProject> load(String id) => _serial(() async {
        _checkId(id);
        final data = await _read(id);
        final timeline = data['timeline'] as Map<String, dynamic>;
        final paths = <String>{};
        void collect(Object? value) {
          if (value is Map) {
            for (final entry in value.entries) {
              if (entry.key == 'filePath' && entry.value is String) {
                paths.add(entry.value as String);
              }
              collect(entry.value);
            }
          } else if (value is List) {
            for (final item in value) {
              collect(item);
            }
          }
        }

        collect(timeline);
        final missing = <String>[];
        for (final path in paths) {
          if (!await File(path).exists()) missing.add(path);
        }
        return SavedProject(
            id: id,
            name: data['name'] as String,
            state: TimelineState.fromJson(timeline),
            missingFiles: missing);
      });

  Future<List<ProjectSummary>> list() => _serial(() async {
        if (!await root.exists()) return [];
        final ids = <String>{};
        await for (final entry in root.list()) {
          if (entry is! File) continue;
          final name = entry.uri.pathSegments.last;
          final match = RegExp(r'^([A-Za-z0-9_-]+)\.json(?:\.tmp|\.bak)?$')
              .firstMatch(name);
          if (match != null) ids.add(match.group(1)!);
        }
        final results = <ProjectSummary>[];
        for (final id in ids) {
          try {
            final data = await _read(id);
            results.add(ProjectSummary(
                id: id,
                name: data['name'] as String,
                updatedAt: DateTime.parse(data['updatedAt'] as String)));
          } on FormatException {
            // One damaged project must not hide the remaining library.
          }
        }
        results.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return results;
      });

  Future<void> delete(String id) => _serial(() async {
        _checkId(id);
        for (final suffix in ['', '.tmp', '.bak']) {
          final file = _file(id, suffix);
          if (await file.exists()) await file.delete();
        }
      });
}
