import 'dart:convert';
import 'dart:io';
import '../../timeline/domain/timeline_state.dart';

/// Conservatively retain references in all drafts, recovery files and history.
class MediaCleanupService {
  const MediaCleanupService(this.media, this.projects);
  final Directory media, projects;

  Future<List<File>> candidates(Iterable<TimelineState> snapshots) async {
    final referenced = <String>{};
    String normalize(String path) {
      final normalized = File(path).absolute.uri.normalizePath().toString();
      return Platform.isWindows ? normalized.toLowerCase() : normalized;
    }

    for (final state in snapshots) {
      referenced.addAll(state.clips.map((c) => normalize(c.filePath)));
    }
    if (await projects.exists()) {
      await for (final entry in projects.list(followLinks: false)) {
        if (entry is! File ||
            !RegExp(r'\.json(?:\.bak|\.tmp)?$').hasMatch(entry.path)) {
          continue;
        }
        // Abort cleanup on unreadable metadata: it might reference retained media.
        final json =
            jsonDecode(await entry.readAsString()) as Map<String, dynamic>;
        final state = TimelineState.fromJson(
            Map<String, dynamic>.from(json['timeline'] as Map));
        referenced.addAll(state.clips.map((c) => normalize(c.filePath)));
      }
    }
    if (!await media.exists()) return [];
    final root = await media.resolveSymbolicLinks();
    final result = <File>[];
    await for (final entry in media.list(followLinks: false)) {
      if (entry is! File || referenced.contains(normalize(entry.path))) {
        continue;
      }
      final resolved = await entry.resolveSymbolicLinks();
      if (!resolved.startsWith('$root${Platform.pathSeparator}')) continue;
      result.add(entry);
    }
    return result;
  }

  Future<int> clean(
      Iterable<TimelineState> snapshots, Set<String> approved) async {
    var removed = 0;
    // Re-read references immediately before removing only reviewed files.
    for (final file in await candidates(snapshots)) {
      if (approved.contains(file.path)) {
        await file.delete();
        removed++;
      }
    }
    return removed;
  }
}
