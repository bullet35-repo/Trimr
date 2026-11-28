import 'text_appearance.dart';
export 'text_appearance.dart';
import 'visual_keyframe.dart';
export 'visual_keyframe.dart';
import 'visual_style.dart';
import '../../transitions/domain/gl_transition.dart';
export 'visual_style.dart';

/// An immutable media placement. All time values use [Duration].
class VideoClip {
  VideoClip({
    required this.id,
    required this.filePath,
    required this.timelineStart,
    required this.duration,
    required this.layerIndex,
    this.sourceStart = Duration.zero,
    this.sourceLimit,
    this.audioFadeIn = Duration.zero,
    this.audioFadeOut = Duration.zero,
    this.denoise = false,
    this.personCutout = false,
    this.speed = 1,
    this.volume = 1,
    this.isAudio = false,
    this.hasAudio = true,
    this.isImage = false,
    this.label = '',
    this.textColorArgb = 0xffffffff,
    this.textAppearance = const TextAppearance(),
    this.glTransition,
    List<VisualKeyframe> keyframes = const [],
    VisualStyle? style,
  })  : keyframes = List.unmodifiable(keyframes),
        style = style ?? VisualStyle() {
    if (keyframes.length > 32 ||
        keyframes.any((k) => k.sourceTime.isNegative)) {
      throw ArgumentError('Use at most 32 nonnegative keyframes.');
    }
    for (var i = 1; i < keyframes.length; i++) {
      if (keyframes[i].sourceTime <= keyframes[i - 1].sourceTime) {
        throw ArgumentError(
            'Keyframes must have unique increasing timestamps.');
      }
    }
    if (keyframes.isNotEmpty && this.style.fill) {
      throw ArgumentError('Disable center crop before animating size.');
    }
    if (id.trim().isEmpty || filePath.trim().isEmpty) {
      throw ArgumentError('Clip id and file path must be nonempty.');
    }
    if (audioFadeIn.isNegative ||
        audioFadeOut.isNegative ||
        (sourceLimit != null &&
            sourceEnd > sourceLimit! + const Duration(microseconds: 4))) {
      throw ArgumentError("Source bounds or audio fades are invalid");
    }
    if (timelineStart.isNegative ||
        sourceStart.isNegative ||
        duration <= Duration.zero ||
        layerIndex < 0 ||
        layerIndex > 63 ||
        !speed.isFinite ||
        speed < 0.25 ||
        speed > 4 ||
        !volume.isFinite ||
        volume < 0 ||
        volume > 2 ||
        (isAudio && !hasAudio) ||
        (isImage && (isAudio || hasAudio)) ||
        textColorArgb < 0 ||
        textColorArgb > 0xffffffff) {
      throw ArgumentError('Invalid clip time range or layer index.');
    }
  }

  final Duration? sourceLimit;
  final Duration audioFadeIn, audioFadeOut;
  final bool denoise;
  final bool personCutout;
  final List<VisualKeyframe> keyframes;
  VisualStyle styleAt(Duration local) =>
      interpolateFrames(keyframes, sourceStart + local * speed, style);
  VideoClip keyframeAt(Duration local, VisualStyle value) {
    final time = sourceStart + local * speed;
    if (local < Duration.zero || local >= duration) {
      throw ArgumentError('Place the playhead inside the clip.');
    }
    final frames = [
      for (final k in keyframes)
        if (k.sourceTime != time) k,
      VisualKeyframe(time, value)
    ]..sort((a, b) => a.sourceTime.compareTo(b.sourceTime));
    return copyWith(style: value, keyframes: frames, clearGlTransition: true);
  }

  final String id;
  final String filePath;
  final Duration timelineStart;
  final Duration duration;
  final int layerIndex;
  final double speed;
  final double volume;
  final bool isAudio;
  final bool hasAudio;
  final bool isImage;
  final String label;
  final int textColorArgb;
  final TextAppearance textAppearance;
  final GlTransitionSpec? glTransition;
  final VisualStyle style;

  /// Offset into the source file; retained when trimming the leading edge.
  final Duration sourceStart;

  Duration get timelineEnd => timelineStart + duration;
  Duration get sourceDuration => duration * speed;
  Duration get sourceEnd => sourceStart + sourceDuration;

