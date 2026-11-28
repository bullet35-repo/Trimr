import 'dart:ui' as ui;
import 'dart:io';
import '../domain/gl_transition.dart';

/// The same Flutter-compiled upstream shader is used for thumbnails and export.
class GlShaderRenderer {
  static final Map<GlTransitionType, Future<ui.FragmentProgram>> _programs = {};
  static Future<ui.FragmentProgram> program(GlTransitionType type) => _programs
      .putIfAbsent(type, () => ui.FragmentProgram.fromAsset(type.asset));

  static Future<ui.Image> decode(String path) async {
    final codec =
        await ui.instantiateImageCodec(await File(path).readAsBytes());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static ui.FragmentShader shader(ui.FragmentProgram program, ui.Image from,
          ui.Image to, double width, double height, double progress,
          {double strength = 1}) =>
      program.fragmentShader()
        ..setFloat(0, width)
        ..setFloat(1, height)
        ..setFloat(2, progress.clamp(0, 1))
        ..setFloat(3, strength.clamp(0, 1))
        ..setImageSampler(0, from)
        ..setImageSampler(1, to);

  static Future<ui.Image> frame(ui.FragmentProgram program, ui.Image from,
      ui.Image to, int width, int height, double progress,
      {double strength = 1}) async {
    final effect = shader(
        program, from, to, width.toDouble(), height.toDouble(), progress,
        strength: strength);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..shader = effect);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
      effect.dispose();
    }
  }
}
