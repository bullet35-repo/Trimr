import 'package:flutter/material.dart';
import '../../timeline/domain/timeline.dart';

Future<String?> showKeyframeEditor(
    BuildContext context, VideoClip clip, Duration local, int fps) {
  final visible = clip.keyframes
      .where((k) =>
          k.sourceTime >= clip.sourceStart && k.sourceTime < clip.sourceEnd)
      .toList();
  final source = clip.sourceStart + local * clip.speed;
  final matches = visible
      .where((k) =>
          (k.sourceTime - source).inMicroseconds.abs() <=
          500000 / fps * clip.speed)
      .toList()
    ..sort((a, b) => (a.sourceTime - source)
        .inMicroseconds
        .abs()
        .compareTo((b.sourceTime - source).inMicroseconds.abs()));
  final current = matches.firstOrNull;
  final inside = local >= Duration.zero && local < clip.duration;
  String stamp(Duration time) {
    final cs = (time.inMicroseconds / 10000).round();
    return '${cs ~/ 6000}:${((cs ~/ 100) % 60).toString().padLeft(2, '0')}.${(cs % 100).toString().padLeft(2, '0')}';
  }

  return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xff191e24),
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
              child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .82),
            child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                                color: const Color(0xff66e2d5)
                                    .withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(14)),
                            child: const Icon(Icons.diamond_outlined,
                                color: Color(0xff66e2d5), size: 22)),
                        const SizedBox(width: 12),
                        const Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text('KEYFRAME ANIMATION',
                                  style: TextStyle(
                                      fontSize: 9,
                                      letterSpacing: 1.5,
                                      color: Color(0xff66e2d5))),
                              SizedBox(height: 3),
                              Text('Make it move',
                                  style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -.7)),
                            ])),
                        IconButton(
                            tooltip: 'Close keyframes',
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close, size: 20)),
                      ]),
                      const SizedBox(height: 18),
                      Flexible(
                          child: SingleChildScrollView(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                            Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                    color: const Color(0xff101519),
                                    borderRadius: BorderRadius.circular(16)),
                                child: Row(children: [
                                  const Icon(Icons.vertical_align_center,
                                      size: 18, color: Colors.white54),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        const Text('PLAYHEAD',
                                            style: TextStyle(
                                                fontSize: 9,
                                                letterSpacing: 1.1,
                                                color: Colors.white38)),
                                        const SizedBox(height: 4),
                                        Text(
                                            inside
                                                ? stamp(local)
                                                : 'Outside this clip',
                                            style: const TextStyle(
                                                fontSize: 19,
                                                fontWeight: FontWeight.w600)),
                                      ])),
                                  Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                          color: current == null
                                              ? Colors.white
                                                  .withValues(alpha: .06)
                                              : const Color(0xffffc857)
                                                  .withValues(alpha: .13),
                                          borderRadius:
                                              BorderRadius.circular(20)),
                                      child: Text(
                                          current == null
                                              ? '${visible.length} keys'
                                              : '◆  On a key',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: current == null
                                                  ? Colors.white60
                                                  : const Color(0xffffc857)))),
                                ])),
                            const SizedBox(height: 20),
                            if (visible.isEmpty) ...[
                              const Text('Give your clip a little motion.',
                                  style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 14),
                              for (final step in [
                                (
                                  '01',
                                  'Add your first key',
                                  'Capture the current position, size and opacity.'
                                ),
                                (
                                  '02',
                                  'Move the playhead',
                                  'Choose where the next change should happen.'
                                ),
                                (
                                  '03',
                                  'Change the look',
                                  'Drag, resize or adjust opacity to animate.'
                                )
                              ])
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 14),
                                    child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(step.$1,
                                              style: const TextStyle(
                                                  color: Color(0xff66e2d5),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700)),
                                          const SizedBox(width: 12),
                                          Expanded(
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                Text(step.$2,
                                                    style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w600)),
                                                const SizedBox(height: 3),
                                                Text(step.$3,
                                                    style: const TextStyle(
                                                        fontSize: 12,
                                                        color: Colors.white54,
                                                        height: 1.4))
                                              ])),
                                        ])),
                            ] else ...[
                              const Row(children: [
                                Text('Your keyframes',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w600)),
                                Spacer(),
                                Text('Tap to jump',
                                    style: TextStyle(
                                        fontSize: 11, color: Colors.white38))
                              ]),
                              const SizedBox(height: 12),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                for (final key in visible)
                                  ActionChip(
                                      avatar: Icon(Icons.diamond,
                                          size: 13,
                                          color: key == current
                                              ? const Color(0xffffc857)
                                              : Colors.white70),
                                      side: BorderSide(
                                          color: key == current
                                              ? const Color(0xffffc857)
                                              : Colors.white12),
                                      label: Text(stamp(
                                          (key.sourceTime - clip.sourceStart) *
                                              (1 / clip.speed))),
                                      onPressed: () => Navigator.pop(context,
                                          'seek:${key.sourceTime.inMicroseconds}'))
                              ]),
                              const SizedBox(height: 16),
                              const Text(
                                  'Drag or resize the canvas at another time to add motion. Tap a timeline diamond to remove a key.',
                                  style: TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                      height: 1.5)),
                              Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                      onPressed: () =>
                                          Navigator.pop(context, 'clear'),
                                      icon: const Icon(Icons.restart_alt,
                                          size: 16),
                                      label: const Text('Clear animation'),
                                      style: TextButton.styleFrom(
                                          foregroundColor: Colors.white54))),
                            ],
                          ]))),
                      const SizedBox(height: 16),
                      SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xff66e2d5),
                                  foregroundColor: const Color(0xff102b2b),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 15)),
                              onPressed: inside
                                  ? () => Navigator.pop(
                                      context, current == null ? 'add' : null)
                                  : null,
                              icon: Icon(
                                  current == null ? Icons.add : Icons.check,
                                  size: 19),
                              label: Text(current == null
                                  ? 'Add keyframe here'
                                  : 'Done'))),
                      if (current != null)
                        SizedBox(
                            width: double.infinity,
                            child: TextButton.icon(
                                onPressed: () => Navigator.pop(context,
                                    'remove:${current.sourceTime.inMicroseconds}'),
                                icon:
                                    const Icon(Icons.delete_outline, size: 17),
                                label: const Text('Remove this keyframe'),
                                style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xffffa9a0)))),
                      if (!inside)
                        const Padding(
                            padding: EdgeInsets.only(top: 10),
                            child: Text(
                                'Move the playhead inside this clip to add a key.',
                                style: TextStyle(
                                    fontSize: 12, color: Colors.white54))),
                    ])),
          )));
}
