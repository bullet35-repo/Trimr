# Timeline and export upgrade

Implementation files are `lib/features/export/data/ffmpeg_service.dart` and
`lib/features/editor/presentation/timeline_widget.dart`. The previous filenames
re-export these implementations to preserve callers. `FFmpegService` and
`TimelineWidget` aliases support the requested API names.

Hold a clip, then drag sideways to change its time or vertically to change its
layer. Release commits a single undoable move. The drop reserves the destination;
conflicting clips keep their source, duration and start time, moving to the first
free layer. Audio and visual lanes are independent. Ordinary horizontal drag and
edge trimming remain available. Pinch with two fingers to zoom from 10–320 pixels
per second, anchoring the time under the fingers. Thumbnails regenerate after
the gesture finishes.

Rendered exports try `h264_mediacodec` on Android and `h264_videotoolbox` on Apple
platforms. Unsupported hardware falls back to libx264/veryfast. Hardware bitrate
defaults to 8 Mbps unless the project selects another bitrate. Hardware encoding
does not accelerate every compositing filter and speed depends on the device.
Software CRF and preset options are omitted for hardware encoders.

`remuxUnchanged(input, output)` provides stream copying for whole unchanged media,
preserving orientation metadata. It does not perform frame-exact cuts or timeline
effects; MP4-compatible codecs are required when the destination is MP4. Normal
timeline export remains a render because resolution, canvas, overlays, audio
mixing and transitions can alter its frames.

Rendered inputs use FFmpeg's default autorotation before transforms; output
metadata is cleared and video rotation set to zero. Source pixels are rotated
once, then fit to the canvas. Audio is normalized to a zero-based timestamp and
48 kHz, with asynchronous resampling before tempo changes to compensate timestamp
discontinuities. Output uses constant frame cadence. Existing input recording
offsets or corrupt source timestamps may require separate repair. Long-export
sync and encoder speed still need validation on representative user footage.

Reference: https://ffmpeg.org/ffmpeg.html and
https://ffmpeg.org/ffmpeg-filters.html (autorotate, metadata, fps_mode, aresample).
