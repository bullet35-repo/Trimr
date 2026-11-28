import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:trimr/core/media/ffmpeg_executor.dart';
import 'package:trimr/core/media/media_command.dart';
import 'package:trimr/features/export/data/timeline_export_service.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/editor/data/media_visual_service.dart';
import 'package:trimr/features/editor/data/overlay_asset_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native renderer preserves gaps, stacking, speed and mixed audio',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Text('Testing native renderer'))));
    final executor = FFmpegExecutor();
    final root = await getTemporaryDirectory();
    final directory = await Directory(
            '${root.path}/render_test_${DateTime.now().microsecondsSinceEpoch}')
        .create();
    Duration ms(int value) => Duration(milliseconds: value);
    Future<void> run(List<String> args) async {
      await executor.execute(MediaCommand('ffmpeg', args));
    }

    try {
      final red = '${directory.path}/red.mp4';
      final blue = '${directory.path}/blue.mp4';
      final tone = '${directory.path}/tone.wav';
      await run([
        '-n',
        '-f',
        'lavfi',
        '-i',
        'color=c=red:s=160x90:r=30:d=2',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=2',
        '-t',
        '2',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'aac',
        red
      ]);
      await run([
        '-n',
        '-f',
        'lavfi',
        '-i',
        'color=c=blue:s=160x90:r=30:d=2',
        '-an',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        blue
      ]);
      await run([
        '-n',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=880:duration=2',
        '-c:a',
        'pcm_s16le',
        tone
      ]);
      final timeline = TimelineState(clips: [
        VideoClip(
            id: 'red',
            filePath: red,
            timelineStart: ms(250),
            sourceStart: ms(250),
            duration: ms(500),
            layerIndex: 0,
            speed: 2),
        VideoClip(
            id: 'blue',
            filePath: blue,
            timelineStart: ms(500),
            duration: ms(500),
            layerIndex: 1,
            hasAudio: false),
        VideoClip(
            id: 'tone',
            filePath: tone,
            timelineStart: ms(1250),
            duration: ms(500),
            layerIndex: 0,
            isAudio: true,
            volume: .3),
      ]);
      final output = '${directory.path}/result.mp4';
      await TimelineExportService(executor).render(
          state: timeline,
          output: output,
          settings: ExportSettings(width: 160, height: 90, fps: 30));
      final probe = jsonDecode(await executor.execute(MediaCommand('ffprobe', [
        '-v',
        'error',
        '-show_format',
        '-show_streams',
        '-of',
        'json',
        output,
      ]))) as Map<String, dynamic>;
      expect(double.parse(probe['format']['duration'] as String),
          closeTo(1.75, .1));
      expect(
          (probe['streams'] as List)
              .where((stream) => stream['codec_type'] == 'audio'),
          hasLength(1));
      Future<List<int>> pixel(String time) async {
        final path = '${directory.path}/pixel_$time.rgb';
        await run([
          '-n',
          '-i',
          output,
          '-ss',
          time,
          '-frames:v',
          '1',
          '-vf',
          'scale=1:1',
          '-f',
          'rawvideo',
          '-pix_fmt',
          'rgb24',
          path
        ]);
        return File(path).readAsBytes();
      }

      final black = await pixel('0.10');
      final redPixel = await pixel('0.35');
      final bluePixel = await pixel('0.75');
      final gap = await pixel('1.10');
      expect(black.take(3).every((v) => v < 25), isTrue);
      expect(redPixel[0], greaterThan(180));
      expect(redPixel[2], lessThan(40));
      expect(bluePixel[2], greaterThan(180));
      expect(bluePixel[0], lessThan(40));
      expect(gap.take(3).every((v) => v < 25), isTrue);
      Future<double> peak(String start) async {
        final path = '${directory.path}/audio_$start.pcm';
        await run([
          '-n',
          '-i',
          output,
          '-ss',
          start,
          '-t',
          '0.1',
          '-vn',
          '-ac',
          '1',
          '-ar',
          '48000',
          '-c:a',
          'pcm_s16le',
          '-f',
          's16le',
          path
        ]);
        final bytes = await File(path).readAsBytes();
        final data = bytes.buffer.asByteData();
        var maximum = 0;
        for (var i = 0; i + 1 < bytes.length; i += 2) {
          final value = data.getInt16(i, Endian.little).abs();
          if (value > maximum) maximum = value;
        }
        return maximum / 32768;
      }

      expect(await peak('0.05'), lessThan(.005));
      expect(await peak('0.35'), greaterThan(.01));
      expect(await peak('1.40'), greaterThan(.005));

      // Real thumbnail and waveform generation, not placeholder decorations.
      final animated = VideoClip(
          id: 'animated',
          filePath: blue,
          timelineStart: ms(200),
          sourceStart: ms(200),
          duration: ms(1000),
          layerIndex: 1,
          hasAudio: false,
          style: VisualStyle(fadeIn: ms(300)),
          keyframes: List.generate(
              7,
              (i) => VisualKeyframe(ms(200 + i * 150),
                  VisualStyle(x: .1, y: .1, width: .1 + i * .1, height: .7))));
      await TimelineExportService(executor).render(
          state: TimelineState(clips: [timeline.clips.first, animated]),
          output: '${directory.path}/keyframes.mp4',
          settings: ExportSettings(width: 160, height: 90));
      expect(await File('${directory.path}/keyframes.mp4').length(),
          greaterThan(100));
      final rotated = '${directory.path}/rotated.mp4';
      await run([
        '-n',
        '-i',
        red,
        '-c',
        'copy',
        '-metadata:s:v:0',
        'rotate=90',
        rotated
      ]);
      final upright = '${directory.path}/upright.mp4';
      await TimelineExportService(executor).render(
          state: TimelineState(clips: [
            VideoClip(
                id: 'rotated',
                filePath: rotated,
                timelineStart: Duration.zero,
                duration: ms(1000),
                layerIndex: 0)
          ]),
          output: upright,
          settings: ExportSettings(width: 90, height: 160));
      final orientation =
          jsonDecode(await executor.execute(MediaCommand('ffprobe', [
        '-v',
        'error',
        '-select_streams',
        'v:0',
        '-show_streams',
        '-of',
        'json',
        upright,
      ]))) as Map<String, dynamic>;
      final uprightStream = (orientation['streams'] as List).first as Map;
      expect(uprightStream['width'], 90);
      expect(uprightStream['height'], 160);
      for (final side in uprightStream['side_data_list'] as List? ?? []) {
        if ((side as Map).containsKey('rotation')) expect(side['rotation'], 0);
      }
      final copied = '${directory.path}/copied.mp4';
      await TimelineExportService(executor).remuxUnchanged(rotated, copied);
      expect(await File(copied).length(), greaterThan(100));
      final visuals = await MediaVisualService(
              executor, Directory('${directory.path}/cache'))
          .generate(timeline.clips.first);
      expect(visuals.thumbnails,
          hasLength(MediaVisualService.frameCount(timeline.clips.first, 40)));
      for (final path in [...visuals.thumbnails, visuals.waveform!]) {
        expect(await File(path).length(), greaterThan(100));
      }
      final assets = OverlayAssetService(directory);
      final star = await assets.sticker('Star', Colors.greenAccent);
      final title = await assets.text('Trimr', Colors.white);
      final decorated = '${directory.path}/decorated.mp4';
      await TimelineExportService(executor).render(
          state: TimelineState(clips: [
            VideoClip(
                id: 'base',
                filePath: red,
                timelineStart: Duration.zero,
                duration: ms(1500),
                layerIndex: 0,
                hasAudio: false),
            VideoClip(
                id: 'pip',
                filePath: blue,
                timelineStart: Duration.zero,
                duration: ms(1500),
                layerIndex: 1,
                hasAudio: false,
                style: VisualStyle(
                    x: .5,
                    y: .5,
                    width: .5,
                    height: .5,
                    effect: ClipEffect.monochrome)),
            VideoClip(
                id: 'star',
                filePath: star,
                timelineStart: Duration.zero,
                duration: ms(1500),
                layerIndex: 2,
                isImage: true,
                hasAudio: false,
                style: VisualStyle(width: .3, height: .5)),
            VideoClip(
                id: 'text',
                filePath: title,
                timelineStart: Duration.zero,
                duration: ms(1500),
                layerIndex: 3,
                isImage: true,
                hasAudio: false,
                style: VisualStyle(x: .05, y: .6, width: .4, height: .3)),
          ]),
          output: decorated,
          settings: ExportSettings(width: 160, height: 90));
      Future<List<int>> frame(String input, String name, String time) async {
        final path = '${directory.path}/$name.rgb';
        await run([
          '-n',
          '-i',
          input,
          '-ss',
          time,
          '-frames:v',
          '1',
          '-f',
          'rawvideo',
          '-pix_fmt',
          'rgb24',
          path
        ]);
        return File(path).readAsBytes();
      }

      List<int> at(List<int> frame, int x, int y) =>
          frame.sublist((y * 160 + x) * 3, (y * 160 + x) * 3 + 3);
      final decoratedFrame = await frame(decorated, 'decorated', '0.50');
      expect(at(decoratedFrame, 80, 10)[0], greaterThan(180));
      final starPixel = at(decoratedFrame, 24, 22);
      expect(starPixel[1], greaterThan(150));
      expect(starPixel[0], lessThan(160));
      final mono = at(decoratedFrame, 120, 65);
      expect((mono[0] - mono[2]).abs(), lessThan(12));
      expect(mono[0], inInclusiveRange(10, 80));
      var whitePixels = 0;
      for (var y = 54; y < 82; y++) {
        for (var x = 8; x < 73; x++) {
          if (at(decoratedFrame, x, y).every((channel) => channel > 160)) {
            whitePixels++;
          }
        }
      }
      expect(whitePixels, greaterThan(0));

      final dissolve = '${directory.path}/dissolve.mp4';
      final dissolved = TimelineState(clips: [
        VideoClip(
            id: 'first',
            filePath: red,
            timelineStart: Duration.zero,
            duration: ms(1000),
            layerIndex: 0,
            hasAudio: false),
        VideoClip(
            id: 'second',
            filePath: blue,
            timelineStart: ms(1000),
            duration: ms(1000),
            layerIndex: 0,
            hasAudio: false),
      ]).dissolveInto('second', ms(500));
      await TimelineExportService(executor).render(
          state: dissolved,
          output: dissolve,
          settings: ExportSettings(width: 160, height: 90));
      final blended = at(await frame(dissolve, 'blend', '0.75'), 80, 45);
      expect(blended[0], inInclusiveRange(70, 190));
      expect(blended[2], inInclusiveRange(70, 190));
    } finally {
      await executor.dispose();
      await directory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
