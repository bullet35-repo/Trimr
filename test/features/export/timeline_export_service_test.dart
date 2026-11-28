import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/core/media/media_command.dart';
import 'package:trimr/features/export/data/timeline_export_service.dart';
import 'package:trimr/features/timeline/domain/timeline_state.dart';
import 'package:trimr/features/timeline/domain/video_clip.dart';

class RecordingExecutor implements MediaExecutor {
  MediaCommand? command;
  @override
  Future<String> execute(MediaCommand value) async {
    command = value;
    return '';
  }
}

void main() {
  late RecordingExecutor executor;
  late TimelineExportService service;
  setUp(() {
    executor = RecordingExecutor();
    service = TimelineExportService(executor);
  });
  VideoClip clip(String id,
          {int layer = 0,
          bool audio = false,
          bool hasAudio = true,
          double speed = 1,
          double volume = 1}) =>
      VideoClip(
        id: id,
        filePath: '/media/$id.mp4',
        timelineStart: const Duration(seconds: 2),
        sourceStart: const Duration(seconds: 1),
        duration: const Duration(seconds: 3),
        layerIndex: layer,
        isAudio: audio,
        hasAudio: hasAudio,
        speed: speed,
        volume: volume,
      );
  String graph(MediaCommand command) =>
      command.arguments[command.arguments.indexOf('-filter_complex') + 1];

  test('renders gaps, source trims and deterministic layer ordering', () {
    final command = service.buildCommand(
        state: TimelineState(clips: [
          clip('upper', layer: 2),
          clip('lower'),
          clip('later', layer: 2),
        ]),
        output: '/out.mp4');
    final filters = graph(command);
    expect(filters, contains('d=5.000000'));
    expect(filters, contains('trim=start=1.000000:duration=3.000000'));
    expect(filters.indexOf('[base][v1]'),
        lessThan(filters.indexOf('[layer1][v0]')));
    expect(filters, contains('[layer0][v2]'));
    expect(filters, contains('repeatlast=0'));
    expect(filters, contains('lt(t,5.000000)'));
    expect(command.arguments.first, '-n');
    expect(command.arguments,
        containsAll(['libx264', 'yuv420p', 'aac', '+faststart']));
  });
  test('retimes video and audio source ranges and preserves mixing gains', () {
    final filters = graph(service.buildCommand(
        state: TimelineState(clips: [
          clip('fast', speed: 4, volume: .5),
          clip('slow', audio: true, speed: .25),
          clip('silent', hasAudio: false),
          clip('muted', volume: 0),
        ]),
        output: '/out.mp4'));
    expect(filters, contains('duration=12.000000'));
    expect(filters, contains('setpts=(PTS-STARTPTS)/4.0'));
    expect(filters, contains('atempo=2.0,atempo=2.0'));
    expect(filters, contains('atempo=0.5,atempo=0.5'));
    expect(filters, contains('volume=0.5,adelay=delays=96000S:all=1'));
    expect(filters, contains('amix=inputs=3'));
    expect(filters, contains('normalize=0,alimiter'));
    expect(filters, isNot(contains('[2:a:0]')));
    expect(filters, isNot(contains('[3:a:0]')));
    expect(filters, isNot(contains('[1:v:0]')));
  });
  test('audio-only projects map a black video canvas', () async {
    await service.render(
        state: TimelineState(clips: [clip('music', audio: true)]),
        output: '/out.mp4',
        settings: ExportSettings(width: 720, height: 1280, fps: 24));
    final command = executor.command!;
    expect(graph(command), contains('s=720x1280:r=24'));
    expect(graph(command), isNot(contains('overlay=')));
    expect(command.arguments, contains('[base]'));
  });
  test('rejects invalid project, settings and aliased output source path', () {
    expect(
        () => service.buildCommand(state: TimelineState(), output: '/out.mp4'),
        throwsArgumentError);
    expect(() => ExportSettings(width: 721), throwsArgumentError);
    expect(() => ExportSettings(fps: 0), throwsArgumentError);
    expect(
        () => service.buildCommand(
            state: TimelineState(clips: [clip('x')]),
            output: '/media/sub/../x.mp4'),
        throwsArgumentError);
  });
}
