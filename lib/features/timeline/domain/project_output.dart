class ProjectOutput {
  const ProjectOutput({this.shortEdge = 720, this.fps = 30, this.bitrateMbps});
  final int shortEdge, fps;
  final int? bitrateMbps;
  void validate() {
    if (![480, 720, 1080].contains(shortEdge) ||
        ![24, 25, 30, 60].contains(fps) ||
        (bitrateMbps != null && (bitrateMbps! < 1 || bitrateMbps! > 100))) {
      throw ArgumentError('Invalid project export settings.');
    }
  }

  Map<String, dynamic> toJson() =>
      {'shortEdge': shortEdge, 'fps': fps, 'bitrateMbps': bitrateMbps};
  factory ProjectOutput.fromJson(Map<String, dynamic> json) => ProjectOutput(
      shortEdge: json['shortEdge'] as int? ?? 720,
      fps: json['fps'] as int? ?? 30,
      bitrateMbps: json['bitrateMbps'] as int?);
}
