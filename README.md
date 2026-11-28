# Trimr

Prompt for edits in the app using **AI editor**, review a proposal, then Apply
or Cancel. OpenAI and Claude use a server-side gateway:
[AI panel setup](docs/ai-panel.md). Provider credentials are not bundled in the app.

Control the open editor from Codex or Claude Code through MCP:
[connection and editing guide](docs/mcp-editing.md). Enable it from the editor's
**Connect AI (MCP)** menu; it is off by default.

GL Transitions shader selection, animated previews and export integration:
[integration guide](docs/gl-transitions.md).

A Flutter mobile video editor using FFmpeg for mixed preview and project export.
Implementation choices informed by the supplied static findings are tracked in
[REA implementation notes](docs/rea-implementation.md).

## Structure

```text
lib/
  main.dart                         App composition
  core/media/                       Commands, native FFmpeg executor and progress
  features/
    editor/presentation/            File import, preview and interactive timeline
    editor/domain/                  Bounded undo/redo history
    editor/data/                    Thumbnail/waveform cache and overlay rasterization
    timeline/domain/                Immutable clips and typed tracks
    imports/data/                   Local video metadata import via ffprobe
    editing/data/                   Accurate clip cut command builder
    audio/data/                     Trim, delay, gain and mix audio layers
    export/data/                    Full timeline rendering and export presets
    projects/data/                  Versioned, recoverable local project metadata
```

## Start

Run `flutter pub get` and `flutter run` with an Android or iOS device selected.
Android and iOS runners are included. Android requires API 24 or newer; the iOS
runner targets iOS 15 or newer. Building iOS requires macOS and Xcode.

## Native execution and editor

`FFmpegExecutor` implements `MediaExecutor` using `ffmpeg_kit_flutter_new`.
It preserves argument boundaries, handles ffmpeg and ffprobe, emits processed
media time through `progress`, rejects concurrent jobs on the same executor,
and cancels only its own native session (including cancellation during startup).
Nonzero exits throw `MediaExecutionException` with native diagnostics; cancelled
jobs set `cancelled`. Dispose the executor when its owner is released.

Import copies the selected video to app-owned documents storage, probes it and
appends a clip. Add audio places a sound clip at the playhead. Tap a clip to select
it. Drag its body horizontally to move it; drag the leading handle right or
trailing handle left to trim inward. Clip settings control layer, start, speed
and gain/mute. Split cuts the selected clip at the playhead. Tap empty timeline space
or drag the red playhead to seek. Scroll horizontally through time and vertically
through tracks; zoom controls change the timeline scale.

Resolution/export sit at the top right, playback and undo/redo below the canvas,
and contextual clip tools in the bottom strip. Back returns to the home project library;
the overflow menu contains Name & save, Manage media and licenses.
Back in the clip toolbar clears selection and restores the main tools.

Video clips display continuous thumbnail filmstrips with a compact name header.
Live playback follows a native player's media clock instead of repeatedly seeking
the main clip to a stopwatch. Buffering holds the timeline; other tracks follow
the master player. Thumbnail decoding pauses during playback to reduce contention.
Zooming in requests denser samples, aligned to source trims and playback speed;
cached frames also stay aligned while dragging trim handles. Sampling uses one
FFmpeg pass and is capped at 240 thumbnails per clip to bound cache generation.
Existing imports regenerate automatically. Audio tracks display source
waveforms. Generation runs in a separate serialized cache queue. The alignment
button toggles snapping within eight screen pixels of boundaries and the playhead.
Dragging and inward trims snap across tracks.

Text creates a colored title overlay. Selecting a title and choosing Text edits
it; clear selection first to add another. Stickers offers star, heart, arrow and
imported PNG/JPEG/WebP images. Overlay imports a video at the playhead with PiP
bounds. Image overlays start at three seconds; Settings changes their duration.
Text/shapes are rasterized locally by Flutter and stored with project media.

Select a visual clip for Effects/PiP: original, monochrome, sepia, vivid, blur,
opacity, position and size. Drag its canvas bounds to move it and its lower-right
handle to resize. Transition offers adjustable fades, dissolves and eight GL shaders. Dissolve
overlaps an adjacent preceding clip on the same layer; fades shrink proportionally
when a clip is shorter than their combined duration.

