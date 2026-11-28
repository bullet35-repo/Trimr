import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import '../../../core/media/media_command.dart';
import '../../timeline/domain/video_clip.dart';

/// Processes copies; source timestamps, animation and speed remain unchanged.
class SubjectProcessingService {
  const SubjectProcessingService(this.executor);
  final CancellableMediaExecutor executor;

  /// Boundary keys are evaluated before rebasing, retaining interpolation even
  /// when the original bounding keys lie outside the processed source range.
  static VideoClip applyCutout(VideoClip clip, String path) {
    final keys = <Duration, VisualKeyframe>{};
    for (final key in clip.keyframes) {
      final us = (key.sourceTime - clip.sourceStart)
          .inMicroseconds
          .clamp(0, clip.sourceDuration.inMicroseconds);
      final source = Duration(microseconds: us);
      keys[source] =
          VisualKeyframe(source, clip.styleAt(source * (1 / clip.speed)));
    }
    return clip.copyWith(
        filePath: path,
        personCutout: true,
        sourceStart: Duration.zero,
        sourceLimit: clip.sourceDuration,
        keyframes: keys.values.toList());
  }

  static const voiceFilter =
      'highpass=f=85,lowpass=f=10000,afftdn=nr=18:nf=-35:tn=1,'
      'agate=threshold=0.012:ratio=2:attack=15:release=200';

  static MediaCommand voiceCommand(
          VideoClip clip, String output, String modelPath) =>
      MediaCommand('ffmpeg', [
        '-n',
        '-i',
        clip.filePath,
        '-t',
        seconds(clip.sourceEnd),
        if (!clip.isAudio) ...[
          '-map',
          '0:v:0',
          '-c:v',
          Platform.isIOS && !clip.personCutout ? 'libx264' : 'copy',
          if (Platform.isIOS && !clip.personCutout) ...['-pix_fmt', 'yuv420p'],
        ],
        '-map',
        '0:a:0',
        '-af',
        "aresample=48000,arnndn=m='${modelPath.replaceAll('\\', '/').replaceAll(':', r'\:').replaceAll("'", r"'\''")}':mix=0.9,$voiceFilter",
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        output,
      ]);

  Future<String> cleanVoice(VideoClip clip, Directory media) async {
    if (!clip.hasAudio || clip.isImage) {
      throw ArgumentError('Select a clip containing audio.');
    }
    final extension = clip.isAudio
        ? 'm4a'
        : clip.personCutout
            ? 'mov'
            : Platform.isIOS
                ? 'mp4'
                : 'mkv';
    final output = File(
        '${media.path}/voice_${DateTime.now().microsecondsSinceEpoch}.$extension');
    final epoch = executor.cancellationEpoch;
    final work = await media.createTemp('voice_model_');
    try {
      final data = await rootBundle.load('assets/audio/bd.rnnn');
      final model = await File('${work.path}/bd.rnnn').writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      if (executor.cancellationEpoch != epoch) {
        throw StateError('Voice cleanup cancelled.');
      }
      await executor.execute(voiceCommand(clip, output.path, model.path));
      if (executor.cancellationEpoch != epoch) {
        throw StateError('Voice cleanup cancelled.');
      }
      return output.path;
    } catch (_) {
      if (await output.exists()) await output.delete();
      rethrow;
    } finally {
      await work.delete(recursive: true);
    }
  }

  /// Soft confidence edges retain hair detail rather than a binary cutout.
  static Uint8List maskPixels(List<double> confidence) {
    final bytes = Uint8List(confidence.length * 4);
    for (var i = 0; i < confidence.length; i++) {
      final t = ((confidence[i] - .2) / .6).clamp(0.0, 1.0);
      final value = (t * t * (3 - 2 * t) * 255).round();
      bytes[i * 4] = value;
      bytes[i * 4 + 1] = value;
      bytes[i * 4 + 2] = value;
      bytes[i * 4 + 3] = 255;
    }
    return bytes;
  }

