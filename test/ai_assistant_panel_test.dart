import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/assistant/data/ai_planner_service.dart';
import 'package:trimr/features/assistant/domain/ai_edit_plan.dart';
import 'package:trimr/features/assistant/presentation/ai_assistant_controller.dart';
import 'package:trimr/features/assistant/presentation/ai_assistant_panel.dart';
import 'package:trimr/features/editor/presentation/editor_page.dart';
import 'package:trimr/features/projects/data/project_repository.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

class _PanelPlanner implements AiPlanner {
  final contexts = <AiEditorContext>[];
  final providers = <String>[];
  @override
  void cancel() {}
  @override
  Future<AiEditPlan> propose(
      {required AiBackendConnection connection,
      required String prompt,
      required AiEditorContext context,
      required List<Map<String, String>> history}) async {
    contexts.add(context);
    providers.add(connection.provider);
    return AiEditPlan(message: 'Review a 500 ms video fade in.', edits: [
      {'op': 'fades', 'clipId': 'image', 'videoInMs': 500}
    ]);
  }
}

void main() {
  testWidgets('proposal and export cancellation fit a narrow panel',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final context = AiEditorContext(
        projectId: 'p',
        revision: 0,
        busy: true,
        canUndo: true,
        state: TimelineState(clips: [
          VideoClip(
              id: 'image',
              filePath: File('assets/branding/logo.png').absolute.path,
              timelineStart: Duration.zero,
              duration: const Duration(seconds: 5),
              layerIndex: 0,
              isImage: true,
              hasAudio: false)
        ]));
    var cancelled = false;
    var job = <String, dynamic>{'status': 'running', 'progress': .4};
    late AiAssistantController c;
    c = AiAssistantController(
        planner: _PanelPlanner(),
        readContext: () => context,
        apply: (_, __) {},
        undo: () {},
        readExport: () => job,
        cancelExport: () async {
          cancelled = true;
          job = {'status': 'cancelled'};
          c.refresh();
        });
    c.pending = AiEditPlan(
        message: 'Review',
        edits: [
          {'op': 'fades', 'clipId': 'image', 'videoInMs': 500}
        ],
        export: true);
    c.pendingContext = context;
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AiAssistantPanel(controller: c))));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel export'));
    await tester.pumpAndSettle();
    expect(cancelled, true);
    expect(find.text('Export · cancelled'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
      'AI panel reviews before Apply, supports Claude and undoes approved edits',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final planner = _PanelPlanner();
    final project = SavedProject(
        id: 'panel_test',
        name: 'Panel project',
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
        home: EditorPage(initialProject: project, aiPlanner: planner)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI editor'));
    await tester.pumpAndSettle();
    expect(find.text('Connect your backend to start · Whole timeline · 0.00 s'),
        findsOneWidget);
    await tester.tap(find.text('Connect AI backend'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(fields.at(1), 'x' * 40);
    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save connection'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    Future<void> send() async {
      await tester.enterText(
          find.widgetWithText(TextField, 'Describe your edit…'), 'Fade in');
      await tester.tap(find.byTooltip('Send edit prompt'));
      await tester.pumpAndSettle();
    }

    await send();
    expect(planner.providers.single, 'claude');
    expect(
        planner.contexts.single.state.clips.single.style.fadeIn, Duration.zero);
    expect(find.text('Apply changes'), findsOneWidget);
    await tester.ensureVisible(find.text('Cancel changes'));
    await tester.tap(find.text('Cancel changes'));
    await tester.pumpAndSettle();
    await send();
    expect(
        planner.contexts.last.state.clips.single.style.fadeIn, Duration.zero);
    await tester.ensureVisible(find.text('Apply changes'));
    await tester.tap(find.text('Apply changes'));
    await tester.pumpAndSettle();
    await send();
    expect(planner.contexts.last.state.clips.single.style.fadeIn,
        const Duration(milliseconds: 500));
    await tester.ensureVisible(find.text('Cancel changes'));
    await tester.tap(find.text('Cancel changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo last edit'));
    await tester.pumpAndSettle();
    await send();
    expect(
        planner.contexts.last.state.clips.single.style.fadeIn, Duration.zero);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
