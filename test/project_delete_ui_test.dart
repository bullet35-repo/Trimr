import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/home/presentation/home_page.dart';
import 'package:trimr/features/projects/data/project_repository.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

class MemoryProjectRepository extends ProjectRepository {
  MemoryProjectRepository(this.projects)
      : super(Directory('unused-test-directory'));
  final Map<String, SavedProject> projects;
  final deleted = <String>[];
  @override
  Future<List<ProjectSummary>> list() async => [
        for (final p in projects.values)
          ProjectSummary(id: p.id, name: p.name, updatedAt: DateTime(2026))
      ];
  @override
  Future<SavedProject> load(String id) async => projects[id]!;
  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    projects.remove(id);
  }
}

void main() {
  testWidgets(
      'long press requires confirmation and deletes only the selected draft',
      (tester) async {
    final state = TimelineState();
    final repository = MemoryProjectRepository({
      'remove':
          SavedProject(id: 'remove', name: 'Remove this draft', state: state),
      'keep': SavedProject(id: 'keep', name: 'Keep this draft', state: state),
    });
    await tester
        .pumpWidget(MaterialApp(home: HomePage(repository: repository)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -450));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Remove this draft'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.deleted, isEmpty);
    expect(find.text('Remove this draft'), findsOneWidget);
    await tester.longPress(find.text('Remove this draft'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(repository.deleted, ['remove']);
    expect(find.text('Remove this draft'), findsNothing);
    expect(find.text('Keep this draft'), findsOneWidget);
    expect(repository.projects['keep']!.state, same(state));
    expect(tester.takeException(), isNull);
  });
}
