import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

Duration s(int value) => Duration(seconds: value);
VideoClip clip({String id = 'a', int layer = 0}) => VideoClip(
      id: id,
      filePath: '/media/video.mp4',
      timelineStart: s(3),
      duration: s(10),
      layerIndex: layer,
    );

void main() {
  test('moving clips preserves source mapping and validates placement', () {
    final original = TimelineState(clips: [clip()]);
    final moved = original.moveClip('a', s(7), 2);
    expect(moved.clips.first.timelineStart, s(7));
    expect(moved.clips.first.layerIndex, 2);
    expect(moved.clips.first.sourceStart, original.clips.first.sourceStart);
    expect(moved.clips.first.duration, s(10));
    expect(original.clips.first.timelineStart, s(3));
    expect(() => moved.moveClip('a', s(-1), 0), throwsArgumentError);
    expect(() => moved.moveClip('a', s(0), -1), throwsArgumentError);
    expect(() => moved.moveClip('missing', s(0), 0), throwsArgumentError);
  });
  test('snapshots copy input lists and expose immutable clips', () {
    final input = [clip()];
    final state = TimelineState(clips: input);
    input.clear();
    expect(state.clips, hasLength(1));
    expect(() => state.clips.clear(), throwsUnsupportedError);
    final updated = state.addClip(clip(id: 'b', layer: 1));
    expect(state.clips, hasLength(1));
    expect(updated.clips, hasLength(2));
    expect(updated.duration, s(13));
    expect(() => updated.addClip(clip()), throwsArgumentError);
  });

  test('trimming preserves source mapping, gaps and other layers', () {
    final original =
        TimelineState(clips: [clip(), clip(id: 'b', layer: 1)]).seek(s(12));
    final trimmed = original.trimClip('a', trimStart: s(2), trimEnd: s(3));
    expect(trimmed.clips.first.timelineStart, s(5));
    expect(trimmed.clips.first.sourceStart, s(2));
    expect(trimmed.clips.first.duration, s(5));
    expect(trimmed.clips.first.sourceEnd, s(7));
    expect(trimmed.clips[1], same(original.clips[1]));
    expect(trimmed.playheadPosition, s(12));
    expect(original.clips.first.duration, s(10));
    final repeated = trimmed.trimClip('a', trimStart: s(1));
    expect(repeated.clips.first.sourceStart, s(3));
    expect(repeated.clips.first.timelineStart, s(6));
  });

  test('invalid edits fail without changing the snapshot', () {
    final state = TimelineState(clips: [clip()]);
    expect(() => state.trimClip('missing'), throwsArgumentError);
    expect(() => state.trimClip('a', trimStart: s(-1)), throwsArgumentError);
    expect(() => state.trimClip('a', trimEnd: s(-1)), throwsArgumentError);
    expect(() => state.trimClip('a', trimStart: s(6), trimEnd: s(4)),
        throwsArgumentError);
    expect(() => state.trimClip('a', trimEnd: s(11)), throwsArgumentError);
    expect(state.clips.first.duration, s(10));
    expect(() => state.seek(s(-1)), throwsArgumentError);
  });

  test('removal is idempotent and leaves the playhead intact', () {
    final state = TimelineState(clips: [clip()], playheadPosition: s(20));
    final empty = state.removeClip('a');
    expect(empty.clips, isEmpty);
    expect(empty.duration, Duration.zero);
    expect(empty.playheadPosition, s(20));
    expect(empty.removeClip('a'), same(empty));
    expect(state.clips, hasLength(1));
  });

  test('constructors reject invalid clip data and duplicate ids', () {
    expect(() => clip(id: ' '), throwsArgumentError);
    expect(() => clip(layer: -1), throwsArgumentError);
    expect(() => TimelineState(clips: [clip(), clip()]), throwsArgumentError);
    expect(() => TimelineState(playheadPosition: s(-1)), throwsArgumentError);
    for (final duration in [Duration.zero, s(-1)]) {
      expect(
          () => VideoClip(
              id: 'x',
              filePath: 'x.mp4',
              timelineStart: Duration.zero,
              duration: duration,
              layerIndex: 0),
          throwsArgumentError);
    }
  });
}
