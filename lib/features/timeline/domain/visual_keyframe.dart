import 'visual_style.dart';

/// Source timestamps keep animation aligned after trimming, splitting or speed edits.
class VisualKeyframe {
  const VisualKeyframe(this.sourceTime, this.style);
  final Duration sourceTime;
  final VisualStyle style;
  Map<String, dynamic> toJson() =>
      {'sourceUs': sourceTime.inMicroseconds, 'style': style.toJson()};
  factory VisualKeyframe.fromJson(Map<String, dynamic> json) => VisualKeyframe(
      Duration(microseconds: json['sourceUs'] as int),
      VisualStyle.fromJson(Map<String, dynamic>.from(json['style'] as Map)));
}

VisualStyle interpolateFrames(
    List<VisualKeyframe> frames, Duration source, VisualStyle base) {
  if (frames.isEmpty) return base;
  VisualStyle geometry(VisualStyle s) => base.copyWith(
      x: s.x, y: s.y, width: s.width, height: s.height, opacity: s.opacity);
  if (source <= frames.first.sourceTime) return geometry(frames.first.style);
  for (var i = 1; i < frames.length; i++) {
    if (source > frames[i].sourceTime) continue;
    final a = frames[i - 1], b = frames[i];
    final fraction = (source - a.sourceTime).inMicroseconds /
        (b.sourceTime - a.sourceTime).inMicroseconds;
    double lerp(double x, double y) => x + (y - x) * fraction;
    return base.copyWith(
        x: lerp(a.style.x, b.style.x),
        y: lerp(a.style.y, b.style.y),
        width: lerp(a.style.width, b.style.width),
        height: lerp(a.style.height, b.style.height),
        opacity: lerp(a.style.opacity, b.style.opacity));
  }
  return geometry(frames.last.style);
}

/// FFmpeg expression with held endpoints and linear interpolation between keys.
String keyframeExpression(List<VisualKeyframe> frames,
    double Function(VisualStyle) value, String sourceSeconds) {
  String number(double v) => v.toStringAsFixed(8);
  String seconds(Duration d) => number(d.inMicroseconds / 1000000);
  var result = number(value(frames.last.style));
  for (var i = frames.length - 1; i > 0; i--) {
    final a = frames[i - 1], b = frames[i];
    final from = number(value(a.style)),
        change = number(value(b.style) - value(a.style));
    final interval = seconds(b.sourceTime - a.sourceTime);
    result =
        'if(lt($sourceSeconds,${seconds(b.sourceTime)}),$from+$change*($sourceSeconds-${seconds(a.sourceTime)})/$interval,$result)';
  }
  return 'if(lte($sourceSeconds,${seconds(frames.first.sourceTime)}),${number(value(frames.first.style))},$result)';
}
