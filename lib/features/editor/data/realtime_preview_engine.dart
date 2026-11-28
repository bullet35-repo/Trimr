import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';
import '../../timeline/domain/timeline.dart';

abstract class PreviewPlayer {
  /// Native decoders own playback time, including buffering and dropped frames.
  bool get providesPlaybackClock => false;
  VideoPlayerController? get controller;
  Duration get position;
  double get speed;
  double get volume;
  bool get playing;
  Future<void> initialize();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double value);
  Future<void> setVolume(double value);
  Future<void> play();
  Future<void> pause();
  Future<void> dispose();
}

class NativePreviewPlayer implements PreviewPlayer {
  @override
  bool get providesPlaybackClock => true;
  NativePreviewPlayer(String path)
      : controller = VideoPlayerController.file(File(path),
            videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
  @override
  final VideoPlayerController controller;
  @override
  Duration get position => controller.value.position;
  @override
  double get speed => controller.value.playbackSpeed;
  @override
  double get volume => controller.value.volume;
  @override
  bool get playing => controller.value.isPlaying;
  @override
  Future<void> initialize() => controller.initialize();
  @override
  Future<void> seek(Duration position) => controller.seekTo(position);
  @override
  Future<void> setSpeed(double value) => controller.setPlaybackSpeed(value);
  @override
  Future<void> setVolume(double value) => controller.setVolume(value);
  @override
  Future<void> play() => controller.play();
  @override
  Future<void> pause() => controller.pause();
  @override
  Future<void> dispose() => controller.dispose();
}

class _PreviewSlot {
  _PreviewSlot(this.path, this.player);
  final String path;
  final PreviewPlayer player;
  late final Future<void> ready;
  bool initialized = false;
  Duration? lastCorrection;
}

/// Plays source tracks against one timeline clock; no FFmpeg render on Play.
/// Active clips and the next boundary are kept warm, rather than decoding an
/// entire project or loading a native player for every imported clip.
class RealtimePreviewEngine extends ChangeNotifier {
  RealtimePreviewEngine(
      {PreviewPlayer Function(String)? createPlayer,
      Duration Function()? elapsed,
      this.automaticTicks = true,
      this.onError})
      : _create = createPlayer ?? NativePreviewPlayer.new,
        _elapsed = elapsed;
  final PreviewPlayer Function(String) _create;
  final Duration Function()? _elapsed;
  final bool automaticTicks;
  final void Function(Object)? onError;
  final Map<String, _PreviewSlot> _slots = {};
  final Set<String> _failed = {};
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;
  TimelineState _state = TimelineState();
  Duration _position = Duration.zero,
      _origin = Duration.zero,
      _clockOrigin = Duration.zero;
  bool _playing = false, _disposed = false, _pending = false;
  int _epoch = 0;
  int _seekEpoch = -1;
  Future<void>? _syncTask;
  String? _masterId;
  bool get playing => _playing;
  Duration get position => _position;
  Duration get _now => _elapsed?.call() ?? _clock.elapsed;
  Map<String, VideoPlayerController> get controllers => {
        for (final entry in _slots.entries)
          if (entry.value.initialized && entry.value.player.controller != null)
            entry.key: entry.value.player.controller!
      };

  static bool needsRenderedPreview(TimelineState state) =>
      state.clips.any((c) =>
          c.glTransition != null ||
          c.label == 'Animated sticker' ||
          c.personCutout ||
          (c.hasAudio && (c.denoise || c.volume > 1)));

  Future<void> setTimeline(TimelineState state) async {
    if (_disposed) return;
    _state = state;
    _failed.clear();
    await seek(state.playheadPosition);
  }

  bool _active(VideoClip c) =>
      c.timelineStart <= _position && c.timelineEnd > _position;
  bool _media(VideoClip c) => !c.isImage && c.label != 'Animated sticker';

  _PreviewSlot _slot(VideoClip clip) {
    final existing = _slots[clip.id];
    if (existing != null && existing.path == clip.filePath) return existing;
    if (existing != null) unawaited(existing.player.dispose());
    final slot = _PreviewSlot(clip.filePath, _create(clip.filePath));
    _slots[clip.id] = slot;
    slot.ready = () async {
      try {
        await slot.player.initialize();
        if (_disposed || !identical(_slots[clip.id], slot)) return;
        // Native players start muted; configure every active track before play.
        await slot.player.setVolume(0);
        if (_disposed || !identical(_slots[clip.id], slot)) return;
        slot.initialized = true;
        notifyListeners();
      } catch (error) {
        if (!_disposed && identical(_slots[clip.id], slot)) {
          _failed.add(clip.id);
          onError?.call(error);
        }
      }
    }();
    return slot;
  }

  Future<void> seek(Duration position) {
    if (_disposed) return Future.value();
    _epoch++;
    _seekEpoch = _epoch;
    _position = position < Duration.zero ? Duration.zero : position;
    _origin = _position;
    _clockOrigin = _now;
    notifyListeners();
    return _scheduleSync();
  }

  Future<void> play() async {
    if (_disposed || _playing || _state.clips.isEmpty) return;
    if (_position >= _state.duration) _position = Duration.zero;
    final epoch = ++_epoch;
    await _scheduleSync();
    if (_disposed || epoch != _epoch) return;
    _origin = _position;
    _clock.start();
    _clockOrigin = _now;
    _playing = true;
    await _scheduleSync();
    if (_disposed || !_playing) return;
    if (automaticTicks) {
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(milliseconds: 33), (_) => tick());
    }
    notifyListeners();
  }

