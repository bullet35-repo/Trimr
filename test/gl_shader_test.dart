import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/transitions/domain/gl_transition.dart';
import 'package:trimr/features/transitions/data/gl_shader_renderer.dart';

void main() {
  testWidgets(
      'every shader preserves endpoints and zero strength is a crossfade',
      (tester) async {
    Future<ui.Image> solid(int color) async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 32, 32),
          ui.Paint()..color = ui.Color(color));
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(32, 32);
      } finally {
        picture.dispose();
      }
    }

    await tester.runAsync(() async {
      final from = await solid(0xffff0000), to = await solid(0xff0000ff);
      try {
        for (final type in GlTransitionType.values) {
          final program = await GlShaderRenderer.program(type);
          for (final sample in [
            (0.0, 1.0, 255, 0),
            (1.0, 1.0, 0, 255),
            (.5, 0.0, 128, 128)
          ]) {
            final image = await GlShaderRenderer.frame(
                program, from, to, 32, 32, sample.$1,
                strength: sample.$2);
            try {
              final data =
                  (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
              final at = (16 * 32 + 16) * 4;
              expect(data.getUint8(at), closeTo(sample.$3, 2),
                  reason: type.name);
              expect(data.getUint8(at + 2), closeTo(sample.$4, 2),
                  reason: type.name);
            } finally {
              image.dispose();
            }
          }
        }
      } finally {
        from.dispose();
        to.dispose();
      }
    });
  });
}
