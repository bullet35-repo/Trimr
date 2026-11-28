import 'project_output.dart';
export 'project_output.dart';
import 'video_clip.dart';
import '../../transitions/domain/gl_transition.dart';

/// Immutable timeline snapshot. Operations return a new validated snapshot,
/// making previous snapshots suitable for undo/redo.
///
/// Overlaps are allowed, including within a layer. The rendering/compositing
/// policy can resolve these separately. The playhead may sit beyond the end.
class TimelineState {
  TimelineState({
    List<VideoClip> clips = const [],
    this.playheadPosition = Duration.zero,
    this.output = const ProjectOutput(),
    this.canvasWidth = 16,
    this.canvasHeight = 9,
  }) : clips = List<VideoClip>.unmodifiable(clips) {
    output.validate();
    if (canvasWidth < 1 ||
        canvasHeight < 1 ||
        canvasWidth > 4096 ||
        canvasHeight > 4096) {
      throw ArgumentError("Invalid canvas dimensions");
    }
    if (playheadPosition.isNegative) {
      throw ArgumentError.value(playheadPosition, 'playheadPosition');
    }
    final ids = <String>{};
    for (final clip in this.clips) {
      if (!ids.add(clip.id)) {
        throw ArgumentError('Duplicate clip id: ${clip.id}');
      }
    }
  }

  final ProjectOutput output;
  final int canvasWidth, canvasHeight;
  double get aspectRatio => canvasWidth / canvasHeight;
  final List<VideoClip> clips;
  final Duration playheadPosition;

  TimelineState moveClip(String id, Duration start, int layerIndex) {
    if (!clips.any((clip) => clip.id == id)) {
      throw ArgumentError.value(id, 'id', 'Unknown clip');
    }
    return TimelineState(
      output: output,
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      playheadPosition: playheadPosition,
      clips: clips
          .map((clip) => clip.id != id
              ? clip
              : clip.copyWith(
                  timelineStart: start,
                  layerIndex: layerIndex,
                ))
          .toList(),
    );
  }

  /// A user drop reserves its destination; displaced clips keep their timing
  /// and move to the first free layer of the same media kind.
  TimelineState moveClipResolvingCollisions(
      String id, Duration start, int layerIndex) {
    final moved = moveClip(id, start, layerIndex);
    final dragged = moved.clips.firstWhere((c) => c.id == id);
    final placed = <VideoClip>[dragged];
    for (final clip in moved.clips.where((c) => c.id != id)) {
      var layer = clip.layerIndex;
      while (placed.any((c) =>
          c.isAudio == clip.isAudio &&
          c.layerIndex == layer &&
          c.timelineStart < clip.timelineEnd &&
          clip.timelineStart < c.timelineEnd)) {
        layer++;
      }
      placed.add(clip.copyWith(layerIndex: layer));
    }
    final byId = {for (final c in placed) c.id: c};
    return TimelineState(
        clips: moved.clips.map((c) => byId[c.id]!).toList(),
        playheadPosition: playheadPosition,
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight);
  }

  Duration get duration => clips.fold(Duration.zero,
      (end, clip) => clip.timelineEnd > end ? clip.timelineEnd : end);

  TimelineState addClip(VideoClip clip) => TimelineState(
        clips: [...clips, clip],
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: playheadPosition,
      );

  /// Trims are relative to the clip's current edges, not the source origin.
  /// Unknown ids throw before any state is changed.
  TimelineState trimClip(
    String id, {
    Duration trimStart = Duration.zero,
    Duration trimEnd = Duration.zero,
  }) {
    final index = clips.indexWhere((clip) => clip.id == id);
    if (index < 0) throw ArgumentError.value(id, 'id', 'Unknown clip');
    final updated = List<VideoClip>.of(clips);
    updated[index] = updated[index].trim(
      trimStart: trimStart,
      trimEnd: trimEnd,
    );
    return TimelineState(
        clips: updated,
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: playheadPosition);
  }

  /// Idempotent removal makes repeated delete actions safe.
  TimelineState removeClip(String id) {
    if (!clips.any((clip) => clip.id == id)) return this;
    return TimelineState(
      clips: clips.where((clip) => clip.id != id).toList(),
      output: output,
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      playheadPosition: playheadPosition,
    );
  }

  TimelineState seek(Duration position) => TimelineState(
        clips: clips,
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: position,
      );

  TimelineState replaceClip(VideoClip clip) {
    if (!clips.any((item) => item.id == clip.id)) {
      throw ArgumentError('Unknown clip: ${clip.id}');
    }
    return TimelineState(
        clips: [
          for (final item in clips)
            if (item.id == clip.id) clip else item
        ],
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: playheadPosition);
  }

