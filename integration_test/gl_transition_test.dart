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
import 'package:trimr/features/transitions/domain/gl_transition.dart';
import 'package:trimr/features/transitions/data/gl_shader_renderer.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'all GL shaders preserve endpoints; native export contains shader frames',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Text('Testing GL Transitions'))));
    Future<ui.Image> image(bool incoming) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(const Rect.fromLTWH(0, 0, 160, 45),
          Paint()..color = incoming ? Colors.green : Colors.red);
      canvas.drawRect(const Rect.fromLTWH(0, 45, 160, 45),
          Paint()..color = incoming ? Colors.white : Colors.blue);
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(160, 90);
      } finally {
        picture.dispose();
      }
    }

    final from = await image(false), to = await image(true);
    final executor = FFmpegExecutor();
    final root = await getTemporaryDirectory();
    final work = await root.createTemp('gl_native_test_');
    try {
      for (final type in GlTransitionType.values) {
        final program = await GlShaderRenderer.program(type);
        final softened = await GlShaderRenderer.frame(
            program, from, to, 160, 90, .5,
            strength: 0);
        try {
          final rgba =
              (await softened.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final at = (15 * 160 + 80) * 4;
          expect(rgba.getUint8(at), closeTo(160, 3));
          expect(rgba.getUint8(at + 1), closeTo(121, 3));
        } finally {
          softened.dispose();
        }
        for (final progress in [0.0, 1.0]) {
          final rendered = await GlShaderRenderer.frame(
              program, from, to, 160, 90, progress);
          try {
            final bytes = (await rendered.toByteData(
                format: ui.ImageByteFormat.rawRgba))!;
            final upper = (15 * 160 + 80) * 4, lower = (70 * 160 + 80) * 4;
            if (progress == 0) {
              expect(bytes.getUint8(upper), greaterThan(230),
                  reason: '${type.name} from top');
              expect(bytes.getUint8(lower + 2), greaterThan(230),
                  reason: '${type.name} from bottom');
            } else {
              expect(bytes.getUint8(upper + 1), greaterThan(90),
                  reason: '${type.name} to top');
              expect(bytes.getUint8(lower), greaterThan(230),
                  reason: '${type.name} to bottom');
            }
          } finally {
            rendered.dispose();
          }
        }
      }
      Future<void> run(List<String> args) async {
        await executor.execute(MediaCommand('ffmpeg', args));
      }

      final red = '${work.path}/red.mp4', blue = '${work.path}/blue.mp4';
      for (final source in [('red', red), ('blue', blue)]) {
        await run([
          '-n',
          '-f',
          'lavfi',
          '-i',
          'color=c=${source.$1}:s=160x90:r=30:d=2',
          '-an',
          '-c:v',
          'libx264',
          '-pix_fmt',
          'yuv420p',
          source.$2
        ]);
      }
      final state = TimelineState(clips: [
        VideoClip(
            id: 'red',
            filePath: red,
            timelineStart: Duration.zero,
            duration: const Duration(milliseconds: 1200),
            layerIndex: 0,
            hasAudio: false),
        VideoClip(
            id: 'blue',
            filePath: blue,
            timelineStart: const Duration(milliseconds: 1200),
            duration: const Duration(milliseconds: 1200),
            layerIndex: 0,
            hasAudio: false),
      ]).applyGlTransition('blue', GlTransitionType.crosswarp,
          const Duration(milliseconds: 400));
      final output = '${work.path}/result.mp4';
      await TimelineExportService(executor).render(
          state: state,
          output: output,
          settings: ExportSettings(width: 160, height: 90));
      Future<List<int>> pixel(String at) async {
        final path = '${work.path}/$at.rgb';
        await run([
          '-n',
          '-i',
          output,
          '-ss',
          at,
          '-vf',
          'scale=1:1',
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

      expect((await pixel('0.5'))[0], greaterThan(180));
      expect((await pixel('1.5'))[2], greaterThan(180));
      final middle = await pixel('1.0');
      expect(middle[0], greaterThan(20));
      expect(middle[2], greaterThan(20));
    } finally {
      from.dispose();
      to.dispose();
      await executor.dispose();
      final target = await work.resolveSymbolicLinks();
      if (!target.startsWith(
          '${await root.resolveSymbolicLinks()}${Platform.pathSeparator}')) {
        throw StateError('Unsafe test cleanup');
      }
      await work.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
