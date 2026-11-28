import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../timeline/domain/timeline.dart';
import '../data/media_visual_service.dart';

class CompositionPreview extends StatefulWidget {
  const CompositionPreview(
      {super.key,
      required this.state,
      required this.visuals,
      required this.selectedId,
      required this.onSelect,
      required this.onTransform,
      required this.onEditStart,
      required this.onEditEnd,
      this.renderedVideo,
      this.liveVideo,
      this.liveAspectRatio,
      this.liveClipId,
      this.liveLayers = const {},
      this.liveAspectRatios = const {},
      this.livePlayback = false,
      this.enabled = true});
  final TimelineState state;
  final Map<String, MediaVisuals> visuals;
  final String? selectedId, liveClipId;
  final Widget? renderedVideo, liveVideo;
  final double? liveAspectRatio;
  final Map<String, Widget> liveLayers;
  final Map<String, double> liveAspectRatios;
  final bool livePlayback;
  final bool enabled;
  final ValueChanged<String> onSelect;
  final void Function(String, VisualStyle) onTransform;
  final VoidCallback onEditStart, onEditEnd;

  @override
  State<CompositionPreview> createState() => _CompositionPreviewState();
}

class _CompositionPreviewState extends State<CompositionPreview> {
  TimelineState get state => widget.state;
  Map<String, MediaVisuals> get visuals => widget.visuals;
  String? get selectedId => widget.selectedId;
  String? get liveClipId => widget.liveClipId;
  Widget? get liveVideo => widget.liveVideo;
  Widget? get renderedVideo => _draft == null ? widget.renderedVideo : null;
  bool get enabled => widget.enabled;
  void onSelect(String id) => widget.onSelect(id);

  String? _editingId;
  VisualStyle? _origin, _draft;
  Offset _pointerOrigin = Offset.zero;

  void _start(VideoClip clip, DragStartDetails event) {
    widget.onEditStart();
    setState(() {
      _editingId = clip.id;
      _origin = _draft = clip.style;
      _pointerOrigin = event.globalPosition;
    });
  }

  void _update(DragUpdateDetails event, BoxConstraints bounds,
      {bool resize = false}) {
    final origin = _origin;
    if (origin == null || bounds.maxWidth <= 0 || bounds.maxHeight <= 0) return;
    final delta = event.globalPosition - _pointerOrigin;
    setState(() {
      _draft = resize
          ? origin.copyWith(
              width: (origin.width + delta.dx / bounds.maxWidth)
                  .clamp(.05, 1 - origin.x),
              height: (origin.height + delta.dy / bounds.maxHeight)
                  .clamp(.05, 1 - origin.y))
          : origin.copyWith(
              x: (origin.x + delta.dx / bounds.maxWidth)
                  .clamp(0, 1 - origin.width),
              y: (origin.y + delta.dy / bounds.maxHeight)
                  .clamp(0, 1 - origin.height));
    });
  }

