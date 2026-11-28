import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/projects/data/project_repository.dart';
import 'package:trimr/features/timeline/domain/timeline_state.dart';
import 'package:trimr/features/timeline/domain/video_clip.dart';

void main() {
  late Directory directory;
  late ProjectRepository repository;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('trimr_projects_test_');
    repository = ProjectRepository(directory);
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  TimelineState timeline(String path) => TimelineState(clips: [
        VideoClip(
          id: 'clip',
          filePath: path,
          timelineStart: const Duration(seconds: 2),
          duration: const Duration(seconds: 3),
          layerIndex: 1,
        )
      ], playheadPosition: const Duration(seconds: 4));

  test('round trip retains timeline and reports missing media', () async {
    final path = '${directory.path}/missing.mp4';
    final state = timeline(path);
    await repository.save(id: 'draft_1', name: ' Draft ', state: state);
    final project = await repository.load('draft_1');
    expect(project.name, 'Draft');
    expect(project.state.toJson(), state.toJson());
    expect(project.missingFiles, [path]);
    expect((await repository.list()).single.id, 'draft_1');
  });

  test('validation failures preserve saved project and queue continues',
      () async {
    await repository.save(
        id: 'draft', name: 'Original', state: TimelineState());
    await expectLater(
        repository.save(id: '../escape', name: 'x', state: TimelineState()),
        throwsArgumentError);
    await expectLater(
        repository.save(id: 'draft', name: ' ', state: TimelineState()),
        throwsArgumentError);
    await expectLater(
        repository.save(id: 'draft', name: 'x' * 101, state: TimelineState()),
        throwsArgumentError);
    expect((await repository.load('draft')).name, 'Original');
    await expectLater(repository.delete('../escape'), throwsArgumentError);
  });

  test('concurrent writes commit in call order', () async {
    await Future.wait(List.generate(
        10,
        (index) => repository.save(
              id: 'draft',
              name: 'Draft $index',
              state: TimelineState(),
            )));
    expect((await repository.load('draft')).name, 'Draft 9');
  });

  test('recovers interrupted replacement and corrupted primary', () async {
    await repository.save(
        id: 'draft', name: 'Original', state: TimelineState());
    await repository.save(id: 'draft', name: 'Latest', state: TimelineState());
    final primary = File('${directory.path}/draft.json');
    final candidate = await primary.readAsString();
    await primary.delete();
    await File('${directory.path}/draft.json.tmp').writeAsString(candidate);
    expect((await repository.load('draft')).name, 'Latest');
    await File('${directory.path}/draft.json.tmp').delete();
    await primary.writeAsString('{broken');
    expect((await repository.load('draft')).name, 'Original');
  });

  test('rejects unsupported schema without hiding other projects', () async {
    await repository.save(id: 'good', name: 'Good', state: TimelineState());
    final data =
        jsonDecode(await File('${directory.path}/good.json').readAsString())
            as Map<String, dynamic>;
    data['version'] = 99;
    data['id'] = 'future';
    await File('${directory.path}/future.json').writeAsString(jsonEncode(data));
    await expectLater(repository.load('future'), throwsFormatException);
    expect((await repository.list()).map((project) => project.id), ['good']);
  });

  test('delete removes metadata and recovery files but preserves media',
      () async {
    final media = File('${directory.path}/original.mp4');
    await media.writeAsBytes([1, 2, 3]);
    await repository.save(
        id: 'draft', name: 'Draft', state: timeline(media.path));
    await repository.save(
        id: 'draft', name: 'Draft 2', state: timeline(media.path));
    expect((await repository.load('draft')).missingFiles, isEmpty);
    await repository.delete('draft');
    await repository.delete('draft');
    expect(await repository.list(), isEmpty);
    expect(await media.exists(), isTrue);
    expect(await File('${directory.path}/draft.json.bak').exists(), isFalse);
  });
}
