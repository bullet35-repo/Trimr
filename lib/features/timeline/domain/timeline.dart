export 'timeline_state.dart';
export 'video_clip.dart';

enum TrackKind { video, audio }

class TimelineClip {
  TimelineClip({
    required this.id,
    required this.sourcePath,
    required this.duration,
    this.sourceStart = Duration.zero,
    this.timelineStart = Duration.zero,
  }) {
    if (duration <= Duration.zero ||
        sourceStart.isNegative ||
        timelineStart.isNegative) {
      throw ArgumentError('Invalid clip range.');
    }
  }
  final String id;
  final String sourcePath;
  final Duration sourceStart;
  final Duration timelineStart;
  final Duration duration;
}

class TimelineTrack {
  TimelineTrack({
    required this.id,
    required this.kind,
    List<TimelineClip> clips = const [],
  }) : clips = List.unmodifiable(clips);
  final String id;
  final TrackKind kind;
  final List<TimelineClip> clips;
}
