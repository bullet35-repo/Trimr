import 'timeline_state.dart';
import 'video_clip.dart';

class TimelineSnapper {
  static Duration edge(TimelineState state, String clipId, Duration proposed,
      Duration threshold) {
    if (proposed.isNegative || threshold.isNegative) {
      throw ArgumentError('Invalid snap range.');
    }
    var best = proposed;
    var distance = threshold.inMicroseconds + 1;
    for (final target in [
      Duration.zero,
      state.playheadPosition,
      for (final clip in state.clips)
        if (clip.id != clipId) ...[clip.timelineStart, clip.timelineEnd]
    ]) {
      final delta = (target - proposed).inMicroseconds.abs();
      if (delta < distance) {
        distance = delta;
        best = target;
      }
    }
    return best;
  }

  static Duration start(TimelineState state, VideoClip clip, Duration proposed,
      Duration threshold) {
    if (proposed.isNegative || threshold.isNegative) {
      throw ArgumentError('Invalid snap range.');
    }
    var best = proposed;
    var distance = threshold.inMicroseconds + 1;
    final targets = <Duration>[
      Duration.zero,
      state.playheadPosition,
      for (final other in state.clips)
        if (other.id != clip.id) ...[other.timelineStart, other.timelineEnd]
    ];
    for (final target in targets) {
      for (final candidate in [target, target - clip.duration]) {
        if (candidate.isNegative) continue;
        final delta = (candidate - proposed).inMicroseconds.abs();
        if (delta < distance) {
          distance = delta;
          best = candidate;
        }
      }
    }
    return best;
  }
}