  TimelineState splitClip(String id, Duration position, String newId) {
    final clip = clips.firstWhere((clip) => clip.id == id,
        orElse: () => throw ArgumentError('Unknown clip: $id'));
    if (position <= clip.timelineStart ||
        position >= clip.timelineEnd ||
        clips.any((clip) => clip.id == newId)) {
      throw ArgumentError('Split must fall inside the clip and use a new id.');
    }
    final leftDuration = position - clip.timelineStart;
    final right = clip.copyWith(
        id: newId,
        timelineStart: position,
        sourceStart: clip.sourceStart + leftDuration * clip.speed,
        duration: clip.duration - leftDuration);
    return TimelineState(
        clips: [
          for (final item in clips)
            if (item.id == id) ...[
              clip.copyWith(duration: leftDuration),
              right
            ] else
              item
        ],
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: playheadPosition);
  }

  TimelineState changeSpeed(String id, double speed) {
    final clip = clips.firstWhere((clip) => clip.id == id,
        orElse: () => throw ArgumentError('Unknown clip: $id'));
    if (!speed.isFinite || speed < 0.25 || speed > 4) {
      throw ArgumentError('Speed must be between 0.25 and 4.');
    }
    return replaceClip(clip.copyWith(
        speed: speed,
        duration: Duration(
            microseconds:
                (clip.sourceDuration.inMicroseconds / speed).round())));
  }

  /// Overlap the incoming clip with its adjacent predecessor and fade it in.
  /// Existing source intervals and other placements are preserved.
  TimelineState dissolveInto(String id, Duration overlap) {
    final incoming = clips.firstWhere((clip) => clip.id == id,
        orElse: () => throw ArgumentError('Unknown clip'));
    if (incoming.keyframes.isNotEmpty ||
        incoming.isAudio ||
        overlap <= Duration.zero ||
        overlap >= incoming.duration) {
      throw ArgumentError('Choose a visual clip longer than the transition.');
    }
    final previous = clips
        .where((clip) =>
            clip.id != id &&
            !clip.isAudio &&
            clip.layerIndex == incoming.layerIndex &&
            clip.timelineEnd == incoming.timelineStart)
        .toList();
    if (previous.isEmpty || previous.last.duration <= overlap) {
      throw ArgumentError(
          'Dissolve needs an adjacent preceding clip on the same layer.');
    }
    final before = previous.last;
    final updated = incoming.copyWith(
        timelineStart: incoming.timelineStart - overlap,
        style: incoming.style.copyWith(fadeIn: overlap));
    // Incoming must be drawn after the preceding clip even if previously reordered.
    final ordered = List<VideoClip>.of(clips)
      ..removeWhere((clip) => clip.id == id);
    ordered.insert(
        ordered.indexWhere((clip) => clip.id == before.id) + 1, updated);
    return TimelineState(
        clips: ordered,
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: playheadPosition);
  }

  TimelineState applyGlTransition(
      String id, GlTransitionType type, Duration duration,
      {double strength = 1}) {
    final incoming = clips.firstWhere((clip) => clip.id == id,
        orElse: () => throw ArgumentError('Unknown incoming clip.'));
    final clean = incoming.glTransition == null ? this : removeGlTransition(id);
    if (incoming.glTransition != null) {
      return clean.applyGlTransition(id, type, duration, strength: strength);
    }
    final candidates = clips
        .where((clip) =>
            clip.id != id &&
            !clip.isAudio &&
            clip.layerIndex == incoming.layerIndex &&
            (clip.timelineEnd == incoming.timelineStart ||
                (incoming.style.fadeIn > Duration.zero &&
                    clip.timelineEnd ==
                        incoming.timelineStart + incoming.style.fadeIn)))
        .toList();
    if (incoming.keyframes.isNotEmpty ||
        incoming.isAudio ||
        !incoming.style.isFullFrame ||
        incoming.style.opacity != 1 ||
        candidates.isEmpty ||
        incoming.duration <= duration) {
      throw ArgumentError(
          'GL transitions need adjacent full-frame clips on the same layer, longer than the transition.');
    }
    final previous = candidates.last;
    if (previous.keyframes.isNotEmpty ||
        !previous.style.isFullFrame ||
        previous.style.opacity != 1 ||
        previous.duration <= duration) {
      throw ArgumentError(
          'The preceding clip must be full-frame and longer than the transition.');
    }
    final updated = incoming.copyWith(
        timelineStart: previous.timelineEnd - duration,
        style: incoming.style.copyWith(fadeIn: Duration.zero),
        glTransition: GlTransitionSpec(
            type: type,
            fromClipId: previous.id,
            duration: duration,
            strength: strength));
    final ordered = List<VideoClip>.of(clips)
      ..removeWhere((clip) => clip.id == id);
    final index = ordered.indexWhere((clip) => clip.id == previous.id);
    ordered[index] = previous.copyWith(
        style: previous.style.copyWith(fadeOut: Duration.zero));
    ordered.insert(index + 1, updated);
    final result = TimelineState(
        clips: ordered,
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: playheadPosition);
    if (result.clips.any((clip) =>
        clip.glTransition != null && !result.isGlTransitionValid(clip))) {
      throw ArgumentError(
          'Transition overlaps another transition or clip. Reduce its duration.');
    }
    return result;
  }