  VideoClip copyWith(
          {TextAppearance? textAppearance,
          Duration? sourceLimit,
          List<VisualKeyframe>? keyframes,
          Duration? audioFadeIn,
          Duration? audioFadeOut,
          bool? denoise,
          bool? personCutout,
          String? id,
          Duration? timelineStart,
          Duration? duration,
          int? layerIndex,
          Duration? sourceStart,
          double? speed,
          double? volume,
          String? filePath,
          String? label,
          VisualStyle? style,
          int? textColorArgb,
          GlTransitionSpec? glTransition,
          bool clearGlTransition = false}) =>
      VideoClip(
        textAppearance: textAppearance ?? this.textAppearance,
        keyframes: keyframes ?? this.keyframes,
        sourceLimit: sourceLimit ?? this.sourceLimit,
        audioFadeIn: audioFadeIn ?? this.audioFadeIn,
        audioFadeOut: audioFadeOut ?? this.audioFadeOut,
        denoise: denoise ?? this.denoise,
        personCutout: personCutout ?? this.personCutout,
        id: id ?? this.id,
        filePath: filePath ?? this.filePath,
        timelineStart: timelineStart ?? this.timelineStart,
        duration: duration ?? this.duration,
        layerIndex: layerIndex ?? this.layerIndex,
        sourceStart: sourceStart ?? this.sourceStart,
        speed: speed ?? this.speed,
        volume: volume ?? this.volume,
        isAudio: isAudio,
        hasAudio: hasAudio,
        isImage: isImage,
        label: label ?? this.label,
        style: style ?? this.style,
        textColorArgb: textColorArgb ?? this.textColorArgb,
        glTransition:
            clearGlTransition ? null : glTransition ?? this.glTransition,
      );

  Map<String, dynamic> toJson() => {
        'sourceLimitUs': sourceLimit?.inMicroseconds,
        'audioFadeInUs': audioFadeIn.inMicroseconds,
        'audioFadeOutUs': audioFadeOut.inMicroseconds,
        'denoise': denoise,
        'personCutout': personCutout,
        'keyframes': keyframes.map((k) => k.toJson()).toList(),
        'id': id,
        'filePath': filePath,
        'timelineStartUs': timelineStart.inMicroseconds,
        'durationUs': duration.inMicroseconds,
        'sourceStartUs': sourceStart.inMicroseconds,
        'layerIndex': layerIndex,
        'speed': speed,
        'volume': volume,
        'isAudio': isAudio,
        'hasAudio': hasAudio,
        'isImage': isImage,
        'label': label,
        'style': style.toJson(),
        'textColorArgb': textColorArgb,
        'textAppearance': textAppearance.toJson(),
        if (glTransition != null) 'glTransition': glTransition!.toJson(),
      };

  factory VideoClip.fromJson(Map<String, dynamic> json) => VideoClip(
        sourceLimit: json['sourceLimitUs'] == null
            ? null
            : Duration(microseconds: json['sourceLimitUs'] as int),
        audioFadeIn: Duration(microseconds: json['audioFadeInUs'] as int? ?? 0),
        audioFadeOut:
            Duration(microseconds: json['audioFadeOutUs'] as int? ?? 0),
        denoise: json['denoise'] as bool? ?? false,
        personCutout: json['personCutout'] as bool? ?? false,
        keyframes: (json['keyframes'] as List? ?? [])
            .map((k) =>
                VisualKeyframe.fromJson(Map<String, dynamic>.from(k as Map)))
            .toList(),
        id: json['id'] as String,
        filePath: json['filePath'] as String,
        timelineStart: Duration(microseconds: json['timelineStartUs'] as int),
        duration: Duration(microseconds: json['durationUs'] as int),
        sourceStart: Duration(microseconds: json['sourceStartUs'] as int),
        layerIndex: json['layerIndex'] as int,
        speed: (json['speed'] as num).toDouble(),
        volume: (json['volume'] as num).toDouble(),
        isAudio: json['isAudio'] as bool,
        hasAudio: json['hasAudio'] as bool,
        isImage: json['isImage'] as bool? ?? false,
        label: json['label'] as String? ?? '',
        textColorArgb: json['textColorArgb'] as int? ?? 0xffffffff,
        textAppearance: TextAppearance.fromJson(
            Map<String, dynamic>.from(json['textAppearance'] as Map? ?? {})),
        glTransition: json['glTransition'] == null
            ? null
            : GlTransitionSpec.fromJson(
                Map<String, dynamic>.from(json['glTransition'] as Map)),
        style: json['style'] == null
            ? VisualStyle()
            : VisualStyle.fromJson(
                Map<String, dynamic>.from(json['style'] as Map)),
      );

  /// Removes time from either edge without moving other clips (no ripple).
  /// Leading trims advance both the source offset and timeline placement.
  VideoClip trim({
    Duration trimStart = Duration.zero,
    Duration trimEnd = Duration.zero,
  }) {
    if (trimStart + trimEnd >= duration ||
        timelineStart + trimStart < Duration.zero ||
        sourceStart + trimStart * speed < Duration.zero ||
        (trimEnd.isNegative &&
            (sourceLimit == null ||
                sourceEnd - trimEnd * speed > sourceLimit!))) {
      throw ArgumentError('Trimming must leave a positive clip duration.');
    }
    return copyWith(
      timelineStart: timelineStart + trimStart,
      sourceStart: sourceStart + trimStart * speed,
      duration: duration - trimStart - trimEnd,
    );
  }
}
