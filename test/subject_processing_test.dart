import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/data/subject_processing_service.dart';
import 'package:trimr/features/editor/data/realtime_preview_engine.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/export/data/timeline_export_service.dart';
import 'package:trimr/core/media/media_command.dart';

void main() {
  test('cutout rebases trimmed animation without changing its visible motion',
      () {
    final clip = VideoClip(
        id: 'p',
        filePath: '/source.mp4',
        timelineStart: const Duration(seconds: 4),
        sourceStart: const Duration(seconds: 2),
        duration: const Duration(seconds: 2),
        speed: 2,
        layerIndex: 1,
        keyframes: [
          VisualKeyframe(Duration.zero, VisualStyle(x: 0, width: .5)),
          VisualKeyframe(
              const Duration(seconds: 8), VisualStyle(x: .5, width: .5)),
        ]);
    final result = SubjectProcessingService.applyCutout(clip, '/cutout.mov');
    expect(result.sourceStart, Duration.zero);
    expect(result.sourceLimit, const Duration(seconds: 4));
    expect(result.timelineStart, clip.timelineStart);
    for (final ms in [0, 500, 1000, 1500, 2000]) {
      final time = Duration(milliseconds: ms);
      expect(result.styleAt(time).x, closeTo(clip.styleAt(time).x, 1e-9));
    }
  });
  test('soft mask retains foreground, rejects background and feathers edges',
      () {
    final pixels = SubjectProcessingService.maskPixels([0, .2, .5, .8, 1]);
    expect([for (var i = 0; i < 5; i++) pixels[i * 4]], [0, 0, 128, 255, 255]);
    expect([for (var i = 0; i < 5; i++) pixels[i * 4 + 3]], everyElement(255));
  });
  test('cutout survives persistence, trim and export with transparent padding',
      () {
    final clip = VideoClip(
        id: 'p',
        filePath: '/person.mov',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 2),
        sourceStart: const Duration(seconds: 1),
        layerIndex: 1,
        personCutout: true,
        hasAudio: false);
    final restored = VideoClip.fromJson(clip.toJson())
        .copyWith(duration: const Duration(seconds: 1));
    expect(restored.personCutout, true);
    final state = TimelineState(clips: [restored]);
    expect(RealtimePreviewEngine.needsRenderedPreview(state), true);
    final command = TimelineExportService(UnconfiguredMediaExecutor())
        .buildCommand(state: state, output: '/out.mp4');
    expect(command.arguments.join(' '), contains('black@0'));
    expect(command.arguments.join(' '), contains('trim=start=1.000000'));
  });
  test('voice processing retains source clock and avoids video reencoding', () {
    final clip = VideoClip(
        id: 'v',
        filePath: '/video.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 2),
        sourceStart: const Duration(seconds: 3),
        speed: 2,
        layerIndex: 0);
    final args =
        SubjectProcessingService.voiceCommand(clip, '/clean.mkv', '/model.rnnn')
            .arguments;
    expect(args[args.indexOf('-t') + 1], '7.000000');
    expect(args[args.indexOf('-c:v') + 1], 'copy');
    expect(args[args.indexOf('-af') + 1], contains('afftdn'));
    expect(args[args.indexOf('-af') + 1], contains('agate'));
  });
}
