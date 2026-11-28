import 'dart:math' as math;
import 'dart:io';
import 'package:flutter/material.dart';
import '../../timeline/domain/timeline.dart';
import '../../timeline/domain/timeline_snapper.dart';
import '../data/media_visual_service.dart';

typedef TimelineWidget = TimelineTracks;

class TimelineTracks extends StatefulWidget {
  const TimelineTracks(
      {super.key,
      required this.state,
      required this.selectedId,
      required this.onSelect,
      required this.onSeek,
      required this.onMove,
      required this.onTrim,
      this.onEditStart,
      this.onEditEnd,
      this.onKeyframeTap,
      this.onZoomChanged,
      this.snapping = true,
      this.visuals = const {},
      this.pixelsPerSecond = 40});
  final TimelineState state;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final ValueChanged<Duration> onSeek;
  final void Function(String, Duration, int) onMove;
  final void Function(String, Duration, Duration) onTrim;
  final double pixelsPerSecond;
  final ValueChanged<double>? onZoomChanged;
  final VoidCallback? onEditStart;
  final VoidCallback? onEditEnd;
  final void Function(String clipId, Duration sourceTime)? onKeyframeTap;
  final bool snapping;
  final Map<String, MediaVisuals> visuals;
  @override
  State<TimelineTracks> createState() => _TimelineTracksState();
}

class _TimelineTracksState extends State<TimelineTracks> {
  TimelineState get state => widget.state;
  String? get selectedId => widget.selectedId;
  double get pixelsPerSecond => _localZoom ?? widget.pixelsPerSecond;
  double? _localZoom;
  double _scaleStart = 40;
  Offset _longDelta = Offset.zero;
  String? _longClipId;
  final ScrollController _scroll = ScrollController();
  double _anchorTime = 0;
  @override
  void didUpdateWidget(covariant TimelineTracks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pixelsPerSecond != widget.pixelsPerSecond) _localZoom = null;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  ValueChanged<String> get onSelect => widget.onSelect;
  ValueChanged<Duration> get onSeek => widget.onSeek;
  void Function(String, Duration, int) get onMove => widget.onMove;
  void Function(String, Duration, Duration) get onTrim => widget.onTrim;
  VoidCallback? get onEditStart => widget.onEditStart;
  VoidCallback? get onEditEnd => widget.onEditEnd;
  double _dragOrigin = 0;
  double _dragDelta = 0;
  Duration _trimOrigin = Duration.zero;
  double _trimDelta = 0;
  Duration _trimApplied = Duration.zero;
  Duration _trimDuration = Duration.zero;
  VideoClip? _trimSnapshot;

  void _trim(VideoClip clip, double delta, bool leading) {
    _trimDelta += delta;
    var target = time(x(_trimOrigin) + _trimDelta);
    if (widget.snapping) {
      target = TimelineSnapper.edge(state, clip.id, target, time(8));
    }
    final original = _trimSnapshot ?? clip;
    final available = leading
        ? math.min(original.timelineStart.inMicroseconds,
            (original.sourceStart.inMicroseconds / original.speed).floor())
        : original.isImage
            ? 3600000000
            : original.sourceLimit == null
                ? 0
                : math.max(
                    0,
                    ((original.sourceLimit! - original.sourceEnd)
                                .inMicroseconds /
                            original.speed)
                        .floor());
    final desired = leading ? target - _trimOrigin : _trimOrigin - target;
    final total = Duration(
        microseconds: desired.inMicroseconds
            .clamp(-available, _trimDuration.inMicroseconds - 1000));
    final amount = total - _trimApplied;
    // Pointer events can arrive before the parent rebuilds this clip.
    // Track what was already sent rather than trimming a stale snapshot twice.
    if (amount != Duration.zero && amount < _trimDuration - _trimApplied) {
      onTrim(clip.id, leading ? amount : Duration.zero,
          leading ? Duration.zero : amount);
      _trimApplied = total;
    }
  }

  double x(Duration time) => time.inMicroseconds / 1000000 * pixelsPerSecond;
  Duration time(double x) => Duration(
      microseconds: (math.max(0, x) / pixelsPerSecond * 1000000).round());

