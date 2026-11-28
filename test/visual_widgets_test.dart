import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/presentation/composition_preview.dart';
import 'package:trimr/features/editor/presentation/visual_tools_sheet.dart';
import 'package:trimr/features/editor/presentation/project_settings_sheet.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

void main() {
  testWidgets('project settings select portrait output and frame rate together',
      (tester) async {
    ProjectSettings? result;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      result = await showProjectSettings(
                          context, const ProjectSettings(16, 9, 720, 30, null));
                    },
                    child: const Text('Settings'))))));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('9:16'));
    await tester.tap(find.text('60 fps'));
    await tester.tap(find.text('12 Mbps'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(result!.width, 9);
    expect(result!.height, 16);
    expect(result!.fps, 60);
    expect(result!.bitrate, 12);
  });
  testWidgets(
      'rapid canvas updates commit once and cancellation discards draft',
      (tester) async {
    final clip = VideoClip(
        id: 'rapid',
        filePath: 'video.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 3),
        layerIndex: 1,
        style: VisualStyle(x: .1, y: .1, width: .4, height: .4));
    var commits = 0;
    var starts = 0;
    var ends = 0;
    VisualStyle? result;
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
      width: 400,
      height: 225,
      child: CompositionPreview(
          state: TimelineState(clips: [clip]),
          visuals: const {},
          selectedId: clip.id,
          onSelect: (_) {},
          onEditStart: () => starts++,
          onEditEnd: () => ends++,
          onTransform: (_, style) {
            commits++;
            result = style;
          }),
    ))));
    final gesture = await tester
        .startGesture(tester.getCenter(find.byIcon(Icons.movie_outlined)));
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    // Several input events arrive before the next frame.
    await gesture.moveBy(const Offset(10, 0));
    await gesture.moveBy(const Offset(10, 0));
    await gesture.moveBy(const Offset(10, 0));
    expect(commits, 0);
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(commits, 1);
    expect(result!.x, closeTo(.225, .00001));
    expect(starts, 1);
    expect(ends, 1);

    final resize = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('resize_rapid'))));
    await resize.moveBy(const Offset(20, 0));
    await tester.pump();
    await resize.moveBy(const Offset(30, 20));
    await tester.pump();
    await resize.cancel();
    await tester.pump();
    expect(commits, 1);
    expect(ends, 2);
  });

  testWidgets('PiP moves and resizes within canvas bounds', (tester) async {
    var clip = VideoClip(
        id: 'pip',
        filePath: 'video.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 3),
        layerIndex: 1,
        style: VisualStyle(x: .1, y: .1, width: .4, height: .4));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
                child: SizedBox(
      width: 400,
      height: 225,
      child: StatefulBuilder(
          builder: (context, update) => CompositionPreview(
                state: TimelineState(clips: [clip]),
                visuals: const {},
                selectedId: 'pip',
                onSelect: (_) {},
                onEditStart: () {},
                onEditEnd: () {},
                onTransform: (id, style) =>
                    update(() => clip = clip.copyWith(style: style)),
              )),
    )))));
    await tester.dragFrom(tester.getCenter(find.byIcon(Icons.movie_outlined)),
        const Offset(40, 20));
    await tester.pump();
    expect(clip.style.x, greaterThan(.1));
    expect(clip.style.y, greaterThan(.1));
    final before = clip.style.width;
    await tester.timedDrag(find.byKey(const ValueKey('resize_pip')),
        const Offset(40, 20), const Duration(milliseconds: 400));
    await tester.pump();
    expect(clip.style.width, greaterThan(before));
    expect(clip.style.x + clip.style.width, lessThanOrEqualTo(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('effect sheet applies preset and PiP bounds', (tester) async {
    VisualStyle? result;
    final clip = VideoClip(
        id: 'a',
        filePath: 'a.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 3),
        layerIndex: 0);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      result = await showVisualTools(context, clip);
                    },
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('B&W'));
    await tester.tap(find.text('Picture in picture'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(result!.effect, ClipEffect.monochrome);
    expect(result!.width, .35);
    expect(result!.x, .58);
  });
}
