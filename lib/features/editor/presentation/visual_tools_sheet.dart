import 'package:flutter/material.dart';
import '../../timeline/domain/video_clip.dart';

Future<VisualStyle?> showVisualTools(BuildContext context, VideoClip clip) {
  var style = clip.style;
  return showModalBottomSheet<VisualStyle>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xff1c1e23),
      builder: (context) => StatefulBuilder(
          builder: (context, update) => SafeArea(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Expanded(
                                child: Text('Visual controls',
                                    style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w600))),
                            TextButton(
                                onPressed: () => Navigator.pop(context, style),
                                child: const Text('Apply'))
                          ]),
                          const Text('Effect'),
                          Wrap(spacing: 8, children: [
                            for (final effect in ClipEffect.values)
                              ChoiceChip(
                                  label: Text(switch (effect) {
                                    ClipEffect.none => 'Original',
                                    ClipEffect.monochrome => 'B&W',
                                    ClipEffect.sepia => 'Sepia',
                                    ClipEffect.vivid => 'Vivid',
                                    ClipEffect.blur => 'Blur'
                                  }),
                                  selected: style.effect == effect,
                                  onSelected: (_) => update(() =>
                                      style = style.copyWith(effect: effect)))
                          ]),
                          Text('Opacity ${(style.opacity * 100).round()}%'),
                          Slider(
                              value: style.opacity,
                              onChanged: (value) => update(() =>
                                  style = style.copyWith(opacity: value))),
                          const Text('Crop & orientation'),
                          SwitchListTile(
                              title: const Text('Fill canvas (center crop)'),
                              value: style.fill,
                              onChanged: (v) => update(
                                  () => style = style.copyWith(fill: v))),
                          Wrap(spacing: 8, children: [
                            OutlinedButton.icon(
                                icon: const Icon(Icons.rotate_right),
                                label: const Text('Rotate 90°'),
                                onPressed: () => update(() => style =
                                    style.copyWith(
                                        quarterTurns:
                                            (style.quarterTurns + 1) % 4))),
                            FilterChip(
                                label: const Text('Flip horizontal'),
                                selected: style.flipX,
                                onSelected: (v) => update(
                                    () => style = style.copyWith(flipX: v))),
                            FilterChip(
                                label: const Text('Flip vertical'),
                                selected: style.flipY,
                                onSelected: (v) => update(
                                    () => style = style.copyWith(flipY: v))),
                          ]),
                          const Text('Position & size'),
                          Row(children: [
                            OutlinedButton(
                                onPressed: () => update(() => style = style
                                    .copyWith(x: 0, y: 0, width: 1, height: 1)),
                                child: const Text('Full frame')),
                            const SizedBox(width: 12),
                            OutlinedButton(
                                onPressed: () => update(() => style =
                                    style.copyWith(
                                        x: .58,
                                        y: .08,
                                        width: .35,
                                        height: .35)),
                                child: const Text('Picture in picture'))
                          ]),
                          Text('Width ${(style.width * 100).round()}%'),
                          Slider(
                              value: style.width,
                              min: .05,
                              max: 1,
                              onChanged: (value) => update(() => style =
                                  style.copyWith(
                                      width: value,
                                      x: style.x.clamp(0, 1 - value)))),
                          Text('Height ${(style.height * 100).round()}%'),
                          Slider(
                              value: style.height,
                              min: .05,
                              max: 1,
                              onChanged: (value) => update(() => style =
                                  style.copyWith(
                                      height: value,
                                      y: style.y.clamp(0, 1 - value)))),
                          Text('Horizontal ${(style.x * 100).round()}%'),
                          Slider(
                              value: style.x,
                              max: (1 - style.width).clamp(.000001, 1),
                              onChanged: (value) => update(() => style =
                                  style.copyWith(
                                      x: value.clamp(0, 1 - style.width)))),
                          Text('Vertical ${(style.y * 100).round()}%'),
                          Slider(
                              value: style.y,
                              max: (1 - style.height).clamp(.000001, 1),
                              onChanged: (value) => update(() => style =
                                  style.copyWith(
                                      y: value.clamp(0, 1 - style.height)))),
                          const Text(
                              'Tip: select the clip on the canvas to drag it or resize from its corner.',
                              style: TextStyle(
                                  color: Colors.white54, fontSize: 12)),
                        ])),
              )));
}
