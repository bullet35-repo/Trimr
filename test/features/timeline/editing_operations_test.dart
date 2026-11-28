import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/domain/editor_history.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

Duration s(int value) => Duration(seconds: value);
VideoClip clip({String id = 'a', bool audio = false}) => VideoClip(
      id: id,
      filePath: audio ? 'audio.wav' : 'video.mp4',
      timelineStart: s(2),
      sourceStart: s(1),
      duration: s(4),
      layerIndex: 0,
      isAudio: audio,
      volume: .6,
      speed: 2,
    );

void main() {
  test('speed changes preserve selected source interval', () {
    final state = TimelineState(clips: [clip()]);
    final slower = state.changeSpeed('a', .5);
    expect(slower.clips.first.duration, s(16));
    expect(slower.clips.first.sourceDuration, s(8));
    expect(slower.clips.first.sourceEnd, s(9));
    expect(slower.clips.first.timelineStart, s(2));
    expect(() => state.changeSpeed('a', 0), throwsArgumentError);
    expect(() => state.changeSpeed('a', double.nan), throwsArgumentError);
  });

  test('split and trim use source offsets scaled by speed', () {
    final state = TimelineState(clips: [clip(audio: true)]);
    final split = state.splitClip('a', s(3), 'b');
    expect(split.clips.first.duration, s(1));
    expect(split.clips.last.sourceStart, s(3));
    expect(split.clips.last.duration, s(3));
    expect(split.clips.last.sourceEnd, s(9));
    expect(split.clips.last.isAudio, isTrue);
    expect(split.clips.last.volume, .6);
    final trimmed = state.trimClip('a', trimStart: s(1), trimEnd: s(1));
    expect(trimmed.clips.first.sourceStart, s(3));
    expect(trimmed.clips.first.sourceEnd, s(7));
    expect(() => state.splitClip('a', s(2), 'b'), throwsArgumentError);
    expect(() => state.splitClip('a', s(6), 'b'), throwsArgumentError);
    expect(() => state.splitClip('a', s(3), 'a'), throwsArgumentError);
  });

  test('roundtrip retains audio, timing, gains and layer metadata', () {
    final state = TimelineState(
        clips: [clip(), clip(id: 'music', audio: true)],
        playheadPosition: s(5));
    final restored = TimelineState.fromJson(
        jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>);
    expect(restored.toJson(), state.toJson());
    expect(() => VideoClip.fromJson({...clip().toJson(), 'volume': -1}),
        throwsArgumentError);
    expect(() => VideoClip.fromJson({...clip().toJson(), 'speed': 99}),
        throwsArgumentError);
  });

  test('undo, redo and branching retain complete immutable snapshots', () {
    final history = EditorHistory();
    final initial = TimelineState(clips: [clip()]);
    final split = initial.splitClip('a', s(3), 'b');
    history.record(initial);
    final restored = history.undo(split);
    expect(restored, same(initial));
    expect(history.canRedo, isTrue);
    expect(history.redo(restored), same(split));
    history.undo(split);
    history.record(initial);
    expect(history.canRedo, isFalse);
  });
}
