import 'dart:async';
import 'package:ffmpeg_kit_flutter_new/session.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/core/media/ffmpeg_executor.dart';
import 'package:trimr/core/media/media_command.dart';

class _Session implements Session {
  _Session(this.code, this.output);
  final int code;
  final String output;
  bool cancelled = false;
  @override
  Future<ReturnCode?> getReturnCode() async => ReturnCode(code);
  @override
  Future<String?> getOutput() async => output;
  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('failure summary exposes errors instead of the FFmpeg banner', () {
    final text = 'ffmpeg version n8.1.2\nCopyright FFmpeg\n'
        'Unable to choose an output format for 1\nError opening output file 1.\n';
    final summary = MediaExecutionException.summarize(text);
    expect(summary, contains('Error opening output file'));
    expect(summary, isNot(contains('Copyright')));
  });
  test('preserves argument boundaries, emits progress and returns probe output',
      () async {
    final command = MediaCommand('ffprobe', ['-i', '/path with spaces/a.mp4']);
    final session = _Session(0, '{"streams":[]}');
    final executor = FFmpegExecutor(start: (received, done, progress) async {
      expect(received.arguments, command.arguments);
      progress(const Duration(seconds: 1));
      scheduleMicrotask(() => done(session));
      return session;
    });
    final progress =
        expectLater(executor.progress, emits(const Duration(seconds: 1)));
    expect(await executor.execute(command), '{"streams":[]}');
    await progress;
    await executor.dispose();
  });

  test('nonzero native codes throw with diagnostics', () async {
    final executor = FFmpegExecutor(start: (command, done, progress) async {
      final session = _Session(1, 'invalid codec');
      scheduleMicrotask(() => done(session));
      return session;
    });
    await expectLater(
        executor.execute(MediaCommand('ffmpeg', [])),
        throwsA(isA<MediaExecutionException>().having(
            (e) => e.message, 'diagnostic', contains('invalid codec'))));
    await executor.dispose();
  });

  test('cancels startup race and rejects concurrent jobs', () async {
    final started = Completer<Session>();
    late Future<void> Function(Session) complete;
    final executor = FFmpegExecutor(start: (command, done, progress) {
      complete = done;
      return started.future;
    });
    final job = executor.execute(MediaCommand('ffmpeg', []));
    final failure = expectLater(
        job,
        throwsA(isA<MediaExecutionException>()
            .having((e) => e.cancelled, 'cancelled', true)));
    await expectLater(
        executor.execute(MediaCommand('ffprobe', [])), throwsStateError);
    await executor.cancel();
    final session = _Session(255, 'cancelled');
    started.complete(session);
    await Future<void>.delayed(Duration.zero);
    expect(session.cancelled, isTrue);
    await complete(session);
    await failure;
    await executor.dispose();
    await expectLater(
        executor.execute(MediaCommand('ffmpeg', [])), throwsStateError);
  });
}
