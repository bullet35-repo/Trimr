import 'dart:convert';

import '../../../core/media/media_command.dart';

class ImportedVideo {
  const ImportedVideo(this.localPath, this.duration, this.hasAudio);
  final String localPath;
  final Duration duration;
  final bool hasAudio;
}

class VideoImportService {
  const VideoImportService(this.executor);
  final MediaExecutor executor;

  /// The picker adapter must first copy content:// / Photos assets to an
  /// app-owned local path. Import probes metadata without transcoding.
  Future<ImportedVideo> importLocalVideo(String path) =>
      _probe(path, audio: false);
  Future<ImportedVideo> importLocalAudio(String path) =>
      _probe(path, audio: true);

  Future<ImportedVideo> _probe(String path, {required bool audio}) async {
    final output = await executor.execute(
      MediaCommand('ffprobe', [
        '-v',
        'error',
        '-show_format',
        '-show_streams',
        '-of',
        'json',
        path,
      ]),
    );
    final json = jsonDecode(output) as Map<String, dynamic>;
    final streams = (json['streams'] as List).cast<Map<String, dynamic>>();
    if (!streams
        .any((stream) => stream['codec_type'] == (audio ? 'audio' : 'video'))) {
      throw FormatException(
          'The selected asset has no ${audio ? 'audio' : 'video'} stream.');
    }
    final duration = double.tryParse('${json['format']?['duration']}');
    if (duration == null || !duration.isFinite || duration <= 0) {
      throw FormatException('A finite video duration is required.');
    }
    return ImportedVideo(
      path,
      Duration(microseconds: (duration * 1000000).round()),
      streams.any((stream) => stream['codec_type'] == 'audio'),
    );
  }
}
