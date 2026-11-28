import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trimr/features/editor/presentation/clip_fades_sheet.dart';
import 'package:trimr/features/timeline/domain/video_clip.dart';

void main() {
  testWidgets(
      'video and audio fades apply independently within short clip duration',
      (tester) async {
    VideoClip? result;
    final clip = VideoClip(
        id: 'v',
        filePath: 'v.mp4',
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 2),
        layerIndex: 0);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      result = await showClipFades(context, clip);
                    },
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    var sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders.length, 4);
    sliders[0].onChanged!(1.5);
    await tester.pump();
    sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    sliders[1].onChanged!(1);
    await tester.pump();
    sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders[0].value, 1);
    sliders[2].onChanged!(.25);
    await tester.pump();
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(result!.style.fadeIn, const Duration(seconds: 1));
    expect(result!.style.fadeOut, const Duration(seconds: 1));
    expect(result!.audioFadeIn, const Duration(milliseconds: 250));
    expect(result!.audioFadeOut, Duration.zero);
    expect(clip.style.fadeIn, Duration.zero);
  });
  testWidgets(
      'audio only clips show audio controls and cancel preserves source',
      (tester) async {
    VideoClip? result;
    final clip = VideoClip(
        id: 'a',
        filePath: 'a.wav',
        isAudio: true,
        timelineStart: Duration.zero,
        duration: const Duration(seconds: 1),
        layerIndex: 0,
        audioFadeIn: const Duration(milliseconds: 100));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      result = await showClipFades(context, clip);
                    },
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Video'), findsNothing);
    expect(find.byType(Slider), findsNWidgets(2));
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider).first).value, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(clip.audioFadeIn, const Duration(milliseconds: 100));
  });
}
