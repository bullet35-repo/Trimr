import 'package:flutter_test/flutter_test.dart';
import 'dart:io';
import 'package:trimr/core/media/media_command.dart';
import 'package:flutter/material.dart';
import 'package:trimr/features/editor/presentation/timeline_tracks.dart';
import 'package:trimr/features/timeline/domain/timeline_state.dart';
import 'package:trimr/features/editor/data/media_visual_service.dart';
import 'package:trimr/features/timeline/domain/video_clip.dart';

class InterruptedVisualExecutor implements CancellableMediaExecutor {
  @override
  int cancellationEpoch = 0;
  final commands = <MediaCommand>[];
  @override
  Future<void> cancel() async {
    cancellationEpoch++;
  }

  @override
  Future<String> execute(MediaCommand command) async {
    commands.add(command);
    await cancel();
    return '';
  }
}

void main() {
  test('interrupted thumbnail job never starts a subsequent waveform decode',
      () async {
    final root = await Directory.systemTemp.createTemp('filmstrip_cancel_');
    addTearDown(() => root.delete(recursive: true));
    final executor = InterruptedVisualExecutor();
    final clip = VideoClip(
        id: 'v',
        filePath: '/video.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 2),
        layerIndex: 0);
    await expectLater(
        MediaVisualService(executor, root).generate(clip), throwsStateError);
    expect(executor.commands.length, 1);
    final args = executor.commands.single.arguments;
    expect(args[args.indexOf('-threads') + 1], '1');
    expect(args[args.indexOf('-filter_threads') + 1], '1');
  });
  testWidgets('filmstrip keeps cached source frames aligned after a trim',
      (tester) async {
    final trimmed = VideoClip(
        id: 'v',
        filePath: '/video.mp4',
        label: 'Example video',
        timelineStart: Duration.zero,
        sourceStart: const Duration(seconds: 2),
        duration: const Duration(seconds: 4),
        layerIndex: 0,
        hasAudio: false);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TimelineTracks(
      state: TimelineState(clips: [trimmed]),
      selectedId: 'v',
      onSelect: (_) {},
      onSeek: (_) {},
      onMove: (_, __, ___) {},
      onTrim: (_, __, ___) {},
      visuals: {
        'v': MediaVisuals(
          thumbnails: List.generate(10, (i) => '/frame_$i.png'),
          sourceStart: Duration.zero,
          sourceDuration: const Duration(seconds: 10),
        )
      },
    ))));
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images.length, 4);
    final first =
        (images.first.image as ResizeImage).imageProvider as FileImage;
    expect(first.file.path, '/frame_2.png');
    expect(tester.getTopLeft(find.text('Example video')).dy,
        lessThan(tester.getTopLeft(find.byType(Image).first).dy));
    expect(tester.takeException(), isNull);
  });
  VideoClip clip({Duration start = Duration.zero, double speed = 1}) =>
      VideoClip(
          id: 'v',
          filePath: '/video.mp4',
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 10),
          sourceStart: start,
          speed: speed,
          layerIndex: 0,
          hasAudio: false);
  test('zoom requests denser filmstrips while keeping generation bounded', () {
    expect(MediaVisualService.frameCount(clip(), 40), 9);
    expect(MediaVisualService.frameCount(clip(), 160), 34);
    expect(
        MediaVisualService.frameCount(
            clip().copyWith(duration: const Duration(hours: 4)), 160),
        240);
    expect(
        MediaVisualService.frameCount(
            clip().copyWith(duration: const Duration(milliseconds: 1)), 10),
        1);
  });
  test('trim, speed and zoom invalidate the right cache entry', () {
    final base = MediaVisualService.key(clip());
    expect(MediaVisualService.key(clip(start: const Duration(seconds: 1))),
        isNot(base));
    expect(MediaVisualService.key(clip(speed: 2)), isNot(base));
    expect(MediaVisualService.key(clip(), pixelsPerSecond: 160), isNot(base));
    expect(
        MediaVisualService.key(
            clip().copyWith(timelineStart: const Duration(seconds: 5))),
        base);
  });
}
