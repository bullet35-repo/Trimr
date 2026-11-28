import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/timeline/domain/timeline_snapper.dart';

void main() {
  test('fades shrink proportionally on short trimmed clips', () {
    final fades = VisualStyle(
            fadeIn: const Duration(milliseconds: 500),
            fadeOut: const Duration(milliseconds: 500))
        .fadesFor(const Duration(milliseconds: 200));
    expect(fades.fadeIn, const Duration(milliseconds: 100));
    expect(fades.fadeOut, const Duration(milliseconds: 100));
  });
  VideoClip clip(String id, int start, {int layer = 0, VisualStyle? style}) =>
      VideoClip(
          id: id,
          filePath: '$id.mp4',
          timelineStart: Duration(seconds: start),
          duration: const Duration(seconds: 2),
          layerIndex: layer,
          style: style);

  test(
      'snapping aligns leading/trailing edges, playhead and zero within tolerance',
      () {
    final moving = clip('a', 4);
    final state = TimelineState(
        clips: [moving, clip('b', 8)],
        playheadPosition: const Duration(seconds: 3));
    const threshold = Duration(milliseconds: 150);
    expect(
        TimelineSnapper.start(
            state, moving, const Duration(milliseconds: 6090), threshold),
        const Duration(seconds: 6));
    expect(
        TimelineSnapper.start(
            state, moving, const Duration(milliseconds: 7930), threshold),
        const Duration(seconds: 8));
    expect(
        TimelineSnapper.start(
            state, moving, const Duration(milliseconds: 3070), threshold),
        const Duration(seconds: 3));
    expect(
        TimelineSnapper.start(
            state, moving, const Duration(milliseconds: 80), threshold),
        Duration.zero);
    expect(
        TimelineSnapper.start(
            state, moving, const Duration(milliseconds: 4500), threshold),
        const Duration(milliseconds: 4500));
  });

  test('normalized transform and effect validation rejects invalid geometry',
      () {
    expect(() => VisualStyle(x: .8, width: .5), throwsArgumentError);
    expect(() => VisualStyle(width: .01), throwsArgumentError);
    expect(() => VisualStyle(opacity: double.nan), throwsArgumentError);
    expect(() => VisualStyle(fadeIn: const Duration(seconds: -1)),
        throwsArgumentError);
  });

  test(
      'old projects default to full frame; overlays preserve new fields through edits',
      () {
    final old = clip('a', 0).toJson()
      ..remove('style')
      ..remove('isImage')
      ..remove('label');
    expect(VideoClip.fromJson(old).style.isFullFrame, isTrue);
    final image = VideoClip(
        id: 'title',
        filePath: 'title.png',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 3),
        layerIndex: 4,
        isImage: true,
        hasAudio: false,
        label: 'Text: hello',
        style: VisualStyle(
            x: .2,
            y: .2,
            width: .4,
            height: .3,
            effect: ClipEffect.sepia,
            opacity: .7,
            fadeIn: const Duration(milliseconds: 500)));
    final state = TimelineState(clips: [image]);
    final restored = TimelineState.fromJson(
        jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>);
    expect(restored.toJson(), state.toJson());
    final edited = restored
        .trimClip('title', trimEnd: const Duration(seconds: 1))
        .moveClip('title', const Duration(seconds: 2), 2);
    expect(edited.clips.first.isImage, isTrue);
    expect(edited.clips.first.style.opacity, .7);
    expect(edited.clips.first.label, 'Text: hello');
  });

  test('dissolve overlaps adjacent clips without changing source duration', () {
    final state = TimelineState(clips: [clip('first', 0), clip('second', 2)]);
    final result =
        state.dissolveInto('second', const Duration(milliseconds: 500));
    expect(result.clips.last.timelineStart, const Duration(milliseconds: 1500));
    expect(result.clips.last.style.fadeIn, const Duration(milliseconds: 500));
    expect(result.clips.last.duration, const Duration(seconds: 2));
    expect(result.duration, const Duration(milliseconds: 3500));
    expect(state.clips.last.timelineStart, const Duration(seconds: 2));
    expect(() => state.dissolveInto('first', const Duration(milliseconds: 500)),
        throwsArgumentError);
  });
}
