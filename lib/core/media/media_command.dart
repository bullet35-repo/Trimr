/// Argument boundaries must be preserved by the native bridge (no shell).
class MediaCommand {
  MediaCommand(this.tool, List<String> arguments)
      : arguments = List.unmodifiable(arguments);
  final String tool;
  final List<String> arguments;
}

abstract interface class MediaExecutor {
  /// Return stdout; throw on a nonzero exit code. Implement cancellation and
  /// progress reporting in the platform adapter.
  Future<String> execute(MediaCommand command);
}

abstract interface class CancellableMediaExecutor implements MediaExecutor {
  int get cancellationEpoch;
  Future<void> cancel();
}

class UnconfiguredMediaExecutor implements MediaExecutor {
  @override
  Future<String> execute(MediaCommand command) => Future.error(
        UnimplementedError(
            'Connect an Android/iOS FFmpeg and ffprobe adapter.'),
      );
}

String seconds(Duration value) =>
    (value.inMicroseconds / Duration.microsecondsPerSecond).toStringAsFixed(6);

void validateRange(Duration start, Duration duration) {
  if (start.isNegative || duration <= Duration.zero) {
    throw ArgumentError('Start must be nonnegative and duration positive.');
  }
}
