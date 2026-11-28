import 'dart:async';
import 'dart:convert';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/session.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'media_command.dart';

class MediaExecutionException implements Exception {
  const MediaExecutionException(this.message,
      {this.cancelled = false, this.details = ''});
  final String message;
  final String details;
  final bool cancelled;
  @override
  String toString() => message;

  static String summarize(String output) {
    final lines = output
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final errors = lines
        .where((line) => RegExp(
                r'error|invalid|failed|not found|no such|unable|cannot|unrecognized|could not|unsupported',
                caseSensitive: false)
            .hasMatch(line))
        .toList();
    final useful = errors.isNotEmpty ? errors : lines;
    return useful.isEmpty
        ? 'FFmpeg returned no diagnostic details.'
        : useful.skip(useful.length > 6 ? useful.length - 6 : 0).join('\n');
  }
}

/// Injectable native boundary for tests or alternative native integrations.
typedef NativeMediaStarter = Future<Session> Function(
  MediaCommand command,
  Future<void> Function(Session) onComplete,
  void Function(Duration) onProgress,
);

/// One native session at a time per executor. No shell string interpolation.
class FFmpegExecutor implements CancellableMediaExecutor {
  int _cancellationEpoch = 0;
  @override
  int get cancellationEpoch => _cancellationEpoch;
  FFmpegExecutor({NativeMediaStarter? start}) : _start = start ?? _startNative;
  final NativeMediaStarter _start;

  static Future<Session> _startNative(
      MediaCommand command,
      Future<void> Function(Session) complete,
      void Function(Duration) progress) async {
    if (command.tool == 'ffprobe') {
      return FFprobeKit.executeWithArgumentsAsync(command.arguments, complete);
    }
    return FFmpegKit.executeWithArgumentsAsync(
        command.arguments,
        complete,
        null,
        (statistics) => progress(Duration(milliseconds: statistics.getTime())));
  }

  final _progress = StreamController<Duration>.broadcast();
  Stream<Duration> get progress => _progress.stream;
  Session? _session;
  bool _busy = false;
  bool _cancelRequested = false;
  bool _disposed = false;

  @override
  Future<String> execute(MediaCommand command) async {
    if (_disposed) throw StateError('Executor is disposed.');
    if (_busy) throw StateError('Another media job is running.');
    if (command.tool != 'ffmpeg' && command.tool != 'ffprobe') {
      throw ArgumentError('Unsupported media tool: ${command.tool}');
    }
    _busy = true;
    _cancelRequested = false;
    final result = Completer<String>();
    Future<void> complete(Session session) async {
      try {
        final code = await session.getReturnCode();
        final output = await session.getOutput() ?? '';
        if (_cancelRequested || ReturnCode.isCancel(code)) {
          throw const MediaExecutionException('Media job cancelled.',
              cancelled: true);
        }
        if (!ReturnCode.isSuccess(code)) {
          throw MediaExecutionException(
              'Media job failed ($code):\n${MediaExecutionException.summarize(output)}',
              details:
                  '$output\n\nTool: ${command.tool}\nArguments (JSON):\n${jsonEncode(command.arguments)}');
        }
        result.complete(output);
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    }

    try {
      _session = await _start(command, complete, (time) {
        if (!_disposed) _progress.add(time);
      });
      if (_cancelRequested) await _session!.cancel();
      return await result.future;
    } finally {
      _session = null;
      _busy = false;
    }
  }

  @override
  Future<void> cancel() async {
    _cancellationEpoch++;
    if (!_busy) return;
    _cancelRequested = true;
    await _session?.cancel();
  }

  Future<void> dispose() async {
    _disposed = true;
    await cancel();
    await _progress.close();
  }
}