  void _finish({bool cancel = false}) {
    if (_editingId == null) return;
    final id = _editingId!;
    final draft = _draft!;
    final origin = _origin!;
    setState(() {
      _editingId = null;
      _origin = _draft = null;
    });
    if (!cancel &&
        (draft.x != origin.x ||
            draft.y != origin.y ||
            draft.width != origin.width ||
            draft.height != origin.height)) {
      widget.onTransform(id, draft);
    }
    widget.onEditEnd();
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, bounds) {
        if (!enabled && renderedVideo != null) {
          return ColoredBox(color: Colors.black, child: renderedVideo!);
        }
        final orderById = {
          for (var i = 0; i < state.clips.length; i++) state.clips[i].id: i
        };
        final clips = state.clips
            .where((clip) =>
                !clip.isAudio &&
                clip.timelineStart <= state.playheadPosition &&
                clip.timelineEnd > state.playheadPosition)
            .map((clip) => clip.id == _editingId
                ? clip.copyWith(style: _draft)
                : clip.copyWith(
                    style: clip
                        .styleAt(state.playheadPosition - clip.timelineStart)))
            .toList()
          ..sort((a, b) {
            final order = a.layerIndex.compareTo(b.layerIndex);
            return order == 0
                ? orderById[a.id]!.compareTo(orderById[b.id]!)
                : order;
          });
        return ColoredBox(
            color: Colors.black,
            child: ClipRect(
                child: Stack(children: [
              if (renderedVideo != null) Positioned.fill(child: renderedVideo!),
              if (clips.isEmpty && renderedVideo == null)
                const Center(child: Text('No video at playhead')),
              for (final clip in clips) ...[
                if (renderedVideo == null)
                  Positioned(
                      left: clip.style.x * bounds.maxWidth,
                      top: clip.style.y * bounds.maxHeight,
                      width: clip.style.width * bounds.maxWidth,
                      height: clip.style.height * bounds.maxHeight,
                      child: IgnorePointer(
                          child: RepaintBoundary(child: _content(clip)))),
                if (enabled && selectedId != clip.id)
                  Positioned(
                      left: clip.style.x * bounds.maxWidth,
                      top: clip.style.y * bounds.maxHeight,
                      width: clip.style.width * bounds.maxWidth,
                      height: clip.style.height * bounds.maxHeight,
                      child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelect(clip.id))),
                if (enabled && selectedId == clip.id)
                  Positioned(
                      left: clip.style.x * bounds.maxWidth,
                      top: clip.style.y * bounds.maxHeight,
                      width: clip.style.width * bounds.maxWidth,
                      height: clip.style.height * bounds.maxHeight,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (event) => _start(clip, event),
                        onPanEnd: (_) => _finish(),
                        onPanCancel: () => _finish(cancel: true),
                        onPanUpdate: (event) => _update(event, bounds),
                        child: Container(
                            decoration: BoxDecoration(
                                border:
                                    Border.all(color: const Color(0xff66e2d5))),
                            child: Stack(clipBehavior: Clip.none, children: [
                              Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Semantics(
                                      label: 'Resize overlay',
                                      child: GestureDetector(
                                        key: ValueKey('resize_${clip.id}'),
                                        behavior: HitTestBehavior.opaque,
                                        onPanStart: (event) =>
                                            _start(clip, event),
                                        onPanEnd: (_) => _finish(),
                                        onPanCancel: () =>
                                            _finish(cancel: true),
                                        onPanUpdate: (event) => _update(
                                            event, bounds,
                                            resize: true),
                                        child: SizedBox(
                                            width: 48,
                                            height: 48,
                                            child: Align(
                                                alignment:
                                                    Alignment.bottomRight,
                                                child: Container(
                                                    width: 24,
                                                    height: 24,
                                                    color:
                                                        const Color(0xff66e2d5),
                                                    child: const Icon(
                                                        Icons.open_in_full,
                                                        size: 14,
                                                        color: Colors.black)))),
                                      ))),
                            ])),
                      )),
              ],
              if (!widget.livePlayback &&
                  renderedVideo == null &&
                  clips.isNotEmpty)
                const Positioned(
                    left: 8,
                    top: 6,
                    child: IgnorePointer(
                        child: Text('DRAFT PREVIEW',
                            style: TextStyle(
                                fontSize: 9, color: Colors.white54)))),
            ])));
      });

  Widget _content(VideoClip clip) {
    final media = visuals[clip.id];
    String? path;
    if (clip.isImage) {
      path = clip.filePath;
    } else if (media != null && media.thumbnails.isNotEmpty) {
      final source = clip.sourceStart +
          (state.playheadPosition - clip.timelineStart) * clip.speed;
      final span = media.sourceDuration ?? clip.sourceDuration;
      final fraction = span.inMicroseconds == 0
          ? 0.0
          : (source - (media.sourceStart ?? clip.sourceStart)).inMicroseconds /
              span.inMicroseconds;
      final index = (fraction * media.thumbnails.length)
          .floor()
          .clamp(0, media.thumbnails.length - 1);
      path = media.thumbnails[index];
    }
    final live = widget.liveLayers[clip.id] ??
        (liveClipId == clip.id ? liveVideo : null);
    final aspect = widget.liveAspectRatios[clip.id] ?? widget.liveAspectRatio;
    Widget content = live ??
        (path != null
            ? Image.file(File(path),
                fit: clip.style.fill ? BoxFit.cover : BoxFit.contain,
                errorBuilder: (_, error, stack) =>
                    const Center(child: Icon(Icons.broken_image_outlined)))
            : const Center(
                child: Icon(Icons.movie_outlined, color: Colors.white38)));
    if (live != null && clip.style.fill && aspect != null) {
      content = ClipRect(
          child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(width: aspect * 100, height: 100, child: live)));
    }
    if (clip.style.quarterTurns != 0) {
      content =
          RotatedBox(quarterTurns: clip.style.quarterTurns, child: content);
    }
    if (clip.style.flipX || clip.style.flipY) {
      content = Transform.flip(
          flipX: clip.style.flipX, flipY: clip.style.flipY, child: content);
    }
    if (clip.style.effect == ClipEffect.monochrome) {
      content = ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            .2126,
            .7152,
            .0722,
            0,
            0,
            .2126,
            .7152,
            .0722,
            0,
            0,
            .2126,
            .7152,
            .0722,
            0,
            0,
            0,
            0,
            0,
            1,
            0
          ]),
          child: content);
    } else if (clip.style.effect == ClipEffect.sepia) {
      content = ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            .393,
            .769,
            .189,
            0,
            0,
            .349,
            .686,
            .168,
            0,
            0,
            .272,
            .534,
            .131,
            0,
            0,
            0,
            0,
            0,
            1,
            0
          ]),
          child: content);
    } else if (clip.style.effect == ClipEffect.blur) {
      content = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
          child: content);
    } else if (clip.style.effect == ClipEffect.vivid) {
      content = ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            1.5,
            -.2,
            -.1,
            0,
            -8,
            -.1,
            1.4,
            -.1,
            0,
            -8,
            -.1,
            -.2,
            1.5,
            0,
            -8,
            0,
            0,
            0,
            1,
            0
          ]),
          child: content);
    }
    var alpha = clip.style.opacity;
    final local = (state.playheadPosition - clip.timelineStart).inMicroseconds;
    final fades = clip.style.fadesFor(clip.duration);
    if (fades.fadeIn > Duration.zero) {
      alpha *= (local / fades.fadeIn.inMicroseconds).clamp(0, 1);
    }
    if (fades.fadeOut > Duration.zero) {
      alpha *= ((clip.duration.inMicroseconds - local) /
              fades.fadeOut.inMicroseconds)
          .clamp(0, 1);
    }
    if (!clip.personCutout && !clip.isImage && clip.style.isFullFrame) {
      content = ColoredBox(color: Colors.black, child: content);
    }
    return Opacity(opacity: alpha, child: content);
  }
}
