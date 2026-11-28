import 'dart:io';
import 'dart:math' as math;
import '../../../core/media/media_command.dart';
import '../../timeline/domain/video_clip.dart';

class MediaVisuals {
  const MediaVisuals(
      {this.thumbnails = const [],
      this.waveform,
      this.sourceStart,
      this.sourceDuration});
  final List<String> thumbnails;
  final String? waveform;
  final Duration? sourceStart, sourceDuration;
}

/// Disposable previews. One caller-owned executor serializes cache generation.
class MediaVisualService {
  const MediaVisualService(this.executor, this.root);
  final MediaExecutor executor;
  final Directory root;
  static int frameCount(VideoClip clip, double pixelsPerSecond) =>
      clip.isAudio || clip.isImage
          ? 1
          : (clip.duration.inMicroseconds / 1000000 * pixelsPerSecond / 48)
              .ceil()
              .clamp(1, 240);
  static String key(VideoClip clip, {double pixelsPerSecond = 40}) =>
      '${clip.id}_${clip.filePath.hashCode}_${clip.sourceStart.inMicroseconds}_${clip.sourceDuration.inMicroseconds}_${frameCount(clip, pixelsPerSecond)}';

  Future<MediaVisuals> generate(VideoClip clip,
      {double pixelsPerSecond = 40}) async {
    final cancellable = executor is CancellableMediaExecutor
        ? executor as CancellableMediaExecutor
        : null;
    final epoch = cancellable?.cancellationEpoch;
    void checkCancellation() {
      if (cancellable != null && cancellable.cancellationEpoch != epoch) {
        throw StateError('Thumbnail generation interrupted for playback.');
      }
    }

    if (clip.isImage) return MediaVisuals(thumbnails: [clip.filePath]);
    await root.create(recursive: true);
    final prefix =
        '${root.path}/${key(clip, pixelsPerSecond: pixelsPerSecond).replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_')}';
    final thumbnails = <String>[];
    if (!clip.isAudio) {
      final count = frameCount(clip, pixelsPerSecond);
      final extension = clip.personCutout ? 'png' : 'jpg';
      final outputs = List.generate(count,
          (i) => '${prefix}_${(i + 1).toString().padLeft(5, '0')}.$extension');
      if (!(await Future.wait(outputs.map((p) => File(p).exists())))
          .every((v) => v)) {
        await executor.execute(MediaCommand('ffmpeg', [
          '-y',
          '-threads',
          '1',
          '-filter_threads',
          '1',
          '-ss',
          seconds(clip.sourceStart),
          '-i',
          clip.filePath,
          '-t',
          seconds(clip.sourceDuration),
          '-frames:v',
          '$count',
          '-an',
          '-vf',
          'fps=${count / math.max(.000001, clip.sourceDuration.inMicroseconds / 1000000)}:round=up:start_time=0,scale=128:72:force_original_aspect_ratio=decrease,${clip.personCutout ? 'format=rgba,' : ''}pad=128:72:(ow-iw)/2:(oh-ih)/2:${clip.personCutout ? 'black@0' : 'black'}',
          '${prefix}_%05d.$extension'
        ]));
      }
      for (final output in outputs) {
        if (await File(output).exists()) thumbnails.add(output);
      }
    }
    String? waveform;
    checkCancellation();
    if (clip.hasAudio) {
      waveform =
          '${root.path}/${key(clip, pixelsPerSecond: 0).replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_')}_wave.png';
      if (!await File(waveform).exists()) {
        checkCancellation();
        await executor.execute(MediaCommand('ffmpeg', [
          '-n',
          '-threads',
          '1',
          '-filter_complex_threads',
          '1',
          '-ss',
          seconds(clip.sourceStart),
          '-t',
          seconds(clip.sourceDuration),
          '-i',
          clip.filePath,
          '-filter_complex',
          '[0:a:0]aformat=channel_layouts=mono,showwavespic=s=512x64:colors=0x66E2D5:draw=full[wave]',
          '-map',
          '[wave]',
          '-frames:v',
          '1',
          waveform
        ]));
      }
    }
    return MediaVisuals(
        thumbnails: List.unmodifiable(thumbnails),
        waveform: waveform,
        sourceStart: clip.sourceStart,
        sourceDuration: clip.sourceDuration);
  }
}
