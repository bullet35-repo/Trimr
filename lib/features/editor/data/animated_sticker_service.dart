import 'dart:io';
import 'dart:ui' as ui;
import '../../../core/media/media_command.dart';

class AnimatedSticker {
  const AnimatedSticker(this.path, this.duration);
  final String path;
  final Duration duration;
}

/// Decode GIF/animated WebP with Flutter, retaining frame durations and alpha.
class AnimatedStickerService {
  const AnimatedStickerService(this.executor);
  final MediaExecutor executor;
  Future<AnimatedSticker> import(
      String source, Directory media, Directory temporary) async {
    final input = File(source);
    if (await input.length() > 25 * 1024 * 1024) {
      throw ArgumentError('Use a sticker smaller than 25 MB.');
    }
    final codec = await ui.instantiateImageCodec(await input.readAsBytes(),
        targetWidth: 512, allowUpscaling: false);
    final work = await temporary.createTemp('animated_sticker_');
    final epoch = executor is CancellableMediaExecutor
        ? (executor as CancellableMediaExecutor).cancellationEpoch
        : null;
    void check() {
      if (epoch != null &&
          (executor as CancellableMediaExecutor).cancellationEpoch != epoch) {
        throw StateError('Sticker import cancelled.');
      }
    }

    File? output;
    var success = false;
    try {
      if (codec.frameCount < 2 || codec.frameCount > 300) {
        throw ArgumentError('Use an animated image with 2–300 frames.');
      }
      final manifest = StringBuffer();
      var duration = Duration.zero;
      for (var i = 0; i < codec.frameCount; i++) {
        check();
        final frame = await codec.getNextFrame();
        try {
          if (frame.image.height > 1024) {
            throw ArgumentError('Sticker is too tall.');
          }
          final delay = frame.duration < const Duration(milliseconds: 10)
              ? const Duration(milliseconds: 100)
              : frame.duration;
          duration += delay;
          if (duration > const Duration(seconds: 30)) {
            throw ArgumentError('Use an animation shorter than 30 seconds.');
          }
          final png =
              (await frame.image.toByteData(format: ui.ImageByteFormat.png))!;
          final name = 'frame_$i.png';
          await File('${work.path}/$name')
              .writeAsBytes(png.buffer.asUint8List());
          manifest
            ..writeln('file $name')
            ..writeln('duration ${seconds(delay)}');
        } finally {
          frame.image.dispose();
        }
      }
      manifest.writeln('file frame_${codec.frameCount - 1}.png');
      final concat =
          await File('${work.path}/frames.txt').writeAsString('$manifest');
      await media.create(recursive: true);
      output = File(
          '${media.path}/sticker_${DateTime.now().microsecondsSinceEpoch}.mov');
      check();
      await executor.execute(MediaCommand('ffmpeg', [
        '-n',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        concat.path,
        '-t',
        seconds(duration),
        '-vf',
        'fps=30',
        '-an',
        '-c:v',
        'qtrle',
        '-pix_fmt',
        'argb',
        output.path
      ]));
      check();
      success = true;
      return AnimatedSticker(output.path, duration);
    } finally {
      codec.dispose();
      await work.delete(recursive: true);
      if (!success && output != null && await output.exists()) {
        await output.delete();
      }
    }
  }
}