  @override
  Widget build(BuildContext context) {
    final videoLayers = math.max(
        3,
        state.clips.fold(
            0,
            (int highest, clip) => clip.isAudio
                ? highest
                : math.max(highest, clip.layerIndex + 1)));
    final audioLayers = math.max(
        2,
        state.clips.fold(
            0,
            (int highest, clip) => !clip.isAudio
                ? highest
                : math.max(highest, clip.layerIndex + 1)));
    final layers = videoLayers + audioLayers;
    final width = math.max(600.0, x(state.duration) + 300);
    return GestureDetector(
        onScaleStart: (event) {
          _scaleStart = pixelsPerSecond;
          _anchorTime = ((_scroll.hasClients ? _scroll.offset : 0) +
                  event.localFocalPoint.dx) /
              pixelsPerSecond;
        },
        onScaleUpdate: (event) {
          if (event.pointerCount < 2) return;
          final zoom = (_scaleStart * event.scale).clamp(10.0, 320.0);
          setState(() => _localZoom = zoom);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scroll.hasClients) {
              _scroll.jumpTo((_anchorTime * zoom - event.localFocalPoint.dx)
                  .clamp(0, _scroll.position.maxScrollExtent));
            }
          });
        },
        onScaleEnd: (_) => widget.onZoomChanged?.call(pixelsPerSecond),
        child: Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                  width: width,
                  child: SingleChildScrollView(
                    child: SizedBox(
                        height: 32 + layers * 72.0,
                        child: Stack(children: [
                          Positioned.fill(
                              child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (event) =>
                                onSeek(time(event.localPosition.dx)),
                            child: CustomPaint(
                                painter: _Grid(pixelsPerSecond, layers)),
                          )),
                          for (var row = 0; row < layers; row++)
                            Positioned(
                                left: 4,
                                top: 33 + row * 72.0,
                                child: IgnorePointer(
                                    child: Text(
                                        row < videoLayers
                                            ? 'V${row + 1}'
                                            : 'A${row - videoLayers + 1}',
                                        style: const TextStyle(
                                            fontSize: 10,
                                            color: Colors.white38)))),
                          for (var second = 0;
                              second * pixelsPerSecond < width;
                              second += 5)
                            Positioned(
                                left: second * pixelsPerSecond + 3,
                                top: 4,
                                child: Text('${second}s',
                                    style: const TextStyle(fontSize: 11))),
                          for (final clip in state.clips)
                            Positioned(
                                left: math.max(
                                    0,
                                    x(clip.timelineStart) +
                                        (_longClipId == clip.id
                                            ? _longDelta.dx
                                            : 0)),
                                top: 46 +
                                    (clip.layerIndex +
                                            (clip.isAudio ? videoLayers : 0)) *
                                        72.0 +
                                    (_longClipId == clip.id
                                        ? _longDelta.dy
                                        : 0),
                                width: math.max(2, x(clip.duration)),
                                height: 50,
                                child: GestureDetector(
                                  onLongPressStart: (_) {
                                    _longDelta = Offset.zero;
                                    _longClipId = clip.id;
                                    onSelect(clip.id);
                                    onEditStart?.call();
                                  },
                                  onLongPressMoveUpdate: (event) {
                                    setState(() =>
                                        _longDelta = event.offsetFromOrigin);
                                  },
                                  onLongPressEnd: (_) {
                                    final proposed = time(
                                        x(clip.timelineStart) + _longDelta.dx);
                                    final layer = math.max(
                                        0,
                                        clip.layerIndex +
                                            (_longDelta.dy / 72).round());
                                    onMove(
                                        clip.id,
                                        widget.snapping
                                            ? TimelineSnapper.start(
                                                state, clip, proposed, time(8))
                                            : proposed,
                                        layer);
                                    setState(() {
                                      _longDelta = Offset.zero;
                                      _longClipId = null;
                                    });
                                    onEditEnd?.call();
                                  },
                                  onLongPressCancel: () {
                                    setState(() {
                                      _longDelta = Offset.zero;
                                      _longClipId = null;
                                    });
                                    onEditEnd?.call();
                                  },
                                  onTap: () => onSelect(clip.id),
                                  onHorizontalDragStart: (_) {
                                    _dragOrigin = x(clip.timelineStart);
                                    _dragDelta = 0;
                                    onEditStart?.call();
                                  },
                                  onHorizontalDragEnd: (_) => onEditEnd?.call(),
                                  onHorizontalDragCancel: onEditEnd,
                                  onHorizontalDragUpdate: (event) {
                                    _dragDelta += event.delta.dx;
                                    final proposed =
                                        time(_dragOrigin + _dragDelta);
                                    onMove(
                                        clip.id,
                                        widget.snapping
                                            ? TimelineSnapper.start(
                                                state, clip, proposed, time(8))
                                            : proposed,
                                        clip.layerIndex);
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                        color: selectedId == clip.id
                                            ? Colors.teal
                                            : clip.isAudio
                                                ? Colors.deepPurple
                                                : Colors.blueGrey,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: selectedId == clip.id
                                                ? Colors.white
                                                : Colors.transparent,
                                            width: 2)),
                                    child: ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              if (widget.visuals[clip.id] !=
                                                  null)
                                                IgnorePointer(
                                                    child: RepaintBoundary(
                                                        child: _visual(
                                                            clip,
                                                            widget.visuals[
                                                                clip.id]!))),
                                              LayoutBuilder(builder:
                                                  (context, constraints) {
                                                final handleWidth = math.min(
                                                    12.0,
                                                    constraints.maxWidth / 3);
                                                return Row(children: [
                                                  _handle(
                                                      'Trim start ${clip.id}',
                                                      handleWidth,
                                                      (delta) => _trim(
                                                          clip, delta, true),
                                                      onStart: () {
                                                    _trimOrigin =
                                                        clip.timelineStart;
                                                    _trimDelta = 0;
                                                    _trimApplied =
                                                        Duration.zero;
                                                    _trimDuration =
                                                        clip.duration;
                                                    _trimSnapshot = clip;
                                                  }),
                                                  Expanded(
                                                      child: Align(
                                                          alignment:
                                                              Alignment.topLeft,
                                                          child: ClipRect(
                                                              child: Text(
                                                                  clip.label.isNotEmpty
                                                                      ? clip
                                                                          .label
                                                                      : clip
                                                                          .filePath
                                                                          .split(RegExp(
                                                                              r'[/\\]'))
                                                                          .last,
                                                                  maxLines: 1,
                                                                  style: const TextStyle(
                                                                      fontSize:
                                                                          10,
                                                                      height:
                                                                          1.3,
                                                                      backgroundColor:
                                                                          Color(
                                                                              0xcc133d42)),
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis)))),
                                                  _handle(
                                                      'Trim end ${clip.id}',
                                                      handleWidth,
                                                      (delta) => _trim(
                                                          clip, delta, false),
                                                      onStart: () {
                                                    _trimOrigin =
                                                        clip.timelineEnd;
                                                    _trimDelta = 0;
                                                    _trimApplied =
                                                        Duration.zero;
                                                    _trimDuration =
                                                        clip.duration;
                                                    _trimSnapshot = clip;
                                                  }),
                                                ]);
                                              }),
                                            ])),
                                  ),
                                )),
                          Positioned(
                              left: x(state.playheadPosition),
                              top: 0,
                              bottom: 0,
                              child: GestureDetector(
                                  onHorizontalDragUpdate: (event) => onSeek(
                                      time(x(state.playheadPosition) +
                                          event.delta.dx)),
                                  child: Container(
                                      width: 12,
                                      color: Colors.transparent,
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                          width: 2, color: Colors.redAccent)))),
                          // Paint keys above the playhead so a key at the playhead is tappable.
                          for (final clip
                              in state.clips.where((c) => !c.isAudio))
                            for (final key in clip.keyframes.where((k) =>
                                k.sourceTime >= clip.sourceStart &&
                                k.sourceTime < clip.sourceEnd))
                              _keyframeMarker(clip, key),
                        ])),
                  )),
            )));
  }

  Widget _keyframeMarker(VideoClip clip, VisualKeyframe key) {
    final position = clip.timelineStart +
        (key.sourceTime - clip.sourceStart) * (1 / clip.speed);
    final center = x(position);
    final left = math.max(0.0, center - 20);
    var tapped = key;
    final active = selectedId == clip.id &&
        (state.playheadPosition - position).inMicroseconds.abs() <=
            500000 / state.output.fps;
    return Positioned(
      left: left,
      top: 51 + clip.layerIndex * 72.0,
      width: 40,
      height: 40,
      child: Semantics(
        button: true,
        selected: active,
        label:
            'Keyframe ${clip.id} at ${(position.inMicroseconds / 1000000).toStringAsFixed(2)} seconds',
        child: GestureDetector(
          key: ValueKey('keyframe_${clip.id}_${key.sourceTime.inMicroseconds}'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (event) {
            // Overlapping touch targets should select the nearest visible diamond.
            final pointer = left + event.localPosition.dx;
            var distance = (center - pointer).abs();
            for (final candidate in clip.keyframes) {
              if (candidate.sourceTime < clip.sourceStart ||
                  candidate.sourceTime >= clip.sourceEnd) {
                continue;
              }
              final at = clip.timelineStart +
                  (candidate.sourceTime - clip.sourceStart) * (1 / clip.speed);
              final next = (x(at) - pointer).abs();
              if (next < distance) {
                tapped = candidate;
                distance = next;
              }
            }
          },
          onTap: () {
            if (widget.onKeyframeTap != null) {
              widget.onKeyframeTap!(clip.id, tapped.sourceTime);
            } else {
              onSelect(clip.id);
              onSeek(clip.timelineStart +
                  (tapped.sourceTime - clip.sourceStart) * (1 / clip.speed));
            }
          },
          child: Stack(children: [
            Positioned(
              left: (center - left - 7).clamp(0, 26),
              top: 13,
              child: Icon(Icons.diamond,
                  size: 14,
                  color: active ? const Color(0xffffc857) : Colors.white,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 3)]),
            )
          ]),
        ),
      ),
    );
  }

  Widget _visual(VideoClip clip, MediaVisuals media) {
    if (clip.isAudio && media.waveform != null) {
      return Opacity(
          opacity: .7,
          child: Image.file(File(media.waveform!),
              fit: BoxFit.fill,
              errorBuilder: (_, error, stack) => const SizedBox.shrink()));
    }
    if (media.thumbnails.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: LayoutBuilder(builder: (context, constraints) {
        final tiles = (constraints.maxWidth / 48).ceil().clamp(1, 600);
        String frameAt(int index) {
          final start = media.sourceStart ?? clip.sourceStart;
          final span = media.sourceDuration ?? clip.sourceDuration;
          final source =
              clip.sourceStart + clip.sourceDuration * (index / tiles);
          final sample = ((source - start).inMicroseconds /
                  math.max(1, span.inMicroseconds) *
                  media.thumbnails.length)
              .floor()
              .clamp(0, media.thumbnails.length - 1);
          return media.thumbnails[sample];
        }

        return Row(children: [
          for (var index = 0; index < tiles; index++)
            Expanded(
                child: ClipRect(
                    child: Image.file(
              File(frameAt(index)),
              fit: BoxFit.cover,
              height: double.infinity,
              cacheWidth: 128,
              gaplessPlayback: true,
              errorBuilder: (_, error, stack) =>
                  const ColoredBox(color: Color(0xff244246)),
            ))),
        ]);
      }),
    );
  }

  Widget _handle(String label, double width, ValueChanged<double> onDrag,
          {VoidCallback? onStart}) =>
      Semantics(
          label: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (event) => onDrag(event.delta.dx),
            onHorizontalDragStart: (_) {
              onStart?.call();
              onEditStart?.call();
            },
            onHorizontalDragEnd: (_) => onEditEnd?.call(),
            onHorizontalDragCancel: onEditEnd,
            child: SizedBox(
                width: width,
                height: 60,
                child: const ClipRect(
                    child:
                        Center(child: Icon(Icons.drag_indicator, size: 12)))),
          ));
}

class _Grid extends CustomPainter {
  _Grid(this.scale, this.layers);
  final double scale;
  final int layers;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white12;
    for (double x = 0; x < size.width; x += scale) {
      canvas.drawLine(Offset(x, 28), Offset(x, size.height), paint);
    }
    for (var row = 0; row <= layers; row++) {
      final y = 32 + row * 72.0;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_Grid old) => old.scale != scale || old.layers != layers;
}
