import '../../automation/domain/timeline_edit_batch.dart';
import '../../timeline/domain/timeline.dart';

class AiEditorContext {
  const AiEditorContext(
      {required this.projectId,
      required this.revision,
      required this.state,
      this.selectedClipId,
      this.canUndo = false,
      this.busy = false});
  final String projectId;
  final int revision;
  final TimelineState state;
  final String? selectedClipId;
  final bool canUndo, busy;
  bool matches(AiEditorContext other) =>
      projectId == other.projectId &&
      revision == other.revision &&
      selectedClipId == other.selectedClipId &&
      state.playheadPosition == other.state.playheadPosition;

  /// Explicit allowlist: neither local paths nor media bytes leave the device.
  Map<String, dynamic> toJson() => {
        'projectId': projectId,
        'revision': revision,
        'selectedClipId': selectedClipId,
        'playheadMs': state.playheadPosition.inMicroseconds / 1000,
        'durationMs': state.duration.inMicroseconds / 1000,
        'canvasWidth': state.canvasWidth,
        'canvasHeight': state.canvasHeight,
        'clips': state.clips
            .map((c) => {
                  'id': c.id,
                  'label': c.label,
                  'isAudio': c.isAudio,
                  'isImage': c.isImage,
                  'hasAudio': c.hasAudio,
                  'startMs': c.timelineStart.inMicroseconds / 1000,
                  'durationMs': c.duration.inMicroseconds / 1000,
                  'sourceStartMs': c.sourceStart.inMicroseconds / 1000,
                  'layerIndex': c.layerIndex,
                  'volume': c.volume,
                  'speed': c.speed,
                  'style': c.style.toJson(),
                  'audioFadeInMs': c.audioFadeIn.inMicroseconds / 1000,
                  'audioFadeOutMs': c.audioFadeOut.inMicroseconds / 1000,
                  'hasKeyframes': c.keyframes.isNotEmpty,
                })
            .toList(),
      };
}

class AiEditPlan {
  AiEditPlan(
      {required this.message,
      required List<Map<String, dynamic>> edits,
      this.seek,
      this.export = false})
      : edits = List.unmodifiable(
            edits.map((e) => Map<String, dynamic>.unmodifiable(e))) {
    if (message.length > 4000 || edits.length > 50) {
      throw ArgumentError('AI plan is too large.');
    }
  }
  final String message;
  final List<Map<String, dynamic>> edits;
  final Duration? seek;
  final bool export;
  bool get hasActions => edits.isNotEmpty || seek != null || export;

  factory AiEditPlan.fromJson(Map<String, dynamic> json) {
    if (json.keys.any(
            (k) => !['message', 'edits', 'seekMs', 'export'].contains(k)) ||
        json['message'] is! String ||
        json['edits'] is! List ||
        json['export'] is! bool) {
      throw const FormatException('AI returned an invalid edit plan.');
    }
    final raw = json['edits'] as List;
    if (raw.length > 50 || raw.any((e) => e is! Map)) {
      throw const FormatException('Invalid edit list.');
    }
    return AiEditPlan(
        message: json['message'] as String,
        edits: raw.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
        seek: json['seekMs'] == null
            ? null
            : TimelineEditBatch.time(json['seekMs']),
        export: json['export'] as bool);
  }

  TimelineState preview(AiEditorContext context) {
    final result = edits.isEmpty
        ? context.state
        : TimelineEditBatch.apply(context.state, edits);
    if (seek != null && seek! > result.duration) {
      throw ArgumentError('Proposed playhead is outside the timeline.');
    }
    if (export && result.clips.isEmpty) {
      throw ArgumentError('Cannot export an empty project.');
    }
    final position = seek ?? context.state.playheadPosition;
    return result.seek(position > result.duration ? result.duration : position);
  }

  String describeEdit(Map<String, dynamic> edit, AiEditorContext context) {
    final clip =
        context.state.clips.where((c) => c.id == edit['clipId']).firstOrNull;
    final name = clip == null
        ? '${edit['clipId']}'
        : clip.label.isNotEmpty
            ? clip.label
            : clip.isAudio
                ? 'Audio clip'
                : 'Video clip';
    String sec(Object? ms) =>
        '${((ms as num? ?? 0) / 1000).toStringAsFixed(2)} s';
    return switch (edit['op']) {
      'split' => 'Split $name at ${sec(edit['atMs'])}',
      'trim' =>
        'Trim $name: ${sec(edit['trimStartMs'])} from start, ${sec(edit['trimEndMs'])} from end',
      'move' =>
        'Move $name to ${sec(edit['startMs'])}, layer ${(edit['layerIndex'] as int) + 1}',
      'duplicate' => 'Duplicate $name',
      'delete' => 'Remove $name from the timeline',
      'volume' =>
        'Set $name volume to ${((edit['value'] as num) * 100).round()}%',
      'speed' => 'Set $name speed to ${edit['value']}×',
      'fades' =>
        'Adjust $name fades: ${edit.entries.where((e) => e.key.endsWith('Ms')).map((e) => '${e.key.replaceAll('Ms', '')} ${sec(e.value)}').join(', ')}',
      'transform' => 'Adjust $name position, size or opacity',
      'effect' => 'Apply ${edit['value']} effect to $name',
      _ => throw ArgumentError('Unsupported proposed edit.'),
    };
  }
}
