import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';
import 'package:trimr/features/editor/domain/subtitle_cue.dart';
import 'package:trimr/features/editor/data/media_cleanup_service.dart';
import 'package:trimr/features/transitions/domain/gl_transition.dart';

void main() {
  test(
      'GL strength survives replacement and project round trips; old drafts default to full strength',
      () {
    VideoClip source(String id, int start) => VideoClip(
        id: id,
        filePath: '$id.mp4',
        timelineStart: Duration(seconds: start),
        duration: const Duration(seconds: 2),
        layerIndex: 0);
    var state = TimelineState(clips: [source('a', 0), source('b', 2)])
        .applyGlTransition(
            'b', GlTransitionType.swirl, const Duration(milliseconds: 500),
            strength: .35);
    state = state.applyGlTransition(
        'b', GlTransitionType.pixelize, const Duration(milliseconds: 500),
        strength: .6);
    expect(state.clips.last.timelineStart, const Duration(milliseconds: 1500));
    expect(
        TimelineState.fromJson(state.toJson())
            .clips
            .last
            .glTransition!
            .strength,
        .6);
    final old = state.clips.last.glTransition!.toJson()..remove('strength');
    expect(GlTransitionSpec.fromJson(old).strength, 1);
    expect(
        () => GlTransitionSpec(
            type: GlTransitionType.swirl,
            fromClipId: 'a',
            duration: const Duration(milliseconds: 500),
            strength: double.nan),
        throwsArgumentError);
  });
  VideoClip clip(String id, int start, {int layer = 0}) => VideoClip(
      id: id,
      filePath: '$id.mp4',
      timelineStart: Duration(seconds: start),
      duration: const Duration(seconds: 2),
      sourceLimit: const Duration(seconds: 5),
      layerIndex: layer);

  test(
      'portrait format survives edits, split, duplicate, serialization and ripple',
      () {
    var state = TimelineState(
        output: const ProjectOutput(shortEdge: 1080, fps: 60, bitrateMbps: 12),
        canvasWidth: 9,
        canvasHeight: 16,
        clips: [clip('a', 0), clip('b', 2), clip('overlay', 3, layer: 1)]);
    state = state
        .seek(const Duration(seconds: 1))
        .splitClip('a', const Duration(seconds: 1), 'split');
    state = state.duplicateClip('b', 'copy');
    state = state.rippleDelete('split');
    expect(state.clips.firstWhere((c) => c.id == 'b').timelineStart,
        const Duration(seconds: 1));
    expect(state.clips.firstWhere((c) => c.id == 'overlay').timelineStart,
        const Duration(seconds: 3));
    expect(TimelineState.fromJson(state.toJson()).aspectRatio, 9 / 16);
    expect(TimelineState.fromJson(state.toJson()).output.fps, 60);
    expect(state.output.bitrateMbps, 12);
    expect(state.removeClips({'a', 'copy'}).canvasHeight, 16);
    expect(() => state.duplicateClip('b', 'b'), throwsArgumentError);
  });

  test('outward trim restores only available source frames and respects speed',
      () {
    final source =
        clip('a', 2).copyWith(sourceStart: const Duration(seconds: 1));
    final trimmed = source.trim(
        trimStart: const Duration(milliseconds: 500),
        trimEnd: const Duration(milliseconds: 500));
    final restored = trimmed.trim(
        trimStart: const Duration(milliseconds: -500),
        trimEnd: const Duration(milliseconds: -500));
    expect(restored.sourceStart, source.sourceStart);
    expect(restored.duration, source.duration);
    expect(() => restored.trim(trimStart: const Duration(seconds: -2)),
        throwsArgumentError);
    expect(() => restored.trim(trimEnd: const Duration(seconds: -3)),
        throwsArgumentError);
  });

  test(
      'source keyframes remain aligned after trimming, splitting and speed edits',
      () {
    final initial = clip('a', 0)
        .keyframeAt(
            Duration.zero, VisualStyle(x: .1, y: .1, width: .3, height: .3))
        .keyframeAt(const Duration(seconds: 1),
            VisualStyle(x: .5, y: .5, width: .5, height: .5, opacity: .5));
    final middle = initial.styleAt(const Duration(milliseconds: 500));
    expect(middle.x, closeTo(.3, .00001));
    expect(middle.width, closeTo(.4, .00001));
    expect(middle.opacity, closeTo(.75, .00001));
    final trimmed = initial.trim(trimStart: const Duration(milliseconds: 500));
    expect(trimmed.styleAt(Duration.zero).x, middle.x);
    final state = TimelineState(clips: [initial])
        .splitClip('a', const Duration(milliseconds: 500), 'b')
        .changeSpeed('b', 2);
    expect(state.clips.last.styleAt(Duration.zero).x, middle.x);
    expect(VideoClip.fromJson(initial.toJson()).keyframes.length, 2);
    expect(() => initial.copyWith(style: VisualStyle(fill: true)),
        throwsArgumentError);
  });

  test('SRT validates timing, multiline content, BOM and malformed input', () {
    final cues = SubtitleCue.parseSrt(
        '\uFEFF1\r\n00:00:01,200 --> 00:00:02,500\r\nHello\r\nworld\r\n\r\n2\r\n00:00:03,000 --> 00:00:04,000\r\nAgain');
    expect(cues.first.start, const Duration(milliseconds: 1200));
    expect(cues.first.text, 'Hello\nworld');
    expect(() => SubtitleCue.parseSrt('1\n00:70:00,000 --> 00:00:02,000\nbad'),
        throwsFormatException);
    expect(() => SubtitleCue.parseSrt('1\n00:00:03,000 --> 00:00:02,000\nbad'),
        throwsFormatException);
  });

  test(
      'cleanup retains saved, recovery and history assets; corrupt metadata stops deletion',
      () async {
    final root = await Directory.systemTemp.createTemp('trimr_cleanup_test_');
    addTearDown(() => root.delete(recursive: true));
    final media = await Directory('${root.path}/media').create();
    final projects = await Directory('${root.path}/projects').create();
    Future<File> file(String name) =>
        File('${media.path}/$name.mp4').writeAsString(name);
    final saved = await file('saved'),
        recovery = await file('recovery'),
        history = await file('history'),
        unused = await file('unused');
    TimelineState state(File f) =>
        TimelineState(clips: [clip('a', 0).copyWith(filePath: f.path)]);
    await File('${projects.path}/draft.json')
        .writeAsString(jsonEncode({'timeline': state(saved).toJson()}));
    await File('${projects.path}/draft.json.bak')
        .writeAsString(jsonEncode({'timeline': state(recovery).toJson()}));
    final service = MediaCleanupService(media, projects);
    expect(
        (await service.candidates([state(history)])).map((f) => f.absolute.uri),
        [unused.absolute.uri]);
    await File('${projects.path}/damaged.json').writeAsString('corrupt');
    await expectLater(
        service.clean([state(history)], {unused.path}), throwsFormatException);
    expect(await unused.exists(), true);
    await File('${projects.path}/damaged.json').delete();
    final approved =
        (await service.candidates([state(history)])).map((f) => f.path).toSet();
    expect(await service.clean([state(history)], approved), 1);
    expect(await unused.exists(), false);
    expect(await saved.exists(), true);
    expect(await recovery.exists(), true);
    expect(await history.exists(), true);
  });
}