Ordinary multi-track projects play native video/audio sources directly; backgrounds
and PiP animate together without preparing a mixed MP4. Active sources stay warm
and upcoming clips preload. Flutter composites visual layers, transforms, opacity
and draft color effects; all nonmuted source audio plays together. Live previews
are approximate for color processing and audio limiting. GL transitions, animated
stickers, denoise and gain above 100% retain a cached 360p rendered preview.
Higher layers composite over lower ones; later-added clips win equal-layer ties.
Gaps are black/silent. Export project renders the
full mix with saved canvas, resolution, frame-rate and bitrate settings. Save a copy uses the system file picker.
Export progress and cancellation use the executor; incomplete files are cleaned up.

Undo/redo retains up to 100 snapshots; a drag is one history entry. Drafts autosave
after edits and when the app backgrounds. Use Home to open/start projects and
long-press a project card to delete its saved draft after confirmation.
Project JSON is versioned with backup recovery and missing
source reporting. Source media is retained for saved drafts and undo.

The selected FFmpeg package is the Full GPL variant, including x264. Its licensing
applies to distribution; see the [package documentation](https://pub.dev/packages/ffmpeg_kit_flutter_new).
Canvas formats, crop/rotation/flip, transform keyframes, voiceovers, audio processing, animated stickers, SRT captions and safe media management are documented in [expanded editing](docs/expanded-editing.md). Cloud/accounts/AI workflows remain at the [backend proposal](docs/backend-plan.md) stage.

## Command behavior

Video import uses `ffprobe -v error -show_format -show_streams -of json INPUT`.
It checks for video and returns duration and audio presence without conversion.

Cutting builds the equivalent of:

```sh
ffmpeg -n -i INPUT -ss 2 -t 5 -map 0:v:0 -map '0:a:0?' -c:v libx264 -pix_fmt yuv420p -c:a aac -movflags +faststart OUTPUT.mp4
```

This re-encodes for accurate cuts and requires an FFmpeg build with libx264 and
AAC support. Outputs should be new MP4 paths; `-n` refuses existing files.

Audio stacking trims each layer, resets timestamps, resamples to 48 kHz stereo,
applies gain, delays it to its timeline start and combines layers using `amix`.
The mix uses normalization, pads silence and trims to the requested project
duration. Use an `.m4a` output. Inputs must contain audio. Original video audio
is included only if explicitly supplied as a layer to this standalone service.
The separate TimelineExportService mixes project audio and muxes it into MP4.

The project renderer handles aspect-fit video/image layers, transparent PiP bounds,
opacity, effects, fades, gaps, source trims, speed, gains, sample-based audio
placement and limiting. It uses libx264/AAC.

References: [FFmpeg commands](https://ffmpeg.org/ffmpeg.html),
[audio filters](https://ffmpeg.org/ffmpeg-filters.html#amix).

## Timeline state engine

Import `features/timeline/domain/timeline.dart` for `VideoClip` and
`TimelineState`. Snapshots and clip lists are immutable; retain earlier snapshots
for undo/redo. Assign the returned state after each operation:

```dart
var state = TimelineState();
state = state.addClip(VideoClip(
  id: 'video-1',
  filePath: '/app/media/video.mp4',
  timelineStart: Duration.zero,
  duration: const Duration(seconds: 10),
  layerIndex: 0,
));
state = state.trimClip('video-1',
  trimStart: const Duration(seconds: 2),
  trimEnd: const Duration(seconds: 1),
);
state = state.seek(const Duration(seconds: 3));
state = state.removeClip('video-1');
```

Trimming removes time from the current edges, advances the source offset for a
leading trim, and preserves other placements. Duplicate ids, invalid ranges,
and unknown trim targets throw `ArgumentError`; removing a missing id is a no-op.
Overlaps are allowed; layer compositing is the renderer's responsibility. Seeking
beyond the project end is allowed. These edits do not touch media files; use
`sourceStart` and `duration` for subsequent FFmpeg rendering. Validate imported
source bounds before initially constructing a clip.

## Validation commands

Run `dart format lib test integration_test`, `flutter analyze`, and `flutter test`. Tests exercise
state edits, timeline gestures, layout and the native execution boundary with
fake sessions. `flutter test integration_test/timeline_render_test.dart -d DEVICE_ID --flavor integration --no-uninstall`
checks native rendering with generated media on a device. Manual file picking and
long-project performance still need device testing.

Android device tests use a separate `Trimr Tests` installation. Never run them
against the normal app: Flutter may uninstall a test package after execution.
Use `tool/test_android.ps1 -Device DEVICE_ID` for the safe live-playback test.
