import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:trimr/features/editor/data/realtime_preview_engine.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

class FakePreviewPlayer implements PreviewPlayer {
  bool nativeClock = false;
  @override
  bool get providesPlaybackClock => nativeClock;
  FakePreviewPlayer({this.initialization});
  final Completer<void>? initialization;
  final seeks = <Duration>[];
  bool disposed = false;
  void advance(Duration time) {
    if (playing) position += time * speed;
  }

  @override
  VideoPlayerController? get controller => null;
  @override
  Duration position = Duration.zero;
  @override
  double speed = 1, volume = 1;
  @override
  bool playing = false;
  @override
  Future<void> initialize() async {
    await initialization?.future;
  }

  @override
  Future<void> seek(Duration value) async {
    seeks.add(value);
    position = value;
  }

  @override
  Future<void> setSpeed(double value) async {
    speed = value;
  }

  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

  @override
  Future<void> play() async {
    playing = true;
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    playing = false;
  }
}

void main() {
  test('native playback owns time and buffering never triggers catch-up seeks',
      () async {
    final player = FakePreviewPlayer()..nativeClock = true;
    var clock = Duration.zero;
    final engine = RealtimePreviewEngine(
        createPlayer: (_) => player,
        elapsed: () => clock,
        automaticTicks: false);
    addTearDown(engine.dispose);
    await engine.setTimeline(TimelineState(clips: [
      VideoClip(
        id: 'native',
        filePath: 'native.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 10),
        layerIndex: 0,
      )
    ]));
    await engine.play();
    player.seeks.clear();
    for (var i = 1; i <= 6; i++) {
      clock = Duration(seconds: i);
      player.position = const Duration(milliseconds: 250);
      engine.tick();
      await Future<void>.delayed(Duration.zero);
      expect(engine.position, const Duration(milliseconds: 250));
    }
    expect(player.seeks, isEmpty);
    player.position = const Duration(milliseconds: 800);
    engine.tick();
    await Future<void>.delayed(Duration.zero);
    expect(engine.position, const Duration(milliseconds: 800));
    engine.pause();
    expect(engine.position, const Duration(milliseconds: 800));
    await engine.seek(const Duration(seconds: 4));
    expect(player.seeks.last, const Duration(seconds: 4));
  });
  VideoClip clip(String id,
          {int start = 0,
          int duration = 3,
          bool audio = false,
          double speed = 1}) =>
      VideoClip(
          id: id,
          filePath: '$id.mp4',
          timelineStart: Duration(seconds: start),
          duration: Duration(seconds: duration),
          layerIndex: audio ? 0 : 1,
          isAudio: audio,
          speed: speed);

  test(
      'overlapping video/PiP and audio play together without an offline renderer',
      () async {
    final players = <String, FakePreviewPlayer>{};
    var clock = Duration.zero;
    final engine = RealtimePreviewEngine(
        createPlayer: (path) => players[path] = FakePreviewPlayer(),
        elapsed: () => clock,
        automaticTicks: false);
    addTearDown(engine.dispose);
    final state = TimelineState(clips: [
      clip('background'),
      clip('pip').copyWith(
          sourceStart: const Duration(seconds: 1),
          speed: 2,
          style: VisualStyle(x: .1, y: .1, width: .4, height: .4)),
      clip('audio', audio: true)
    ], playheadPosition: const Duration(milliseconds: 500));
    expect(RealtimePreviewEngine.needsRenderedPreview(state), false);
    await engine.setTimeline(state);
    await engine.play();
    expect(players.values.every((p) => p.playing), true);
    expect(players['pip.mp4']!.position, const Duration(seconds: 2));
    expect(players['pip.mp4']!.speed, 2);
    clock = const Duration(milliseconds: 400);
    for (final player in players.values) {
      player.advance(clock);
    }
    engine.tick();
    await Future<void>.delayed(Duration.zero);
    expect(engine.position, const Duration(milliseconds: 900));
    expect(players['pip.mp4']!.position, const Duration(milliseconds: 2800));
    engine.pause();
    expect(players.values.any((p) => p.playing), false);
  });

  test(
      'a slow upcoming decoder does not block Play; gaps and clip endings follow clock',
      () async {
    final gate = Completer<void>();
    final players = <String, FakePreviewPlayer>{};
    var clock = Duration.zero;
    final engine = RealtimePreviewEngine(
        createPlayer: (path) => players[path] =
            FakePreviewPlayer(initialization: path == 'next.mp4' ? gate : null),
        elapsed: () => clock,
        automaticTicks: false);
    addTearDown(engine.dispose);
    await engine.setTimeline(TimelineState(clips: [
      clip('first', duration: 1),
      clip('next', start: 2, duration: 1)
    ], playheadPosition: const Duration(milliseconds: 500)));
    await engine.play().timeout(const Duration(seconds: 1));
    clock = const Duration(milliseconds: 700);
    engine.tick();
    await Future<void>.delayed(Duration.zero);
    expect(engine.position, const Duration(milliseconds: 1200));
    expect(players['first.mp4']!.playing, false);
    expect(players['next.mp4'], isNotNull);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    clock = const Duration(milliseconds: 1700);
    engine.tick();
    await Future<void>.delayed(Duration.zero);
    expect(players['next.mp4']!.playing, true);
    clock = const Duration(seconds: 3);
    engine.tick();
    expect(engine.position, const Duration(seconds: 3));
    expect(engine.playing, false);
  });

  test(
      'rapid seeks and pause during initialization apply only the latest position',
      () async {
    final gate = Completer<void>();
    final player = FakePreviewPlayer(initialization: gate);
    final engine = RealtimePreviewEngine(
        createPlayer: (_) => player, automaticTicks: false);
    addTearDown(engine.dispose);
    final loading = engine.setTimeline(TimelineState(clips: [clip('a')]));
    final starting = engine.play();
    final seek = engine.seek(const Duration(seconds: 2));
    engine.pause();
    gate.complete();
    await Future.wait([loading, starting, seek]);
    expect(engine.playing, false);
    expect(player.playing, false);
    expect(player.seeks, [const Duration(seconds: 2)]);
  });

  test(
      'audio fades and source gain update live; image-only animation needs no player',
      () async {
    final player = FakePreviewPlayer();
    var clock = Duration.zero;
    final engine = RealtimePreviewEngine(
        createPlayer: (_) => player,
        elapsed: () => clock,
        automaticTicks: false);
    addTearDown(engine.dispose);
    await engine.setTimeline(TimelineState(clips: [
      clip('audio', audio: true)
          .copyWith(volume: .8, audioFadeIn: const Duration(seconds: 1))
    ]));
    await engine.play();
    expect(player.volume, 0);
    clock = const Duration(milliseconds: 500);
    engine.tick();
    await Future<void>.delayed(Duration.zero);
    expect(player.volume, closeTo(.4, .001));
    engine.pause();
    await engine.setTimeline(TimelineState(clips: [
      VideoClip(
          id: 'title',
          filePath: 'title.png',
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 2),
          layerIndex: 1,
          isImage: true,
          hasAudio: false)
    ]));
    await engine.play();
    expect(engine.playing, true);
    expect(player.disposed, true);
  });
}
