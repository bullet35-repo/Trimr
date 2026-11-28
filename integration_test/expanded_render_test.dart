import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:trimr/core/media/ffmpeg_executor.dart';
import 'package:trimr/core/media/media_command.dart';
import 'package:trimr/features/export/data/timeline_export_service.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/editor/data/animated_sticker_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'portrait rotation and animated size, position and opacity render on device',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Text('Testing expanded renderer'))));
    final executor = FFmpegExecutor();
    final root = await getTemporaryDirectory();
    final work = await root.createTemp('expanded_render_');
    Future<void> run(List<String> args) =>
        executor.execute(MediaCommand('ffmpeg', args));
    Future<List<int>> pixel(String video, double time, int x, int y) async {
      final path =
          '${work.path}/frame_${DateTime.now().microsecondsSinceEpoch}.png';
      await run(['-n', '-ss', '$time', '-i', video, '-frames:v', '1', path]);
      final codec =
          await ui.instantiateImageCodec(await File(path).readAsBytes());
      final frame = await codec.getNextFrame();
      try {
        final data =
            (await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final offset = (y * frame.image.width + x) * 4;
        return [for (var i = 0; i < 3; i++) data.getUint8(offset + i)];
      } finally {
        frame.image.dispose();
        codec.dispose();
      }
    }

    try {
      final source = '${work.path}/bars.mp4';
      await run([
        '-n',
        '-f',
        'lavfi',
        '-i',
        'color=c=blue:s=160x90:r=24:d=1,drawbox=x=0:y=0:w=160:h=45:color=red:t=fill',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=1',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'aac',
        source
      ]);
      final clip = VideoClip(
          id: 'bars',
          filePath: source,
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 1),
          sourceLimit: const Duration(seconds: 1),
          layerIndex: 0,
          denoise: true,
          audioFadeIn: const Duration(milliseconds: 200),
          audioFadeOut: const Duration(milliseconds: 200),
          style: VisualStyle(quarterTurns: 1, fill: true));
      final service = TimelineExportService(executor);
      final rotated = '${work.path}/rotated.mp4';
      await service.render(
          state: TimelineState(canvasWidth: 9, canvasHeight: 16, clips: [clip]),
          output: rotated,
          settings:
              ExportSettings(width: 90, height: 160, fps: 24, bitrateMbps: 1));
      final left = await pixel(rotated, .4, 10, 80),
          right = await pixel(rotated, .4, 80, 80);
      expect(left[2], greaterThan(180));
      expect(right[0], greaterThan(180));
      final probe = jsonDecode(await executor.execute(MediaCommand('ffprobe',
          ['-v', 'error', '-show_streams', '-of', 'json', rotated]))) as Map;
      final video = (probe['streams'] as List)
          .firstWhere((s) => s['codec_type'] == 'video') as Map;
      expect(video['width'], 90);
      expect(video['height'], 160);
      expect(video['r_frame_rate'], '24/1');
      var animated = clip.copyWith(
          style: VisualStyle(x: .1, y: .1, width: .4, height: .4));
      animated = animated.keyframeAt(Duration.zero, animated.style).keyframeAt(
          const Duration(milliseconds: 800),
          VisualStyle(x: .5, y: .5, width: .5, height: .5, opacity: .5));
      final animation = '${work.path}/animation.mp4';
      await service.render(
          state: TimelineState(
              canvasWidth: 9, canvasHeight: 16, clips: [animated]),
          output: animation,
          settings: ExportSettings(width: 90, height: 160, fps: 24));
      final early = await pixel(animation, .04, 20, 42);
      final moved = await pixel(animation, .85, 60, 115);
      final vacated = await pixel(animation, .85, 20, 42);
      expect(early[0], greaterThan(170));
      expect(moved[0], inInclusiveRange(70, 170));
      expect(vacated.reduce((a, b) => a + b), lessThan(30));

      final gif = '${work.path}/animated.gif';
      await run([
        '-n',
        '-f',
        'lavfi',
        '-i',
        "color=c=blue:s=32x32:r=4:d=2,drawbox=x=0:y=0:w=32:h=32:color=red:t=fill:enable='lt(t,1)'",
        '-loop',
        '0',
        gif
      ]);
      final sticker =
          await AnimatedStickerService(executor).import(gif, work, root);
      final stickerOutput = '${work.path}/sticker.mp4';
      await service.render(
          state: TimelineState(clips: [
            VideoClip(
                id: 'sticker',
                filePath: sticker.path,
                timelineStart: Duration.zero,
                duration: sticker.duration,
                sourceLimit: sticker.duration,
                layerIndex: 0,
                hasAudio: false,
                style: VisualStyle(x: .1, y: .1, width: .4, height: .4))
          ]),
          output: stickerOutput,
          settings: ExportSettings(width: 160, height: 90));
      expect((await pixel(stickerOutput, .1, 40, 25))[0], greaterThan(180));
      expect((await pixel(stickerOutput, 1.5, 40, 25))[2], greaterThan(180));
    } finally {
      executor.dispose();
      await work.delete(recursive: true);
    }
  });
}
