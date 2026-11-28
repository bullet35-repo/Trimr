import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/presentation/timeline_tracks.dart';
import 'package:trimr/features/editor/presentation/keyframe_actions_sheet.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

void main() {
  testWidgets('visible diamonds map trimmed sped-up keys and offer keep/remove',
      (tester) async {
    var clip = VideoClip(
        id: 'a',
        filePath: 'a.mp4',
        timelineStart: const Duration(seconds: 2),
        sourceStart: const Duration(seconds: 1),
        duration: const Duration(seconds: 1),
        speed: 2,
        layerIndex: 0,
        keyframes: [
          for (var i = 0; i <= 3; i++)
            VisualKeyframe(Duration(seconds: i), VisualStyle())
        ]);
    Duration? tapped;
    var seeks = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (context, update) => TimelineTracks(
                      state: TimelineState(
                          clips: [clip],
                          playheadPosition: const Duration(milliseconds: 2500)),
                      selectedId: 'a',
                      pixelsPerSecond: 80,
                      onSelect: (_) {},
                      onSeek: (_) => seeks++,
                      onMove: (_, time, layer) {},
                      onTrim: (_, start, end) {},
                      onKeyframeTap: (id, source) async {
                        tapped = source;
                        final remove = await showKeyframeActions(context,
                            (source - clip.sourceStart) * (1 / clip.speed));
                        if (remove == true) {
                          update(() => clip = clip.copyWith(
                              keyframes: clip.keyframes
                                  .where((k) => k.sourceTime != source)
                                  .toList()));
                        }
                      },
                    )))));
    final marker = find.byKey(const ValueKey('keyframe_a_2000000'));
    expect(find.byKey(const ValueKey('keyframe_a_0')), findsNothing);
    expect(find.byKey(const ValueKey('keyframe_a_3000000')), findsNothing);
    expect(find.byIcon(Icons.diamond), findsNWidgets(2));
    expect(tester.getCenter(marker).dx, closeTo(200, .01));
    expect(
        tester
            .widget<Icon>(find.descendant(
                of: marker, matching: find.byIcon(Icons.diamond)))
            .color,
        const Color(0xffffc857));
    await tester.tap(marker);
    await tester.pumpAndSettle();
    expect(tapped, const Duration(seconds: 2));
    expect(seeks, 0); // The playhead behind the marker must not steal the tap.
    expect(find.text('0.50 s into clip'), findsOneWidget);
    await tester.tap(find.text('Keep keyframe'));
    await tester.pumpAndSettle();
    expect(marker, findsOneWidget);
    await tester.tap(marker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove keyframe'));
    await tester.pumpAndSettle();
    expect(marker, findsNothing);
    expect(find.byKey(const ValueKey('keyframe_a_1000000')), findsOneWidget);
    expect(clip.keyframes.map((k) => k.sourceTime.inSeconds), [0, 1, 3]);
    expect(tester.takeException(), isNull);
  });
}
