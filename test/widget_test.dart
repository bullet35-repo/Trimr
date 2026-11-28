import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/presentation/editor_page.dart';
import 'package:trimr/features/editor/presentation/timeline_tracks.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

void main() {
  testWidgets('mobile toolbar and export fit a narrow portrait phone',
      (tester) async {
    tester.view.physicalSize = const Size(360, 744);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: EditorPage()));
    expect(find.text('Export'), findsOneWidget);
    expect(find.text('Text'), findsOneWidget);
    expect(find.byTooltip('Editor options'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('editor fits a compact landscape screen', (tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: EditorPage()));
    expect(tester.takeException(), isNull);
  });
  testWidgets('empty editor loads without native media calls', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: EditorPage()));
    expect(find.text('Import a video to begin'), findsOneWidget);
    expect(find.text('Import video'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('timeline supports selection, seeking, movement and trimming',
      (tester) async {
    var state = TimelineState(clips: [
      VideoClip(
          id: 'a',
          filePath: '/clip.mp4',
          timelineStart: const Duration(seconds: 2),
          duration: const Duration(seconds: 5),
          layerIndex: 0)
    ]);
    String? selected;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (context, update) => SizedBox(
          height: 240,
          child: TimelineTracks(
            state: state,
            selectedId: selected,
            onSelect: (id) => update(() => selected = id),
            onSeek: (time) => update(() => state = state.seek(time)),
            onMove: (id, time, layer) =>
                update(() => state = state.moveClip(id, time, layer)),
            onTrim: (id, start, end) => update(() =>
                state = state.trimClip(id, trimStart: start, trimEnd: end)),
          )),
    ))));
    await tester.tap(find.text('clip.mp4'));
    expect(selected, 'a');
    await tester.drag(find.text('clip.mp4'), const Offset(40, 0));
    await tester.pump();
    expect(state.clips.first.timelineStart,
        greaterThan(const Duration(seconds: 2)));
    final before = state.clips.first.duration;
    await tester.drag(
        find.bySemanticsLabel('Trim end a'), const Offset(-40, 0));
    await tester.pump();
    expect(state.clips.first.duration, lessThan(before));
    final beforeRapidTrim = state.clips.first.duration;
    final trim = await tester
        .startGesture(tester.getCenter(find.bySemanticsLabel('Trim end a')));
    await trim.moveBy(const Offset(-20, 0));
    await tester.pump();
    await trim.moveBy(const Offset(-10, 0));
    await trim.moveBy(const Offset(-10, 0));
    await trim.moveBy(const Offset(-10, 0));
    await trim.up();
    await tester.pump();
    expect(beforeRapidTrim - state.clips.first.duration,
        const Duration(milliseconds: 750));
    await tester.tapAt(const Offset(450, 150));
    await tester.pump();
    expect(state.playheadPosition, greaterThan(Duration.zero));
    expect(tester.takeException(), isNull);
  });

  testWidgets('very short clips do not overflow at minimum zoom',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                height: 240,
                child: TimelineTracks(
                  state: TimelineState(clips: [
                    VideoClip(
                        id: 'tiny',
                        filePath: 'tiny.mp4',
                        timelineStart: Duration.zero,
                        duration: const Duration(milliseconds: 10),
                        layerIndex: 0)
                  ]),
                  selectedId: null,
                  pixelsPerSecond: 10,
                  onSelect: (_) {},
                  onSeek: (_) {},
                  onMove: (id, time, layer) {},
                  onTrim: (id, start, end) {},
                )))));
    expect(tester.takeException(), isNull);
  });
}
