import '../../timeline/domain/visual_keyframe.dart';
import 'dart:io';
import 'dart:math' as math;

import '../../../core/media/media_command.dart';
import '../../timeline/domain/timeline_state.dart';
import '../../timeline/domain/visual_style.dart';
import '../../transitions/data/gl_timeline_renderer.dart';

class ExportSettings {
  ExportSettings(
      {this.width = 1280, this.height = 720, this.fps = 30, this.bitrateMbps}) {
    if (bitrateMbps != null && (bitrateMbps! < 1 || bitrateMbps! > 100)) {
      throw ArgumentError("Bitrate must be 1–100 Mbps");
    }
    if (width < 16 ||
        width > 4096 ||
        height < 16 ||
        height > 4096 ||
        width.isOdd ||
        height.isOdd ||
        fps < 1 ||
        fps > 60) {
      throw ArgumentError('Use even dimensions from 16 to 4096 and 1–60 fps.');
    }
  }

  final int? bitrateMbps;
  final int width;
  final int height;
  final int fps;
}

/// Renders opaque video layers (higher layer wins) and mixes audible tracks.
/// The last inserted clip wins when two clips occupy the same video layer.
typedef FFmpegService = TimelineExportService;

class TimelineExportService {
  const TimelineExportService(this.executor);
  final MediaExecutor executor;

  /// Fast container conversion for an unchanged source. Rotation metadata is
  /// intentionally preserved: copied pixels have not been physically rotated.
  /// Callers must use render() for trims, scaling, effects or timeline mixing.
  Future<void> remuxUnchanged(String input, String output) async {
    if (File(input).absolute.uri.normalizePath() ==
        File(output).absolute.uri.normalizePath()) {
      throw ArgumentError('Output must differ from input.');
    }
    await executor.execute(MediaCommand('ffmpeg', [
      '-n',
      '-i',
      input,
      '-map',
      '0:v:0',
      '-map',
      '0:a:0?',
      '-c',
      'copy',
      '-map_metadata',
      '0',
      '-movflags',
      '+faststart',
      output,
    ]));
  }

