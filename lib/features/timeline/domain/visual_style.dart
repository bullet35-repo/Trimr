enum ClipEffect { none, monochrome, sepia, vivid, blur }

/// Normalized bounds in the project canvas, independent of export resolution.
class VisualStyle {
  VisualStyle(
      {this.x = 0,
      this.y = 0,
      this.width = 1,
      this.height = 1,
      this.opacity = 1,
      this.quarterTurns = 0,
      this.flipX = false,
      this.flipY = false,
      this.fill = false,
      this.effect = ClipEffect.none,
      this.fadeIn = Duration.zero,
      this.fadeOut = Duration.zero}) {
    if (quarterTurns < 0 || quarterTurns > 3) {
      throw ArgumentError("Invalid rotation");
    }
    if (![x, y, width, height, opacity].every((value) => value.isFinite) ||
        x < 0 ||
        y < 0 ||
        width < .05 ||
        height < .05 ||
        x + width > 1.000001 ||
        y + height > 1.000001 ||
        opacity < 0 ||
        opacity > 1 ||
        fadeIn.isNegative ||
        fadeOut.isNegative) {
      throw ArgumentError('Invalid visual bounds, opacity or fade duration.');
    }
  }
  final double x, y, width, height, opacity;
  final int quarterTurns;
  final bool flipX, flipY, fill;
  final ClipEffect effect;
  final Duration fadeIn, fadeOut;
  bool get isFullFrame => x == 0 && y == 0 && width == 1 && height == 1;
  ({Duration fadeIn, Duration fadeOut}) fadesFor(Duration duration) {
    final sum = fadeIn.inMicroseconds + fadeOut.inMicroseconds;
    if (sum <= duration.inMicroseconds || sum == 0) {
      return (fadeIn: fadeIn, fadeOut: fadeOut);
    }
    final incoming =
        (duration.inMicroseconds * fadeIn.inMicroseconds / sum).round();
    return (
      fadeIn: Duration(microseconds: incoming),
      fadeOut: Duration(microseconds: duration.inMicroseconds - incoming)
    );
  }

  VisualStyle copyWith(
          {int? quarterTurns,
          bool? flipX,
          bool? flipY,
          bool? fill,
          double? x,
          double? y,
          double? width,
          double? height,
          double? opacity,
          ClipEffect? effect,
          Duration? fadeIn,
          Duration? fadeOut}) =>
      VisualStyle(
        quarterTurns: quarterTurns ?? this.quarterTurns,
        flipX: flipX ?? this.flipX,
        flipY: flipY ?? this.flipY,
        fill: fill ?? this.fill,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        opacity: opacity ?? this.opacity,
        effect: effect ?? this.effect,
        fadeIn: fadeIn ?? this.fadeIn,
        fadeOut: fadeOut ?? this.fadeOut,
      );
  Map<String, dynamic> toJson() => {
        'quarterTurns': quarterTurns,
        'flipX': flipX,
        'flipY': flipY,
        'fill': fill,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'opacity': opacity,
        'effect': effect.name,
        'fadeInUs': fadeIn.inMicroseconds,
        'fadeOutUs': fadeOut.inMicroseconds
      };
  factory VisualStyle.fromJson(Map<String, dynamic> json) => VisualStyle(
        quarterTurns: json['quarterTurns'] as int? ?? 0,
        flipX: json['flipX'] as bool? ?? false,
        flipY: json['flipY'] as bool? ?? false,
        fill: json['fill'] as bool? ?? false,
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        opacity: (json['opacity'] as num).toDouble(),
        effect: ClipEffect.values.byName(json['effect'] as String),
        fadeIn: Duration(microseconds: json['fadeInUs'] as int),
        fadeOut: Duration(microseconds: json['fadeOutUs'] as int),
      );
}
