import 'package:flutter/material.dart';
import '../../timeline/domain/video_clip.dart';

/// Independent visual and audio envelopes in timeline seconds.
Future<VideoClip?> showClipFades(BuildContext context, VideoClip clip) {
  final max = clip.duration.inMicroseconds / 1000000;
  final visual = clip.style.fadesFor(clip.duration);
  var videoIn = visual.fadeIn.inMicroseconds / 1000000;
  var videoOut = visual.fadeOut.inMicroseconds / 1000000;
  var audioIn = (clip.audioFadeIn.inMicroseconds / 1000000).clamp(0.0, max);
  var audioOut = (clip.audioFadeOut.inMicroseconds / 1000000).clamp(0.0, max);
  if (audioIn + audioOut > max) {
    final ratio = max / (audioIn + audioOut);
    audioIn *= ratio;
    audioOut *= ratio;
  }
  Duration duration(double seconds) =>
      Duration(microseconds: (seconds * 1000000).round());
  return showModalBottomSheet<VideoClip>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(builder: (context, update) {
      Widget slider(String label, double value, ValueChanged<double> changed) =>
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$label · ${value.toStringAsFixed(2)} s'),
              Slider(
                  semanticFormatterCallback: (v) =>
                      '${v.toStringAsFixed(2)} seconds',
                  value: value.clamp(0.0, max),
                  max: max,
                  onChanged: (v) => update(() => changed(v)))
            ],
          );
      return SafeArea(
          child: SingleChildScrollView(
              child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fade in & out',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
                'Set video and sound separately. Fades follow the clip edges.'),
            if (!clip.isAudio) ...[
              const SizedBox(height: 20),
              const Text('Video',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const Text('Reveal or hide the clip. Lower tracks show through.'),
              slider('Video fade in', videoIn, (v) {
                videoIn = v;
                if (videoOut > max - v) videoOut = max - v;
              }),
              slider('Video fade out', videoOut, (v) {
                videoOut = v;
                if (videoIn > max - v) videoIn = max - v;
              }),
            ],
            if (clip.hasAudio) ...[
              const SizedBox(height: 20),
              const Text('Audio',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              slider('Audio fade in', audioIn, (v) {
                audioIn = v;
                if (audioOut > max - v) audioOut = max - v;
              }),
              slider('Audio fade out', audioOut, (v) {
                audioOut = v;
                if (audioIn > max - v) audioIn = max - v;
              }),
            ],
            const SizedBox(height: 16),
            Row(children: [
              TextButton(
                  onPressed: () => update(() {
                        videoIn = 0;
                        videoOut = 0;
                        audioIn = 0;
                        audioOut = 0;
                      }),
                  child: const Text('Reset')),
              const Spacer(),
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(
                      context,
                      clip.copyWith(
                        style: clip.style.copyWith(
                            fadeIn: duration(videoIn),
                            fadeOut: duration(videoOut)),
                        audioFadeIn: duration(audioIn),
                        audioFadeOut: duration(audioOut),
                      )),
                  child: const Text('Apply')),
            ]),
          ],
        ),
      )));
    }),
  );
}
