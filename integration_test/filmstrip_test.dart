import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:trimr/core/media/ffmpeg_executor.dart';
import 'package:trimr/core/media/media_command.dart';
import 'package:trimr/features/editor/data/media_visual_service.dart';
import 'package:trimr/features/timeline/domain/video_clip.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'filmstrip samples trimmed source at zoom density and caches frames',
      (tester) async {
    final executor = FFmpegExecutor();
    final root =
        await (await getTemporaryDirectory()).createTemp('filmstrip_test_');
    try {
      final video = '${root.path}/source.mp4';
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=320x180:rate=24:duration=3',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        video,
      ]));
      final clip = VideoClip(
          id: 'frames',
          filePath: video,
          sourceStart: const Duration(seconds: 1),
          speed: 2,
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 1),
          layerIndex: 0,
          hasAudio: false);
      final service =
          MediaVisualService(executor, Directory('${root.path}/cache'));
      final strip = await service.generate(clip, pixelsPerSecond: 160);
      expect(strip.thumbnails.length, 4);
      expect(strip.sourceStart, clip.sourceStart);
      expect(await File(strip.thumbnails.first).length(), greaterThan(100));
      expect(
          await File(strip.thumbnails.first).readAsBytes(),
          isNot(
              orderedEquals(await File(strip.thumbnails.last).readAsBytes())));
      final modified = await File(strip.thumbnails.first).lastModified();
      final cached = await service.generate(clip, pixelsPerSecond: 160);
      expect(cached.thumbnails, strip.thumbnails);
      expect(await File(cached.thumbnails.first).lastModified(), modified);
      final wide = await service.generate(clip, pixelsPerSecond: 40);
      expect(wide.thumbnails.length, 1);
    } finally {
      await executor.dispose();
      await root.delete(recursive: true);
    }
  });
}