  void pause() {
    if (_disposed) return;
    if (_playing) _updatePosition();
    _playing = false;
    _epoch++;
    _clock.stop();
    _timer?.cancel();
    for (final slot in _slots.values) {
      if (slot.initialized) unawaited(slot.player.pause().catchError(_error));
    }
    notifyListeners();
  }

  Duration _bounded(Duration value) =>
      value > _state.duration ? _state.duration : value;

  void _updatePosition() {
    final fallback = _bounded(_origin + (_now - _clockOrigin));
    final candidates = _state.clips
        .where((c) =>
            _media(c) &&
            _active(c) &&
            _slots[c.id]?.initialized == true &&
            _slots[c.id]!.player.providesPlaybackClock)
        .toList();
    // Keep a stable master across ticks. Audio and video in that source remain
    // synchronized by the native player; never seek it to a wall clock.
    final previous = candidates.where((c) => c.id == _masterId).firstOrNull;
    final master = previous ??
        candidates.where((c) => c.hasAudio && c.volume > 0).firstOrNull ??
        candidates.firstOrNull;
    _masterId = master?.id;
    if (master == null) {
      _position = fallback;
      return;
    }
    final source = _slots[master.id]!.player.position - master.sourceStart;
    final local = source * (1 / master.speed);
    _position = _bounded(
        master.timelineStart + (local < Duration.zero ? Duration.zero : local));
    _origin = _position;
    _clockOrigin = _now;
    // Completion/next-clip detection must also work when the last native
    // position report lands a fraction before the source endpoint.
    final player = _slots[master.id]!.player;
    if (!player.playing &&
        master.timelineEnd - _position < const Duration(milliseconds: 100)) {
      _position = master.timelineEnd;
      _origin = _position;
    }
  }

  void tick() {
    if (_disposed || !_playing) return;
    _updatePosition();
    if (_position >= _state.duration) {
      pause();
      return;
    }
    notifyListeners();
    unawaited(_scheduleSync());
  }

  void _error(Object error) {
    if (!_disposed) onError?.call(error);
  }

  Future<void> _scheduleSync() {
    _pending = true;
    return _syncTask ??= _drain().whenComplete(() => _syncTask = null);
  }

  Future<void> _drain() async {
    while (_pending && !_disposed) {
      _pending = false;
      try {
        await _sync();
      } catch (error) {
        _error(error);
      }
    }
  }

  Future<void> _sync() async {
    final epoch = _epoch;
    final active = _state.clips.where((c) => _media(c) && _active(c)).toList();
    final future = _state.clips
        .where((c) =>
            _media(c) &&
            c.timelineStart > _position &&
            c.timelineStart <= _position + const Duration(seconds: 1))
        .toList();
    final wanted = {
      for (final c in [...active, ...future]) c.id
    };
    for (final id in _slots.keys.toList()) {
      if (!wanted.contains(id)) {
        final slot = _slots.remove(id)!;
        // Initialize/dispose sequencing also handles a seek during decoder setup.
        unawaited(
            slot.ready.then((_) => slot.player.dispose()).catchError(_error));
      }
    }
    final playable = active.where((c) => !_failed.contains(c.id)).toList();
    await Future.wait(playable.map((c) => _slot(c).ready));
    if (_disposed || epoch != _epoch) {
      _pending = !_disposed;
      return;
    }
    await Future.wait(playable.map((clip) async {
      final slot = _slots[clip.id];
      if (slot == null || !slot.initialized || _failed.contains(clip.id)) {
        return;
      }
      final player = slot.player;
      final local = _position - clip.timelineStart;
      final target = clip.sourceStart + local * clip.speed;
      if (player.speed != clip.speed) await player.setSpeed(clip.speed);
      var gain = clip.hasAudio ? clip.volume.clamp(0.0, 1.0) : 0.0;
      if (clip.audioFadeIn > Duration.zero) {
        gain *= (local.inMicroseconds / clip.audioFadeIn.inMicroseconds)
            .clamp(0, 1);
      }
      if (clip.audioFadeOut > Duration.zero) {
        gain *= ((clip.duration - local).inMicroseconds /
                clip.audioFadeOut.inMicroseconds)
            .clamp(0, 1);
      }
      if ((player.volume - gain).abs() > .005) await player.setVolume(gain);
      final forced = _seekEpoch == epoch;
      final tolerance = _playing && !forced ? 500000 * clip.speed : 1000;
      final canCorrect = forced ||
          !_playing ||
          slot.lastCorrection == null ||
          _now - slot.lastCorrection! >= const Duration(seconds: 2);
      if ((!_playing || forced || clip.id != _masterId) &&
          canCorrect &&
          (player.position - target).inMicroseconds.abs() > tolerance) {
        await player.seek(target);
        slot.lastCorrection = _now;
      }
      if (_disposed || epoch != _epoch) return;
      if (_playing && !player.playing) {
        await player.play();
      } else if (!_playing && player.playing) {
        await player.pause();
      }
    }));
    if (_disposed || epoch != _epoch) return;
    _seekEpoch = -1;
    // Preload upcoming media without making the Play button wait for it.
    for (final clip in future) {
      if (!_failed.contains(clip.id)) {
        final slot = _slot(clip);
        if (slot.initialized && slot.player.playing) await slot.player.pause();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _timer?.cancel();
    _clock.stop();
    for (final slot in _slots.values) {
      unawaited(
          slot.ready.then((_) => slot.player.dispose()).catchError((_) {}));
    }
    _slots.clear();
    super.dispose();
  }
}
