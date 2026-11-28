import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:trimr/core/media/ffmpeg_executor.dart';
import 'package:trimr/core/media/media_command.dart';
import 'package:trimr/features/editor/data/realtime_preview_engine.dart';
import 'package:trimr/features/editor/presentation/composition_preview.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'two moving video layers and audio play live without a preview export',
      (tester) async {
    final executor = FFmpegExecutor();
    final directory =
        await (await getTemporaryDirectory()).createTemp('live_preview_test_');
    final errors = <Object>[];
    final engine = RealtimePreviewEngine(onError: errors.add);
    Future<void> run(List<String> args) =>
        executor.execute(MediaCommand('ffmpeg', args));
    try {
      final background = '${directory.path}/background.mp4';
      final pip = '${directory.path}/pip.mp4';
      final audio = '${directory.path}/audio.wav';
      for (final asset in [
        (background, 'testsrc2=size=320x180:rate=30:duration=4'),
        (pip, 'testsrc=size=160x90:rate=30:duration=4')
      ]) {
        await run([
          '-n',
          '-f',
          'lavfi',
          '-i',
          asset.$2,
          '-c:v',
          'libx264',
          '-pix_fmt',
          'yuv420p',
          asset.$1
        ]);
      }
      await run([
        '-n',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=4',
        '-c:a',
        'pcm_s16le',
        audio
      ]);
      final state = TimelineState(
          playheadPosition: const Duration(milliseconds: 750),
          clips: [
            VideoClip(
                id: 'background',
                filePath: background,
                timelineStart: Duration.zero,
                sourceStart: const Duration(milliseconds: 250),
                duration: const Duration(seconds: 3),
                layerIndex: 0,
                hasAudio: false),
            VideoClip(
                id: 'pip',
                filePath: pip,
                timelineStart: const Duration(milliseconds: 250),
                sourceStart: const Duration(milliseconds: 500),
                duration: const Duration(seconds: 2),
                speed: 1.5,
                layerIndex: 1,
                hasAudio: false,
                style: VisualStyle(x: .6, y: .1, width: .3, height: .45)),
            VideoClip(
                id: 'audio',
                filePath: audio,
                timelineStart: Duration.zero,
                duration: const Duration(seconds: 3),
                layerIndex: 0,
                isAudio: true),
          ]);
      expect(RealtimePreviewEngine.needsRenderedPreview(state), false);
      await engine.setTimeline(state);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AnimatedBuilder(
                  animation: engine,
                  builder: (context, _) => AspectRatio(
                      aspectRatio: 16 / 9,
                      child: CompositionPreview(
                        state: state.seek(engine.position),
                        visuals: const {},
                        selectedId: null,
                        enabled: false,
                        livePlayback: true,
                        liveLayers: {
                          for (final entry in engine.controllers.entries)
                            entry.key: AspectRatio(
                                aspectRatio: entry.value.value.aspectRatio,
                                child: VideoPlayer(entry.value))
                        },
                        onSelect: (_) {},
                        onTransform: (_, style) {},
                        onEditStart: () {},
                        onEditEnd: () {},
                      ))))));
      final before = {
        for (final entry in engine.controllers.entries)
          entry.key: entry.value.value.position
      };
      await engine.play();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 650)));
      await tester.pump();
      expect(errors, isEmpty);
      expect(engine.controllers.length, 3);
      for (final id in ['background', 'pip', 'audio']) {
        final player = engine.controllers[id]!;
        expect(player.value.isPlaying, true, reason: id);
        expect(player.value.position - before[id]!,
            greaterThan(const Duration(milliseconds: 150)),
            reason: id);
      }
      expect(engine.position, greaterThan(const Duration(seconds: 1)));
      engine.pause();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      expect(engine.controllers.values.every((c) => !c.value.isPlaying), true);
      expect(find.text('DRAFT PREVIEW'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      engine.dispose();
      executor.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await directory.delete(recursive: true);
    }
  });
}
