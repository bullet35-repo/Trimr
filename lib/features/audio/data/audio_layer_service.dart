import '../../../core/media/media_command.dart';

class AudioLayer {
  AudioLayer({
    required this.path,
    required this.duration,
    this.sourceStart = Duration.zero,
    this.timelineStart = Duration.zero,
    this.gain = 1,
  }) {
    validateRange(sourceStart, duration);
    if (timelineStart.isNegative || !gain.isFinite || gain < 0) {
      throw ArgumentError('Invalid audio placement or gain.');
    }
  }
  final String path;
  final Duration sourceStart;
  final Duration timelineStart;
  final Duration duration;
  final double gain;
}

class AudioLayerService {
  const AudioLayerService(this.executor);
  final MediaExecutor executor;

  /// Renders standalone audio; include original video audio as a layer if wanted.
  MediaCommand buildCommand({
    required List<AudioLayer> layers,
    required String output,
    required Duration projectDuration,
  }) {
    validateRange(Duration.zero, projectDuration);
    if (layers.isEmpty) throw ArgumentError('At least one layer is required.');
    if (layers.any((layer) => layer.path == output)) {
      throw ArgumentError('Use a distinct output path.');
    }
    final args = <String>['-n'];
    final filters = <String>[];
    for (var i = 0; i < layers.length; i++) {
      final layer = layers[i];
      args.addAll(['-i', layer.path]);
      final delaySamples =
          (layer.timelineStart.inMicroseconds * 48000 / 1000000).round();
      filters.add(
        '[$i:a:0]atrim=start=${seconds(layer.sourceStart)}:'
        'duration=${seconds(layer.duration)},asetpts=PTS-STARTPTS,'
        'aresample=48000,aformat=channel_layouts=stereo,'
        'volume=${layer.gain},adelay=delays=${delaySamples}S:all=1[a$i]',
      );
    }
    final inputs = List.generate(layers.length, (i) => '[a$i]').join();
    filters.add(
      '${inputs}amix=inputs=${layers.length}:duration=longest:'
      'dropout_transition=0:normalize=1,apad,'
      'atrim=duration=${seconds(projectDuration)}[mix]',
    );
    args.addAll([
      '-filter_complex',
      filters.join(';'),
      '-map',
      '[mix]',
      '-c:a',
      'aac',
      '-ar',
      '48000',
      output,
    ]);
    return MediaCommand('ffmpeg', args);
  }

  Future<void> stack({
    required List<AudioLayer> layers,
    required String output,
    required Duration projectDuration,
  }) async {
    await executor.execute(
      buildCommand(
        layers: layers,
        output: output,
        projectDuration: projectDuration,
      ),
    );
  }
}
