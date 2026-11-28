import 'package:flutter/material.dart';

class ProjectSettings {
  const ProjectSettings(
      this.width, this.height, this.shortEdge, this.fps, this.bitrate);
  final int width, height, shortEdge, fps;
  final int? bitrate;
}

Future<ProjectSettings?> showProjectSettings(
    BuildContext context, ProjectSettings initial) {
  var settings = initial;
  return showModalBottomSheet<ProjectSettings>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(builder: (context, update) {
            void change(
                    {int? width,
                    int? height,
                    int? edge,
                    int? fps,
                    int? bitrate,
                    bool auto = false}) =>
                update(() {
                  settings = ProjectSettings(
                      width ?? settings.width,
                      height ?? settings.height,
                      edge ?? settings.shortEdge,
                      fps ?? settings.fps,
                      auto ? null : bitrate ?? settings.bitrate);
                });
            return SafeArea(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Expanded(
                                child: Text('Canvas & export',
                                    style: TextStyle(fontSize: 20))),
                            TextButton(
                                onPressed: () =>
                                    Navigator.pop(context, settings),
                                child: const Text('Apply'))
                          ]),
                          const Text('Canvas format'),
                          Wrap(spacing: 8, children: [
                            for (final ratio in [
                              (16, 9),
                              (9, 16),
                              (1, 1),
                              (4, 5),
                              (4, 3)
                            ])
                              ChoiceChip(
                                  label: Text('${ratio.$1}:${ratio.$2}'),
                                  selected: settings.width == ratio.$1 &&
                                      settings.height == ratio.$2,
                                  onSelected: (_) =>
                                      change(width: ratio.$1, height: ratio.$2))
                          ]),
                          const SizedBox(height: 16),
                          const Text('Resolution (short edge)'),
                          Wrap(spacing: 8, children: [
                            for (final edge in [480, 720, 1080])
                              ChoiceChip(
                                  label: Text('${edge}p'),
                                  selected: settings.shortEdge == edge,
                                  onSelected: (_) => change(edge: edge))
                          ]),
                          const Text('Frame rate'),
                          Wrap(spacing: 8, children: [
                            for (final fps in [24, 25, 30, 60])
                              ChoiceChip(
                                  label: Text('$fps fps'),
                                  selected: settings.fps == fps,
                                  onSelected: (_) => change(fps: fps))
                          ]),
                          const Text('Video bitrate'),
                          Wrap(spacing: 8, children: [
                            ChoiceChip(
                                label: const Text('Automatic'),
                                selected: settings.bitrate == null,
                                onSelected: (_) => change(auto: true)),
                            for (final rate in [2, 5, 8, 12, 20])
                              ChoiceChip(
                                  label: Text('$rate Mbps'),
                                  selected: settings.bitrate == rate,
                                  onSelected: (_) => change(bitrate: rate))
                          ]),
                        ])));
          }));
}
