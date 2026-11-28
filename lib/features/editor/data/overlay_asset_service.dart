import '../../timeline/domain/text_appearance.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Rasterizes native Flutter text/shapes into transparent PNGs for portable
/// FFmpeg composition without font discovery or filter-string text escaping.
class OverlayAssetService {
  const OverlayAssetService(this.root);
  final Directory root;

  Future<String> text(String value, Color color,
      {TextAppearance appearance = const TextAppearance()}) async {
    if (value.trim().isEmpty || value.length > 250) {
      throw ArgumentError('Use 1–250 text characters.');
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final painter = TextPainter(
        text: TextSpan(
            text: value.trim(),
            style: TextStyle(
                color: color,
                fontSize: 100,
                fontFamily: appearance.font,
                fontWeight: appearance.bold ? FontWeight.w700 : FontWeight.w400,
                fontStyle:
                    appearance.italic ? FontStyle.italic : FontStyle.normal,
                backgroundColor: appearance.background ? Colors.black87 : null,
                shadows: const [
                  Shadow(
                      color: Colors.black87,
                      blurRadius: 8,
                      offset: Offset(2, 3))
                ])),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 3,
        ellipsis: '…')
      ..layout(maxWidth: 980);
    final scale = math.min(1.0, 270 / painter.height);
    canvas.translate(
        512 - painter.width * scale / 2, 160 - painter.height * scale / 2);
    canvas.scale(scale);
    painter.paint(canvas, Offset.zero);
    painter.dispose();
    return _save(recorder, 1024, 320);
  }

  Future<String> sticker(String shape, Color color) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..color = color;
    final path = Path();
    if (shape == 'Heart') {
      path.moveTo(256, 440);
      path.cubicTo(30, 300, 20, 90, 155, 85);
      path.cubicTo(220, 80, 250, 120, 256, 150);
      path.cubicTo(300, 20, 480, 70, 460, 220);
      path.cubicTo(450, 310, 350, 385, 256, 440);
    } else if (shape == 'Arrow') {
      path
        ..moveTo(50, 210)
        ..lineTo(300, 210)
        ..lineTo(300, 100)
        ..lineTo(470, 256)
        ..lineTo(300, 412)
        ..lineTo(300, 302)
        ..lineTo(50, 302)
        ..close();
    } else {
      for (var i = 0; i < 10; i++) {
        final angle = -math.pi / 2 + i * math.pi / 5;
        final radius = i.isEven ? 220.0 : 100.0;
        final x = 256 + math.cos(angle) * radius;
        final y = 256 + math.sin(angle) * radius;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
    }
    canvas.drawShadow(path, Colors.black, 6, false);
    canvas.drawPath(path, paint);
    return _save(recorder, 512, 512);
  }

  Future<String> _save(
      ui.PictureRecorder recorder, int width, int height) async {
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('Could not rasterize overlay.');
      await root.create(recursive: true);
      final file = File(
          '${root.path}/overlay_${DateTime.now().microsecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      return file.path;
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}
