import '../../timeline/domain/timeline.dart';

/// Validate the entire AI edit before committing one undoable snapshot.
class TimelineEditBatch {
  static Duration time(Object? value) {
    if (value is! num || !value.isFinite || value < 0 || value > 86400000) {
      throw ArgumentError('Time must be milliseconds between 0 and 86400000.');
    }
    return Duration(microseconds: (value * 1000).round());
  }

  static double number(Object? value) {
    if (value is! num || !value.isFinite) {
      throw ArgumentError('Expected a finite number.');
    }
    return value.toDouble();
  }

  static TimelineState apply(TimelineState state, List<dynamic> edits) {
    if (edits.isEmpty || edits.length > 50) {
      throw ArgumentError('Use 1–50 edits per batch.');
    }
    var next = state;
    for (final raw in edits) {
      if (raw is! Map) throw ArgumentError('Each edit must be an object.');
      final edit = Map<String, dynamic>.from(raw);
      final id = edit['clipId'];
      final clip = next.clips.where((c) => c.id == id).firstOrNull;
      if (clip == null) {
        throw ArgumentError('Unknown clipId. Read trimr_get_project first.');
      }
      switch (edit['op']) {
        case 'move':
          final layer = edit['layerIndex'];
          if (layer is! int) {
            throw ArgumentError('layerIndex must be an integer.');
          }
          next = next.moveClipResolvingCollisions(
              clip.id, time(edit['startMs']), layer);
        case 'trim':
          next = next.trimClip(clip.id,
              trimStart: time(edit['trimStartMs'] ?? 0),
              trimEnd: time(edit['trimEndMs'] ?? 0));
        case 'split':
          final newId = edit['newClipId'];
          if (newId is! String || newId.isEmpty || newId.length > 128) {
            throw ArgumentError('Provide a newClipId, up to 128 characters.');
          }
          next = next.splitClip(clip.id, time(edit['atMs']), newId);
        case 'duplicate':
          final newId = edit['newClipId'];
          if (newId is! String || newId.isEmpty || newId.length > 128) {
            throw ArgumentError('Provide a newClipId, up to 128 characters.');
          }
          next = next.duplicateClip(clip.id, newId);
        case 'delete':
          next = next.removeClip(clip.id);
        case 'volume':
          if (!clip.hasAudio) throw ArgumentError('Clip has no audio.');
          next = next.replaceClip(clip.copyWith(volume: number(edit['value'])));
        case 'speed':
          next = next.changeSpeed(clip.id, number(edit['value']));
        case 'fades':
          final vi =
              time(edit['videoInMs'] ?? clip.style.fadeIn.inMilliseconds);
          final vo =
              time(edit['videoOutMs'] ?? clip.style.fadeOut.inMilliseconds);
          final ai = time(edit['audioInMs'] ?? clip.audioFadeIn.inMilliseconds);
          final ao =
              time(edit['audioOutMs'] ?? clip.audioFadeOut.inMilliseconds);
          if ((vi + vo) > clip.duration || (ai + ao) > clip.duration) {
            throw ArgumentError('Fade pairs must fit within the clip.');
          }
          if (clip.isAudio &&
              (edit.containsKey('videoInMs') ||
                  edit.containsKey('videoOutMs'))) {
            throw ArgumentError('Audio clips have no video fade.');
          }
          if (!clip.hasAudio &&
              (edit.containsKey('audioInMs') ||
                  edit.containsKey('audioOutMs'))) {
            throw ArgumentError('Clip has no audio fade.');
          }
          next = next.replaceClip(clip.copyWith(
              style: clip.style.copyWith(fadeIn: vi, fadeOut: vo),
              audioFadeIn: ai,
              audioFadeOut: ao));
        case 'transform':
          if (clip.isAudio) {
            throw ArgumentError('Audio clips have no visual transform.');
          }
          double? optional(String key) =>
              edit.containsKey(key) ? number(edit[key]) : null;
          next = next.replaceClip(clip.copyWith(
              style: clip.style.copyWith(
                  x: optional('x'),
                  y: optional('y'),
                  width: optional('width'),
                  height: optional('height'),
                  opacity: optional('opacity'))));
        case 'effect':
          if (clip.isAudio) {
            throw ArgumentError('Audio clips have no visual effect.');
          }
          final effect = ClipEffect.values
              .where((e) => e.name == edit['value'])
              .firstOrNull;
          if (effect == null) throw ArgumentError('Unknown effect.');
          next = next.replaceClip(
              clip.copyWith(style: clip.style.copyWith(effect: effect)));
        default:
          throw ArgumentError('Unsupported edit operation.');
      }
    }
    return next.reconcileTransitions();
  }
}
