import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/editor/presentation/timeline_widget.dart';
import 'package:trimr/features/export/data/ffmpeg_service.dart';
import 'package:trimr/core/media/media_command.dart';

VideoClip clip(String id, int layer, {bool audio = false, int start = 0}) =>
    VideoClip(
        id: id,
        filePath: '$id.mp4',
        timelineStart: Duration(seconds: start),
        duration: const Duration(seconds: 3),
        layerIndex: layer,
        isAudio: audio);

void main() {
  test(
      'three-clip keyframed export declares all native inputs before the graph',
      () {
    final animated = clip('b', 1).copyWith(keyframes: [
      VisualKeyframe(Duration.zero, VisualStyle(width: .1, height: .9)),
      VisualKeyframe(
          const Duration(seconds: 1), VisualStyle(width: .8, height: .9)),
    ]);
    final args = FFmpegService(UnconfiguredMediaExecutor())
        .buildCommand(
            state: TimelineState(
                clips: [clip('a', 0), animated, clip('c', 0, start: 3)]),
            output: '/result.mp4')
        .arguments;
    final graphIndex = args.indexOf('-filter_complex');
    final inputs = <String>[];
    for (var i = 0; i < graphIndex; i++) {
      if (args[i] == '-i') inputs.add(args[i + 1]);
    }
    expect(inputs, ['a.mp4', 'b.mp4', 'c.mp4']);
    expect(args, isNot(contains('-autorotate')));
    for (var i = 0; i < 3; i++) {
      expect(args[graphIndex + 1], contains('[$i:v:0]'));
      expect(args[graphIndex + 1], contains('[$i:a:0]'));
    }
  });
  test('drop preserves occupied clips on free layers and separates audio lanes',
      () {
    final state = TimelineState(clips: [
      clip('a', 0),
      clip('b', 1),
      clip('c', 2),
      clip('audio', 1, audio: true)
    ]);
    final moved = state.moveClipResolvingCollisions('a', Duration.zero, 1);
    expect(moved.clips.firstWhere((c) => c.id == 'a').layerIndex, 1);
    expect(moved.clips.firstWhere((c) => c.id == 'b').layerIndex, 2);
    expect(moved.clips.firstWhere((c) => c.id == 'c').layerIndex, 3);
    expect(moved.clips.firstWhere((c) => c.id == 'audio').layerIndex, 1);
    expect(state.clips.first.layerIndex, 0);
    expect(moved.clips.map((c) => c.duration),
        everyElement(const Duration(seconds: 3)));
  });
  test(
      'hardware output omits software options and normalizes render orientation',
      () {
    final command = FFmpegService(UnconfiguredMediaExecutor()).buildCommand(
        state: TimelineState(clips: [clip('a', 0)]),
        output: '/out.mp4',
        encoder: 'h264_mediacodec');
    expect(command.arguments, contains('h264_mediacodec'));
    expect(command.arguments, isNot(contains('-preset')));
    expect(command.arguments, contains('rotate=0'));
    expect(command.arguments, isNot(contains('-autorotate')));
    expect(command.arguments.where((arg) => arg == '-i'), hasLength(1));
    expect(command.arguments.join(' '), contains('async=1000:first_pts=0'));
  });
  testWidgets('long press moves a clip in time and layer; pinch changes zoom',
      (tester) async {
    Duration? start;
    int? layer;
    double? zoom;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TimelineWidget(
      state: TimelineState(clips: [clip('a', 0)]),
      selectedId: 'a',
      onSelect: (_) {},
      onSeek: (_) {},
      onTrim: (_, __, ___) {},
      onMove: (_, time, lane) {
        start = time;
        layer = lane;
      },
      onZoomChanged: (value) => zoom = value,
    ))));
    final gesture = await tester.startGesture(const Offset(60, 78));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(40, 72));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(layer, 1);
    expect(start, const Duration(seconds: 1));
    final first = await tester.startGesture(const Offset(200, 250), pointer: 1);
    final second =
        await tester.startGesture(const Offset(300, 250), pointer: 2);
    await tester.pump();
    await first.moveTo(const Offset(150, 250));
    await second.moveTo(const Offset(350, 250));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pump();
    expect(zoom, greaterThan(40));
    expect(tester.takeException(), isNull);
  });
}
