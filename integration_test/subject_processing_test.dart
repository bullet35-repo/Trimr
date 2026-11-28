import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:trimr/core/media/ffmpeg_executor.dart';
import 'package:trimr/core/media/media_command.dart';
import 'package:trimr/features/editor/data/subject_processing_service.dart';
import 'package:trimr/features/export/data/timeline_export_service.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native speech cleanup and ML Kit transparent composition',
      (tester) async {
    final executor = FFmpegExecutor();
    final root =
        await (await getTemporaryDirectory()).createTemp('subject_test_');
    try {
      final input = '${root.path}/source.mp4';
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-f',
        'lavfi',
        '-i',
        'color=c=blue:s=320x240:r=24:d=1',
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
        '-shortest',
        input,
      ]));
      final clip = VideoClip(
          id: 'p',
          filePath: input,
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 1),
          layerIndex: 0);
      final service = SubjectProcessingService(executor);
      final noise = '${root.path}/noise.wav';
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-f',
        'lavfi',
        '-i',
        'anoisesrc=color=white:amplitude=0.03:duration=2:seed=42',
        '-c:a',
        'pcm_s16le',
        noise,
      ]));
      final noiseClip = VideoClip(
          id: 'noise',
          filePath: noise,
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 2),
          layerIndex: 0,
          isAudio: true);
      final reducedNoise = await service.cleanVoice(noiseClip, root);
      Future<double> energy(String path, String name) async {
        final raw = '${root.path}/$name.raw';
        await executor.execute(MediaCommand('ffmpeg', [
          '-n',
          '-i',
          path,
          '-vn',
          '-ac',
          '1',
          '-ar',
          '48000',
          '-f',
          's16le',
          raw,
        ]));
        final samples = await File(raw).readAsBytes();
        final data = samples.buffer
            .asByteData(samples.offsetInBytes, samples.lengthInBytes);
        var energy = 0.0;
        for (var i = 0; i + 1 < samples.length; i += 2) {
          final value = data.getInt16(i, Endian.little);
          energy += value * value;
        }
        return energy / (samples.length / 2);
      }

      expect(await energy(reducedNoise, 'after'),
          lessThan(await energy(noise, 'before') * .5),
          reason: 'Steady background noise should measurably decrease.');
      final voice = await service.cleanVoice(clip, root);
      expect(await File(voice).length(), greaterThan(1000));
      final player = VideoPlayerController.file(File(voice));
      try {
        await player.initialize();
        expect(player.value.duration.inMilliseconds, greaterThan(800));
      } finally {
        await player.dispose();
      }
      final cutout = await service.removeBackground(clip, root, root, (_) {});
      final metadata = await executor.execute(MediaCommand('ffprobe', [
        '-v',
        'error',
        '-show_entries',
        'stream=codec_name,pix_fmt,duration',
        '-of',
        'json',
        cutout,
      ]));
      expect(metadata, contains('qtrle'));
      expect(metadata, contains('argb'));
      final alpha = '${root.path}/alpha.raw';
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-i',
        cutout,
        '-vf',
        'alphaextract',
        '-frames:v',
        '1',
        '-f',
        'rawvideo',
        '-pix_fmt',
        'gray',
        alpha,
      ]));
      final bytes = await File(alpha).readAsBytes();
      expect(bytes.reduce((a, b) => a + b) / bytes.length, lessThan(30),
          reason: 'An empty blue scene should become transparent.');
      final output = '${root.path}/composed.mp4';
      await TimelineExportService(executor).render(
        state: TimelineState(
            clips: [clip.copyWith(filePath: cutout, personCutout: true)]),
        output: output,
        settings: ExportSettings(width: 320, height: 240),
      );
      expect(await File(output).length(), greaterThan(1000));

      // Public Google MediaPipe portrait fixture, downloaded only for testing.
      final portrait = File('${root.path}/portrait.jpg');
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(
            'https://storage.googleapis.com/mediapipe-assets/portrait.jpg'));
        final response = await request.close();
        expect(response.statusCode, 200);
        await response.pipe(portrait.openWrite());
      } finally {
        client.close(force: true);
      }
      final person = '${root.path}/person.mp4';
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-loop',
        '1',
        '-i',
        portrait.path,
        '-t',
        '1',
        '-vf',
        'scale=480:-2',
        '-r',
        '24',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        person,
      ]));
      final personClip = VideoClip(
          id: 'person',
          filePath: person,
          timelineStart: Duration.zero,
          sourceStart: const Duration(milliseconds: 250),
          duration: const Duration(milliseconds: 500),
          layerIndex: 1,
          hasAudio: false);
      final personCutout =
          await service.removeBackground(personClip, root, root, (_) {});
      final personAlpha = '${root.path}/person_alpha.raw';
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-i',
        personCutout,
        '-vf',
        'alphaextract',
        '-frames:v',
        '1',
        '-f',
        'rawvideo',
        '-pix_fmt',
        'gray',
        personAlpha,
      ]));
      final personBytes = await File(personAlpha).readAsBytes();
      expect(personBytes.where((v) => v > 240).length / personBytes.length,
          greaterThan(.05),
          reason: 'The person must remain opaque.');
      expect(personBytes.where((v) => v < 10).length / personBytes.length,
          greaterThan(.05),
          reason: 'The surrounding background must disappear.');
      await TimelineExportService(executor).render(
          state: TimelineState(clips: [
            clip,
            SubjectProcessingService.applyCutout(personClip, personCutout)
          ]),
          output: '${root.path}/person_composed.mp4',
          settings: ExportSettings(width: 320, height: 240));
    } finally {
      executor.dispose();
      await root.delete(recursive: true);
    }
  });
}
