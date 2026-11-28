enum GlTransitionType {
  crosswarp,
  dreamy,
  swirl,
  glitchMemories,
  directionalwipe,
  circleopen,
  windowslice,
  pixelize
}

extension GlTransitionDetails on GlTransitionType {
  String get sourceName => switch (this) {
        GlTransitionType.dreamy => 'Dreamy',
        GlTransitionType.swirl => 'Swirl',
        GlTransitionType.glitchMemories => 'GlitchMemories',
        _ => name
      };
  String get asset => 'assets/gl_transitions/$sourceName.frag';
  String get title => switch (this) {
        GlTransitionType.crosswarp => 'Cross warp',
        GlTransitionType.dreamy => 'Dreamy',
        GlTransitionType.swirl => 'Swirl',
        GlTransitionType.glitchMemories => 'Glitch',
        GlTransitionType.directionalwipe => 'Directional wipe',
        GlTransitionType.circleopen => 'Circle open',
        GlTransitionType.windowslice => 'Window slice',
        GlTransitionType.pixelize => 'Pixelize',
      };
}

class GlTransitionSpec {
  GlTransitionSpec(
      {required this.type,
      required this.fromClipId,
      required this.duration,
      this.strength = 1}) {
    if (!strength.isFinite ||
        strength < 0 ||
        strength > 1 ||
        fromClipId.isEmpty ||
        duration < const Duration(milliseconds: 100) ||
        duration > const Duration(seconds: 2)) {
      throw ArgumentError(
          'GL transitions require a source clip and a 0.1–2 second duration.');
    }
  }
  final GlTransitionType type;
  final String fromClipId;
  final Duration duration;
  final double strength;
  Map<String, dynamic> toJson() => {
        'type': type.name,
        'fromClipId': fromClipId,
        'durationUs': duration.inMicroseconds,
        'strength': strength
      };
  factory GlTransitionSpec.fromJson(Map<String, dynamic> json) =>
      GlTransitionSpec(
          type: GlTransitionType.values.byName(json['type'] as String),
          fromClipId: json['fromClipId'] as String,
          duration: Duration(microseconds: json['durationUs'] as int),
          strength: (json['strength'] as num?)?.toDouble() ?? 1);
}