  TimelineState removeGlTransition(String id) {
    final clip = clips.firstWhere((clip) => clip.id == id,
        orElse: () => throw ArgumentError('Unknown clip.'));
    final spec = clip.glTransition;
    if (spec == null) return this;
    return replaceClip(clip.copyWith(
        timelineStart: clip.timelineStart + spec.duration,
        clearGlTransition: true));
  }

  /// Boundary edits invalidate a transition instead of retaining stale pairing.
  TimelineState reconcileTransitions() {
    var changed = false;
    final result = clips.map((clip) {
      if (clip.glTransition == null || isGlTransitionValid(clip)) return clip;
      changed = true;
      return clip.copyWith(clearGlTransition: true);
    }).toList();
    return changed
        ? TimelineState(
            clips: result,
            output: output,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            playheadPosition: playheadPosition)
        : this;
  }

  bool isGlTransitionValid(VideoClip incoming) {
    final spec = incoming.glTransition;
    if (spec == null) return true;
    final sources = clips.where((clip) => clip.id == spec.fromClipId);
    if (sources.isEmpty) return false;
    final previous = sources.first;
    return incoming.keyframes.isEmpty &&
        previous.keyframes.isEmpty &&
        !incoming.isAudio &&
        !previous.isAudio &&
        incoming.id != previous.id &&
        incoming.style.isFullFrame &&
        previous.style.isFullFrame &&
        incoming.style.opacity == 1 &&
        previous.style.opacity == 1 &&
        incoming.layerIndex == previous.layerIndex &&
        previous.timelineEnd == incoming.timelineStart + spec.duration &&
        previous.duration > spec.duration &&
        incoming.duration > spec.duration &&
        !clips.any((clip) =>
            clip.id != incoming.id &&
            clip.id != previous.id &&
            !clip.isAudio &&
            clip.layerIndex == incoming.layerIndex &&
            clip.timelineStart < previous.timelineEnd &&
            clip.timelineEnd > incoming.timelineStart);
  }

  TimelineState setOutput(ProjectOutput value) => TimelineState(
      clips: clips,
      playheadPosition: playheadPosition,
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      output: value);

  TimelineState setCanvas(int width, int height) => TimelineState(
      clips: clips,
      playheadPosition: playheadPosition,
      output: output,
      canvasWidth: width,
      canvasHeight: height);

  TimelineState duplicateClip(String id, String newId) {
    final clip = clips.firstWhere((c) => c.id == id);
    return addClip(clip.copyWith(
        id: newId, timelineStart: clip.timelineEnd, clearGlTransition: true));
  }

  /// Ripple only the selected track; reject partial overlaps to avoid data loss.
  TimelineState rippleDelete(String id) {
    final clip = clips.firstWhere((c) => c.id == id);
    final track = clips.where((c) =>
        c.id != id &&
        c.isAudio == clip.isAudio &&
        c.layerIndex == clip.layerIndex);
    if (track.any((c) =>
        c.timelineStart < clip.timelineEnd &&
        c.timelineEnd > clip.timelineStart)) {
      throw ArgumentError(
          'Ripple delete needs a clip without overlapping clips on its track.');
    }
    return TimelineState(
        output: output,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        playheadPosition: playheadPosition,
        clips: [
          for (final c in clips)
            if (c.id != id)
              c.isAudio == clip.isAudio &&
                      c.layerIndex == clip.layerIndex &&
                      c.timelineStart >= clip.timelineEnd
                  ? c.copyWith(timelineStart: c.timelineStart - clip.duration)
                  : c
        ]).reconcileTransitions();
  }

  TimelineState removeClips(Set<String> ids) => TimelineState(
          output: output,
          canvasWidth: canvasWidth,
          canvasHeight: canvasHeight,
          playheadPosition: playheadPosition,
          clips: clips.where((c) => !ids.contains(c.id)).toList())
      .reconcileTransitions();

  Map<String, dynamic> toJson() => {
        'clips': clips.map((clip) => clip.toJson()).toList(),
        'playheadUs': playheadPosition.inMicroseconds,
        'output': output.toJson(),
        'canvasWidth': canvasWidth,
        'canvasHeight': canvasHeight,
      };

  factory TimelineState.fromJson(Map<String, dynamic> json) => TimelineState(
        output: ProjectOutput.fromJson(
            Map<String, dynamic>.from(json['output'] as Map? ?? {})),
        canvasWidth: json['canvasWidth'] as int? ?? 16,
        canvasHeight: json['canvasHeight'] as int? ?? 9,
        clips: (json['clips'] as List)
            .map((clip) =>
                VideoClip.fromJson(Map<String, dynamic>.from(clip as Map)))
            .toList(),
        playheadPosition: Duration(microseconds: json['playheadUs'] as int),
      );
}
