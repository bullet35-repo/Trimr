import '../../../core/media/media_command.dart';

class ClipCutService {
  const ClipCutService(this.executor);
  final MediaExecutor executor;

  MediaCommand buildCommand({
    required String input,
    required String output,
    required Duration start,
    required Duration duration,
  }) {
    validateRange(start, duration);
    if (input == output) throw ArgumentError('Use a distinct output path.');
    // Decode and re-encode for accurate cuts; stream copy is keyframe-bound.
    return MediaCommand('ffmpeg', [
      '-n',
      '-i',
      input,
      '-ss',
      seconds(start),
      '-t',
      seconds(duration),
      '-map',
      '0:v:0',
      '-map',
      '0:a:0?',
      '-c:v',
      'libx264',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      'aac',
      '-movflags',
      '+faststart',
      output,
    ]);
  }

  Future<void> cut({
    required String input,
    required String output,
    required Duration start,
    required Duration duration,
  }) async {
    await executor.execute(
      buildCommand(
        input: input,
        output: output,
        start: start,
        duration: duration,
      ),
    );
  }
}
