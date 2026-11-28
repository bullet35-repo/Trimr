import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../domain/gl_transition.dart';
import '../data/gl_shader_renderer.dart';

class TransitionChoice {
  const TransitionChoice(this.kind, this.duration,
      [this.type, this.strength = 1]);
  final String kind;
  final Duration duration;
  final GlTransitionType? type;
  final double strength;
}

class GlTransitionPicker extends StatefulWidget {
  const GlTransitionPicker(
      {super.key, this.current, this.fromPath, this.toPath});
  final GlTransitionSpec? current;
  final String? fromPath, toPath;
  @override
  State<GlTransitionPicker> createState() => _GlTransitionPickerState();
}

class _GlTransitionPickerState extends State<GlTransitionPicker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))
        ..repeat();
  late GlTransitionType _type =
      widget.current?.type ?? GlTransitionType.crosswarp;
  late double _duration =
      widget.current?.duration.inMilliseconds.toDouble() ?? 500;
  late double _strength = widget.current?.strength ?? 1;
  String _kind = 'gl';
  ui.Image? _from, _to;
  ui.FragmentShader? _shader;
  String? _error;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<ui.Image> _sample(bool next) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
        const Rect.fromLTWH(0, 0, 320, 180),
        Paint()
          ..shader = ui.Gradient.linear(
              Offset.zero,
              const Offset(320, 180),
              next
                  ? [Colors.deepPurple, Colors.pinkAccent]
                  : [Colors.teal, Colors.cyanAccent]));
    canvas.drawCircle(next ? const Offset(230, 70) : const Offset(80, 100), 42,
        Paint()..color = Colors.white.withValues(alpha: .8));
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(320, 180);
    } finally {
      picture.dispose();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      // Decoded images are owned by the picker until disposal.
      _from ??= widget.fromPath == null
          ? await _sample(false)
          : await GlShaderRenderer.decode(widget.fromPath!);
      _to ??= widget.toPath == null
          ? await _sample(true)
          : await GlShaderRenderer.decode(widget.toPath!);
      final program = await GlShaderRenderer.program(_type);
      if (!mounted || generation != _generation) return;
      final shader = program.fragmentShader()
        ..setImageSampler(0, _from!)
        ..setImageSampler(1, _to!);
      setState(() {
        _shader?.dispose();
        _shader = shader;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Preview unavailable: $error');
    } finally {
      if (!mounted) {
        _from?.dispose();
        _to?.dispose();
        _from = null;
        _to = null;
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _animation.dispose();
    _shader?.dispose();
    _from?.dispose();
    _to?.dispose();
    _from = null;
    _to = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
          child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .78,
        child: Column(children: [
          ListTile(
              title: const Text('Transitions'),
              subtitle: const Text('GL Transitions · GPU shader preview'),
              trailing: TextButton(
                  onPressed: _kind == 'gl' && _shader == null
                      ? null
                      : () => Navigator.pop(
                          context,
                          TransitionChoice(
                              _kind,
                              Duration(milliseconds: _duration.round()),
                              _type,
                              _strength)),
                  child: const Text('Apply'))),
          SizedBox(
              height: 120,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: _error != null
                    ? Center(child: Text(_error!, maxLines: 3))
                    : _shader == null
                        ? const Center(child: CircularProgressIndicator())
                        : AnimatedBuilder(
                            animation: _animation,
                            builder: (context, _) => CustomPaint(
                                painter: _ShaderPainter(
                                    _shader!, _animation.value, _strength))),
              )),
          if (_kind == 'gl') ...[
            Text('Effect strength ${(_strength * 100).round()}%'),
            Slider(
                value: _strength,
                onChanged: (v) => setState(() => _strength = v))
          ],
          Text('${(_duration / 1000).toStringAsFixed(1)} seconds'),
          Slider(
              value: _duration,
              min: 100,
              max: 2000,
              divisions: 19,
              onChanged: (value) => setState(() => _duration = value)),
          SizedBox(
              height: 40,
              child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final entry in [
                      ('gl', 'GL shaders'),
                      ('none', 'None'),
                      ('fade', 'Fade'),
                      ('dissolve', 'Dissolve')
                    ])
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                              label: Text(entry.$2),
                              selected: _kind == entry.$1,
                              onSelected: (_) =>
                                  setState(() => _kind = entry.$1)))
                  ]))),
          Expanded(
              child: GridView.count(
                  crossAxisCount: 2,
                  childAspectRatio: 2.5,
                  padding: const EdgeInsets.all(12),
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  children: [
                for (final type in GlTransitionType.values)
                  OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          side: BorderSide(
                              color: _kind == 'gl' && _type == type
                                  ? const Color(0xff66e2d5)
                                  : Colors.white12)),
                      onPressed: () {
                        setState(() {
                          _type = type;
                          _kind = 'gl';
                          _shader?.dispose();
                          _shader = null;
                        });
                        _load();
                      },
                      child: Text(type.title))
              ])),
          const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                  'GL shaders need adjacent full-frame clips on the same layer. Preview/export prepares moving shader frames on this device.',
                  style: TextStyle(fontSize: 11, color: Colors.white54))),
        ]),
      ));
}

class _ShaderPainter extends CustomPainter {
  _ShaderPainter(this.shader, this.progress, this.strength);
  final ui.FragmentShader shader;
  final double progress, strength;
  @override
  void paint(Canvas canvas, Size size) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, progress)
      ..setFloat(3, strength);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_ShaderPainter old) => true;
}
