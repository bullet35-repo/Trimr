import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/presentation/editor_page.dart';
import 'package:trimr/features/projects/data/project_repository.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  testWidgets(
      'opt-in AI connection edits the real editor and Undo restores one batch',
      (tester) async {
    final project = SavedProject(
        id: 'ai_test',
        name: 'AI test project',
        state: TimelineState(clips: [
          VideoClip(
              id: 'image',
              filePath: File('assets/branding/logo.png').absolute.path,
              isImage: true,
              hasAudio: false,
              timelineStart: Duration.zero,
              duration: const Duration(seconds: 5),
              layerIndex: 0),
        ]));
    await tester.pumpWidget(MaterialApp(
        home: EditorPage(initialProject: project, automationPort: 0)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editor options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect AI (MCP)'));
    await tester.pumpAndSettle();
    expect(find.text('Connection is off'), findsOneWidget);
    await tester.runAsync(() async {
      tester
          .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Enable local connection'))
          .onPressed!();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Disconnect AI'), findsOneWidget);
    final texts = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((t) => t.data ?? '')
        .toList();
    final token =
        texts.firstWhere((s) => RegExp(r'^[A-Za-z0-9_-]{43}=$').hasMatch(s));
    final command = texts.firstWhere((s) => s.startsWith('adb forward'));
    final port = int.parse(RegExp(r'tcp:(\d+)').firstMatch(command)!.group(1)!);
    Future<Map<String, dynamic>> call(
        String tool, Map<String, dynamic> args) async {
      final result = await tester
          .runAsync(() => HttpOverrides.runWithHttpOverrides(() async {
                final client = HttpClient();
                try {
                  final request = await client
                      .postUrl(Uri.parse('http://127.0.0.1:$port/command'));
                  request.headers.set('Authorization', 'Bearer $token');
                  request.write(jsonEncode({'tool': tool, 'arguments': args}));
                  final response = await request.close();
                  return jsonDecode(await utf8.decoder.bind(response).join())
                      as Map<String, dynamic>;
                } finally {
                  client.close(force: true);
                }
              }, _RealHttpOverrides()));
      await tester.pump();
      return result!;
    }

    final before = await call('trimr_get_project', {});
    expect(before['revision'], 0);
    final applied = await call('trimr_apply_edits', {
      'projectId': 'ai_test',
      'expectedRevision': 0,
      'edits': [
        {
          'op': 'split',
          'clipId': 'image',
          'atMs': 2000,
          'newClipId': 'part_two'
        },
        {'op': 'fades', 'clipId': 'part_two', 'videoInMs': 500},
      ]
    });
    expect((applied['clips'] as List).length, 2);
    expect(applied['canUndo'], true);
    final stale = await call('trimr_apply_edits', {
      'projectId': 'ai_test',
      'expectedRevision': 0,
      'edits': [
        {'op': 'delete', 'clipId': 'image'}
      ]
    });
    expect(stale['error'], contains('revision changed'));
    final undone = await call('trimr_undo',
        {'projectId': 'ai_test', 'expectedRevision': applied['revision']});
    expect((undone['clips'] as List).length, 1);
    expect(undone['canRedo'], true);
    await tester.tap(find.text('Disconnect AI'));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('Connection is off'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