  MediaCommand buildCommand({
    required TimelineState state,
    required String output,
    ExportSettings? settings,
    String encoder = 'libx264',
  }) {
    if (state.clips.any((clip) => clip.glTransition != null)) {
      throw ArgumentError(
          'Use render() to prepare GL Transition frames before composing the project.');
    }
    if (state.clips.isEmpty || output.trim().isEmpty) {
      throw ArgumentError('A nonempty timeline and output path are required.');
    }
    String canonical(String path) {
      final normalized = File(path).absolute.uri.normalizePath().toString();
      return Platform.isWindows ? normalized.toLowerCase() : normalized;
    }

    if (state.clips
        .any((clip) => canonical(clip.filePath) == canonical(output))) {
      throw ArgumentError('The output must differ from every source file.');
    }
    final config = settings ?? ExportSettings();
    final total = seconds(state.duration);
    final args = <String>['-n'];
    for (final clip in state.clips) {
      if (clip.isImage) {
        args.addAll(['-loop', '1', '-framerate', '${config.fps}']);
      }
      // Autorotation is enabled by default. Keep each input declaration
      // explicit and free of optional boolean arguments before -i.
      args.addAll(['-i', clip.filePath]);
    }
    final filters = <String>[
      'color=c=black:s=${config.width}x${config.height}:r=${config.fps}:'
          'd=$total,setsar=1[base]',
      'anullsrc=r=48000:cl=stereo,atrim=duration=$total[silence]',
    ];
    final videos = List.generate(state.clips.length, (index) => index)
        .where((index) => !state.clips[index].isAudio)
        .toList()
      ..sort((a, b) {
        final order =
            state.clips[a].layerIndex.compareTo(state.clips[b].layerIndex);
        return order == 0 ? a.compareTo(b) : order;
      });
    var previous = 'base';
    for (final index in videos) {
      final clip = state.clips[index];
      final style = clip.style;
      final width = math.max(2, (config.width * style.width / 2).round() * 2);
      final height =
          math.max(2, (config.height * style.height / 2).round() * 2);
      final fades = <String>[];
      final effectiveFades = style.fadesFor(clip.duration);
      final fadeIn = effectiveFades.fadeIn.inMicroseconds / 1000000;
      final fadeOut = effectiveFades.fadeOut.inMicroseconds / 1000000;
      if (fadeIn > 0) fades.add('fade=t=in:st=0:d=$fadeIn:alpha=1');
      if (fadeOut > 0) {
        fades.add(
            'fade=t=out:st=${clip.duration.inMicroseconds / 1000000 - fadeOut}:d=$fadeOut:alpha=1');
      }
      final effect = switch (style.effect) {
        ClipEffect.none => 'null',
        ClipEffect.monochrome => 'hue=s=0',
        ClipEffect.sepia =>
          'colorchannelmixer=.393:.769:.189:0:.349:.686:.168:0:.272:.534:.131',
        ClipEffect.vivid => 'eq=contrast=1.1:saturation=1.5',
        ClipEffect.blur => 'boxblur=2:1',
      };
      if (clip.keyframes.isNotEmpty) {
        String expr(double Function(VisualStyle) getter, String time) =>
            keyframeExpression(clip.keyframes, getter,
                '(${seconds(clip.sourceStart)}+($time)*${clip.speed})');
        final w = '${config.width}*(${expr((s) => s.width, 't')})';
        final h = '${config.height}*(${expr((s) => s.height, 't')})';
        final local = '(t-${seconds(clip.timelineStart)})';
        final x =
            '${config.width}*(${expr((s) => s.x, local)})+(${config.width}*(${expr((s) => s.width, local)})-overlay_w)/2';
        final y =
            '${config.height}*(${expr((s) => s.y, local)})+(${config.height}*(${expr((s) => s.height, local)})-overlay_h)/2';
        final alpha = expr((s) => s.opacity, 'T');
        filters.add(
            '[$index:v:0]trim=start=${seconds(clip.sourceStart)}:duration=${seconds(clip.sourceDuration)},'
            'setpts=(PTS-STARTPTS)/${clip.speed},fps=${config.fps},'
            '${switch (style.quarterTurns) {
          1 => 'transpose=1,',
          2 => 'hflip,vflip,',
          3 => 'transpose=2,',
          _ => ''
        }}'
            '${style.flipX ? 'hflip,' : ''}${style.flipY ? 'vflip,' : ''}'
            "scale=w='max(2,trunc(($w)/2)*2)':h='max(2,trunc(($h)/2)*2)':force_original_aspect_ratio=decrease:force_divisible_by=2:eval=frame,"
            '$effect,format=rgba,'
            "geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':a='alpha(X,Y)*($alpha)',"
            '${fades.isEmpty ? '' : '${fades.join(',')},'}'
            'setsar=1,setpts=PTS+${seconds(clip.timelineStart)}/TB[v$index]');
        filters.add(
            "[$previous][v$index]overlay=x='$x':y='$y':eval=frame:eof_action=pass:repeatlast=0:"
            "enable='gte(t,${seconds(clip.timelineStart)})*lt(t,${seconds(clip.timelineEnd)})'[layer$index]");
        previous = 'layer$index';
        continue;
      }
      filters.add(
        '[$index:v:0]trim=start=${seconds(clip.sourceStart)}:'
        'duration=${seconds(clip.sourceDuration)},'
        'setpts=(PTS-STARTPTS)/${clip.speed},fps=${config.fps},'
        '${switch (style.quarterTurns) {
          1 => 'transpose=1,',
          2 => 'hflip,vflip,',
          3 => 'transpose=2,',
          _ => ''
        }}'
        '${style.flipX ? 'hflip,' : ''}${style.flipY ? 'vflip,' : ''}'
        'scale=$width:$height:'
        'force_original_aspect_ratio=${style.fill ? 'increase' : 'decrease'}:force_divisible_by=2,'
        '${style.fill ? 'crop=$width:$height,' : ''}'
        '$effect,format=rgba,'
        'pad=$width:$height:(ow-iw)/2:(oh-ih)/2:${clip.personCutout || clip.isImage || !style.isFullFrame ? 'black@0' : 'black'},'
        'setsar=1,colorchannelmixer=aa=${style.opacity},'
        '${fades.isEmpty ? '' : '${fades.join(',')},'}'
        'setpts=PTS+${seconds(clip.timelineStart)}/TB[v$index]',
      );
      filters.add(
        '[$previous][v$index]overlay=x=${(config.width * style.x).round()}:y=${(config.height * style.y).round()}:eof_action=pass:repeatlast=0:'
        "enable='gte(t,${seconds(clip.timelineStart)})*"
        "lt(t,${seconds(clip.timelineEnd)})'[layer$index]",
      );
      previous = 'layer$index';
    }
    final audioInputs = <String>['[silence]'];
    for (var index = 0; index < state.clips.length; index++) {
      final clip = state.clips[index];
      if (!clip.hasAudio || clip.volume == 0) continue;
      final delay =
          (clip.timelineStart.inMicroseconds * 48000 / 1000000).round();
      filters.add(
        '[$index:a:0]atrim=start=${seconds(clip.sourceStart)}:'
        'duration=${seconds(clip.sourceDuration)},asetpts=PTS-STARTPTS,'
        'aresample=48000:async=1000:first_pts=0,${_tempo(clip.speed)},'
        'aformat=sample_fmts=fltp:channel_layouts=stereo,'
        '${clip.denoise ? 'afftdn=nf=-25,' : ''}'
        '${clip.audioFadeIn > Duration.zero ? 'afade=t=in:d=${seconds(clip.audioFadeIn > clip.duration ? clip.duration : clip.audioFadeIn)},' : ''}'
        '${clip.audioFadeOut > Duration.zero ? 'afade=t=out:st=${seconds(clip.duration - (clip.audioFadeOut > clip.duration ? clip.duration : clip.audioFadeOut))}:d=${seconds(clip.audioFadeOut > clip.duration ? clip.duration : clip.audioFadeOut)},' : ''}'
        'volume=${clip.volume},adelay=delays=${delay}S:all=1[a$index]',
      );
      audioInputs.add('[a$index]');
    }
    filters.add('${audioInputs.join()}amix=inputs=${audioInputs.length}:'
        'duration=longest:dropout_transition=0:normalize=0,'
        'alimiter=level=0:latency=1,atrim=duration=$total[mix]');
    args.addAll([
      '-filter_complex',
      filters.join(';'),
      '-map',
      '[$previous]',
      '-map',
      '[mix]',
      '-t',
      total,
      '-c:v',
      encoder,
      if (encoder == 'libx264') ...['-preset', 'veryfast'],
      if (config.bitrateMbps == null && encoder == 'libx264') ...[
        '-crf',
        '20'
      ] else ...[
        '-b:v',
        '${config.bitrateMbps ?? 8}M'
      ],
      '-pix_fmt',
      'yuv420p',
      '-r',
      '${config.fps}',
      '-c:a',
      'aac',
      '-ar',
      '48000',
      '-b:a',
      '192k',
      '-movflags',
      '+faststart',
      '-map_metadata',
      '-1',
      '-metadata:s:v:0',
      'rotate=0',
      '-fps_mode',
      'cfr',
      '-f',
      'mp4',
      output,
    ]);
    return MediaCommand('ffmpeg', args);
  }

  Future<void> render({
    required TimelineState state,
    required String output,
    ExportSettings? settings,
  }) async {
    PreparedGlTimeline? prepared;
    final cancel = executor is CancellableMediaExecutor
        ? executor as CancellableMediaExecutor
        : null;
    final epoch = cancel?.cancellationEpoch;
    final config = settings ?? ExportSettings();
    try {
      if (state.clips.any((clip) => clip.glTransition != null)) {
        prepared = await GlTimelineRenderer(
          executor,
          renderSource: (snapshot, path) async {
            await executor.execute(
                buildCommand(state: snapshot, output: path, settings: config));
          },
          isCancelled: () =>
              cancel != null && cancel.cancellationEpoch != epoch,
        ).prepare(state, config.width, config.height, config.fps);
      }
      if (cancel != null && cancel.cancellationEpoch != epoch) {
        throw StateError('Render cancelled.');
      }
      final target = File(output);
      if (await target.exists()) throw ArgumentError('Output already exists.');
      final encoder = Platform.isAndroid
          ? 'h264_mediacodec'
          : Platform.isIOS || Platform.isMacOS
              ? 'h264_videotoolbox'
              : 'libx264';
      try {
        await executor.execute(buildCommand(
            state: prepared?.state ?? state,
            output: output,
            settings: config,
            encoder: encoder));
      } catch (_) {
        if (encoder == 'libx264' ||
            (cancel != null && cancel.cancellationEpoch != epoch)) {
          rethrow;
        }
        // Hardware availability depends on both the FFmpeg build and device.
        // Remove only this job's partial output before the software retry.
        if (await target.exists()) await target.delete();
        await executor.execute(buildCommand(
            state: prepared?.state ?? state, output: output, settings: config));
      }
    } finally {
      await prepared?.dispose();
    }
  }

  String _tempo(double speed) {
    final factors = <double>[];
    while (speed > 2) {
      factors.add(2);
      speed /= 2;
    }
    while (speed < .5) {
      factors.add(.5);
      speed /= .5;
    }
    factors.add(speed);
    return factors.map((factor) => 'atempo=$factor').join(',');
  }
}
