import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/presentation/composition_preview.dart';
import 'package:trimr/features/timeline/domain/timeline.dart';

void main() {
  testWidgets(
      'live background and PiP use their own source views at the same time',
      (tester) async {
    final state = TimelineState(clips: [
      VideoClip(
          id: 'background',
          filePath: 'background.mp4',
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 3),
          layerIndex: 0),
      VideoClip(
          id: 'pip',
          filePath: 'pip.mp4',
          timelineStart: Duration.zero,
          duration: const Duration(seconds: 3),
          layerIndex: 1,
          style: VisualStyle(x: .6, y: .1, width: .3, height: .4)),
    ]);
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                width: 400,
                height: 225,
                child: CompositionPreview(
                  state: state,
                  visuals: const {},
                  selectedId: null,
                  enabled: false,
                  livePlayback: true,
                  liveLayers: const {
                    'background': ColoredBox(
                        key: ValueKey('background_view'), color: Colors.red),
                    'pip': ColoredBox(
                        key: ValueKey('pip_view'), color: Colors.blue),
                  },
                  onSelect: (_) {},
                  onTransform: (_, style) {},
                  onEditStart: () {},
                  onEditEnd: () {},
                )))));
    final background =
        tester.getRect(find.byKey(const ValueKey('background_view')));
    final pip = tester.getRect(find.byKey(const ValueKey('pip_view')));
    expect(background.width, 400);
    expect(pip.width, closeTo(120, .01));
    expect(pip.height, closeTo(90, .01));
    expect(pip.left - background.left, closeTo(240, .01));
    expect(pip.top - background.top, closeTo(22.5, .01));
    expect(find.text('DRAFT PREVIEW'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
