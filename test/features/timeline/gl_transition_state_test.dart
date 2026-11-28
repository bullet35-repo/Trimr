import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/transitions/domain/gl_transition.dart';

void main() {
  TimelineState state() => TimelineState(clips: [
        for (var i = 0; i < 2; i++)
          VideoClip(
              id: '$i',
              filePath: '$i.mp4',
              timelineStart: Duration(seconds: i * 3),
              duration: const Duration(seconds: 3),
              layerIndex: 0)
      ]);
  const duration = Duration(milliseconds: 500);
  test('GL transitions persist pairing and undo overlap without timing drift',
      () {
    final original = state();
    final applied =
        original.applyGlTransition('1', GlTransitionType.crosswarp, duration);
    expect(
        applied.clips.last.timelineStart, const Duration(milliseconds: 2500));
    expect(applied.isGlTransitionValid(applied.clips.last), isTrue);
    final replaced = applied.applyGlTransition(
        '1', GlTransitionType.swirl, const Duration(seconds: 1));
    expect(replaced.clips.last.timelineStart, const Duration(seconds: 2));
    final decoded = TimelineState.fromJson(
        jsonDecode(jsonEncode(replaced.toJson())) as Map<String, dynamic>);
    expect(decoded.toJson(), replaced.toJson());
    expect(decoded.removeGlTransition('1').toJson(), original.toJson());
  });
  test('GL replaces an existing dissolve without shifting twice', () {
    final applied = state()
        .dissolveInto('1', duration)
        .applyGlTransition('1', GlTransitionType.crosswarp, duration);
    expect(
        applied.clips.last.timelineStart, const Duration(milliseconds: 2500));
    expect(applied.isGlTransitionValid(applied.clips.last), isTrue);
  });
  test('boundary changes clear stale transitions and missing source references',
      () {
    final applied =
        state().applyGlTransition('1', GlTransitionType.dreamy, duration);
    final moved =
        applied.moveClip('1', Duration.zero, 0).reconcileTransitions();
    expect(moved.clips.last.glTransition, isNull);
    final removed = applied.removeClip('0').reconcileTransitions();
    expect(removed.clips.single.glTransition, isNull);
  });
  test('invalid ranges, PiP pairs and overlapping third clips are rejected',
      () {
    expect(
        () => state().applyGlTransition(
            '1', GlTransitionType.crosswarp, const Duration(seconds: 3)),
        throwsArgumentError);
    final initial = state();
    final pip = initial.replaceClip(
        initial.clips.last.copyWith(style: VisualStyle(width: .5, height: .5)));
    expect(
        () => pip.applyGlTransition('1', GlTransitionType.crosswarp, duration),
        throwsArgumentError);
    final crowded = initial.addClip(VideoClip(
        id: 'extra',
        filePath: 'extra.mp4',
        timelineStart: const Duration(seconds: 2),
        duration: const Duration(seconds: 1),
        layerIndex: 0));
    expect(
        () => crowded.applyGlTransition(
            '1', GlTransitionType.crosswarp, duration),
        throwsArgumentError);
  });
}
