import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/home/presentation/home_page.dart';
import 'package:trimr/features/editor/presentation/keyframe_editor_sheet.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/projects/data/project_repository.dart';

void main() {
  testWidgets('home starts a video and returns to refresh saved projects',
      (tester) async {
    var loads = 0;
    tester.view.physicalSize = const Size(360, 744);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: HomePage(loadProjects: () async {
      loads++;
      return [];
    })));
    await tester.pumpAndSettle();
    expect(find.text('New video'), findsOneWidget);
    expect(find.text('Export'), findsNothing);
    expect(find.text('A fresh timeline awaits'), findsOneWidget);
    await tester.tap(find.text('New video'));
    await tester.pumpAndSettle();
    expect(find.text('Import a video to begin'), findsOneWidget);
    await tester.tap(find.byTooltip('Home'));
    await tester.pumpAndSettle();
    expect(find.text('New video'), findsOneWidget);
    expect(loads, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved project opens with its name and portrait format',
      (tester) async {
    final project = SavedProject(
        id: 'saved',
        name: 'Weekend story',
        state: TimelineState(canvasWidth: 9, canvasHeight: 16));
    await tester.pumpWidget(
        MaterialApp(home: HomePage(loadProjects: () async => [project])));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -450));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekend story'));
    await tester.pumpAndSettle();
    expect(find.text('Weekend story'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'motion panel has guided empty state and exact source key removal',
      (tester) async {
    var clip = VideoClip(
        id: 'a',
        filePath: 'a.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 3),
        sourceStart: const Duration(seconds: 1),
        speed: 2,
        layerIndex: 0);
    String? action;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    child: const Text('Motion'),
                    onPressed: () async {
                      action = await showKeyframeEditor(
                          context, clip, const Duration(milliseconds: 500), 30);
                    })))));
    await tester.tap(find.text('Motion'));
    await tester.pumpAndSettle();
    expect(find.text('Make it move'), findsOneWidget);
    expect(find.text('Add your first key'), findsOneWidget);
    await tester.tap(find.text('Add keyframe here'));
    await tester.pumpAndSettle();
    expect(action, 'add');
    clip = clip.keyframeAt(const Duration(milliseconds: 500), VisualStyle());
    await tester.tap(find.text('Motion'));
    await tester.pumpAndSettle();
    expect(find.text('◆  On a key'), findsOneWidget);
    expect(find.text('0:00.50'), findsNWidgets(2));
    await tester.tap(find.text('Remove this keyframe'));
    await tester.pumpAndSettle();
    expect(action, 'remove:2000000');
    expect(tester.takeException(), isNull);
  });
}