  Future<String> removeBackground(VideoClip clip, Directory media,
      Directory temporary, void Function(double) progress) async {
    if ((!Platform.isAndroid && !Platform.isIOS) ||
        clip.isAudio ||
        clip.isImage ||
        clip.personCutout) {
      throw ArgumentError('Select an unprocessed video on Android or iOS.');
    }
    final epoch = executor.cancellationEpoch;
    void check() {
      if (executor.cancellationEpoch != epoch) {
        throw StateError('Background removal cancelled.');
      }
    }

    final work = await temporary.createTemp('person_cutout_');
    final output = File(
        '${media.path}/person_${DateTime.now().microsecondsSinceEpoch}.mov');
    final segmenter = SelfieSegmenter(enableRawSizeMask: true);
    var success = false;
    try {
      // Batches bound decoded-frame disk use. Compressed masks are retained for
      // the final encode. Original colour video keeps its native frame cadence.
      const fps = 12;
      final count = (clip.sourceDuration.inMicroseconds * fps / 1000000).ceil();
      var written = 0;
      for (var start = 0; start < count; start += 24) {
        check();
        final batch = await Directory('${work.path}/batch').create();
        await executor.execute(MediaCommand('ffmpeg', [
          '-n',
          '-ss',
          seconds(clip.sourceStart +
              Duration(microseconds: (start * 1000000 / fps).round())),
          '-i',
          clip.filePath,
          '-t',
          ((count - start).clamp(1, 24) / fps).toStringAsFixed(6),
          '-vf',
          'fps=$fps,scale=512:512:force_original_aspect_ratio=decrease',
          '-an',
          '${batch.path}/%06d.jpg',
        ]));
        final frames =
            await batch.list().where((f) => f is File).cast<File>().toList();
        frames.sort((a, b) => a.path.compareTo(b.path));
        if (frames.isEmpty) break;
        for (final frame in frames) {
          check();
          final mask =
              await segmenter.processImage(InputImage.fromFilePath(frame.path));
          check();
          if (mask == null ||
              mask.confidences.length != mask.width * mask.height) {
            throw StateError('Unable to detect the person mask.');
          }
          final ready = Completer<ui.Image>();
          ui.decodeImageFromPixels(maskPixels(mask.confidences), mask.width,
              mask.height, ui.PixelFormat.rgba8888, ready.complete);
          final image = await ready.future;
          try {
            final png =
                (await image.toByteData(format: ui.ImageByteFormat.png))!;
            await File(
                    '${work.path}/mask_${written.toString().padLeft(8, '0')}.png')
                .writeAsBytes(png.buffer
                    .asUint8List(png.offsetInBytes, png.lengthInBytes));
          } finally {
            image.dispose();
          }
          written++;
          progress((written / count * .85).clamp(0, .85));
          await frame.delete();
        }
        await batch.delete();
      }
      check();
      if (written == 0) throw StateError('No video frames could be decoded.');
      // Scale colour and mask to the same display geometry, preserving alpha.
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-ss',
        seconds(clip.sourceStart),
        '-i',
        clip.filePath,
        '-framerate',
        '$fps',
        '-i',
        '${work.path}/mask_%08d.png',
        '-filter_complex',
        '[0:v]scale=720:720:force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1,split[color][size];'
            '[1:v]format=gray[mask];[mask][size]scale2ref[alpha][unused];'
            '[unused]nullsink;[color][alpha]alphamerge[cutout]',
        '-map',
        '[cutout]',
        if (clip.hasAudio) ...['-map', '0:a:0', '-c:a', 'aac'],
        '-t',
        seconds(clip.sourceDuration),
        '-c:v',
        'qtrle',
        '-pix_fmt',
        'argb',
        output.path,
      ]));
      check();
      progress(1);
      success = true;
      return output.path;
    } finally {
      try {
        await segmenter.close();
      } finally {
        await work.delete(recursive: true);
        if (!success && await output.exists()) await output.delete();
      }
    }
  }
}
