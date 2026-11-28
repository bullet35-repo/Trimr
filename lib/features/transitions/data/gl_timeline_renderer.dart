import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:path_provider/path_provider.dart';
import '../../../core/media/media_command.dart';
import '../../timeline/domain/timeline_state.dart';
import '../../timeline/domain/video_clip.dart';
import 'gl_shader_renderer.dart';

class PreparedGlTimeline {
  PreparedGlTimeline(this.state, this.workspace, this.root);
  final TimelineState state;
  final Directory workspace, root;
  Future<void> dispose() async {
    final parent = await root.resolveSymbolicLinks();
    final target = await workspace.resolveSymbolicLinks();
    if (!target.startsWith('$parent${Platform.pathSeparator}')) {
      throw StateError('Transition workspace escaped its temporary root.');
    }
    await workspace.delete(recursive: true);
  }
}

/// Bakes moving source frames through GL shaders, then lets FFmpeg composite
/// the resulting transition patch with the remaining tracks and original audio.
class GlTimelineRenderer {
  GlTimelineRenderer(this.executor,
      {required this.renderSource, required this.isCancelled});
  final MediaExecutor executor;
  final Future<void> Function(TimelineState state, String output) renderSource;
  final bool Function() isCancelled;
  void _check() {
    if (isCancelled()) throw StateError('Transition render cancelled.');
  }

  Future<PreparedGlTimeline> prepare(
      TimelineState state, int width, int height, int fps) async {
    final root = await getTemporaryDirectory();
    final directory = await root.createTemp('trimr_gl_');
    final prepared = PreparedGlTimeline(state, directory, root);
    try {
      final patches = <String, VideoClip>{};
      for (final incoming
          in state.clips.where((clip) => clip.glTransition != null)) {
        _check();
        if (!state.isGlTransitionValid(incoming)) {
          throw ArgumentError(
              'GL transition boundaries changed. Reapply the transition.');
        }
        final spec = incoming.glTransition!;
        final outgoing =
            state.clips.firstWhere((clip) => clip.id == spec.fromClipId);
        final work =
            await Directory('${directory.path}/${patches.length}').create();
        final fromPath = '${work.path}/from.mp4',
            toPath = '${work.path}/to.mp4';
        VideoClip segment(VideoClip clip, Duration local) => clip.copyWith(
            timelineStart: Duration.zero,
            sourceStart: clip.sourceStart + local * clip.speed,
            duration: spec.duration,
            layerIndex: 0,
            clearGlTransition: true,
            style: clip.style
                .copyWith(fadeIn: Duration.zero, fadeOut: Duration.zero));
        await renderSource(
            TimelineState(clips: [
              segment(outgoing, incoming.timelineStart - outgoing.timelineStart)
            ]),
            fromPath);
        _check();
        await renderSource(
            TimelineState(clips: [segment(incoming, Duration.zero)]), toPath);
        _check();
        final count =
            math.max(1, (spec.duration.inMicroseconds / 1000000 * fps).ceil());
        for (final source in [('from', fromPath), ('to', toPath)]) {
          await executor.execute(MediaCommand('ffmpeg', [
            '-n',
            '-i',
            source.$2,
            '-vf',
            'fps=$fps',
            '-frames:v',
            '$count',
            '-start_number',
            '0',
            '${work.path}/${source.$1}_%06d.png'
          ]));
          _check();
        }
        final program = await GlShaderRenderer.program(spec.type);
        for (var frame = 0; frame < count; frame++) {
          _check();
          final number = frame.toString().padLeft(6, '0');
          final from =
              await GlShaderRenderer.decode('${work.path}/from_$number.png');
          ui.Image? to, rendered;
          try {
            to = await GlShaderRenderer.decode('${work.path}/to_$number.png');
            rendered = await GlShaderRenderer.frame(program, from, to, width,
                height, count == 1 ? 1 : frame / (count - 1),
                strength: spec.strength);
            final png =
                await rendered.toByteData(format: ui.ImageByteFormat.png);
            if (png == null) {
              throw StateError('Could not encode transition frame.');
            }
            await File('${work.path}/out_$number.png')
                .writeAsBytes(png.buffer.asUint8List());
          } finally {
            from.dispose();
            to?.dispose();
            rendered?.dispose();
          }
          await Future<void>.delayed(Duration.zero);
        }
        _check();
        final patch = '${work.path}/transition.mp4';
        await executor.execute(MediaCommand('ffmpeg', [
          '-n',
          '-framerate',
          '$fps',
          '-start_number',
          '0',
          '-i',
          '${work.path}/out_%06d.png',
          '-an',
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-pix_fmt',
          'yuv420p',
          patch
        ]));
        patches[incoming.id] = VideoClip(
            id: '_gl_patch_${incoming.id}',
            filePath: patch,
            timelineStart: incoming.timelineStart,
            duration: spec.duration,
            layerIndex: incoming.layerIndex,
            hasAudio: false);
      }
      _check();
      return PreparedGlTimeline(
          TimelineState(clips: [
            for (final clip in state.clips) ...[
              clip.copyWith(clearGlTransition: true),
              if (patches.containsKey(clip.id)) patches[clip.id]!,
            ]
          ], playheadPosition: state.playheadPosition),
          directory,
          root);
    } catch (_) {
      await prepared.dispose();
      rethrow;
    }
  }
}
