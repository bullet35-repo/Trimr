# REA findings and Trimr implementation

The supplied artifact is `rea-project/cc_website_download.apk`, package
`com.lemon.lvoverseas`, version 13.6.0. The saved manifest map records SHA-256
`f2d5cf017bc4bf5a2d3e500a1a8c13cf0c83e3fa1bc707c6603e91af9b77612a`.
Archive evidence identity: `ev_a2ec3c718a349759f0bc419a1c3053208aa82fd2c70c765dac319420d4ebb3ff`.

These are static findings, not observations of the original app running.
`rea-android.json` reports an unavailable JADX provider. The saved local DEX
parser extracted API signatures; it did not recover method implementations.

| Saved reference | Observation | Trimr implementation choice |
| --- | --- | --- |
| `apk-analysis/track-api.txt`, VETrackParams.Builder | Path, sequence in/out, trim in/out, layer, speed setters | Immutable source offset, timeline placement, duration, layer and speed |
| Same file, addTrack/removeTrack signatures | Native SDK exposes track operations | Add/import, remove, move, trim, split, volume/mute controls |
| Same file, nativeExecuteFFmpegCommand/execFFmpegCommand | FFmpeg command entry points exist | Independent FFmpeg filtergraph renderer; the original rendering pipeline is unknown |
| `apk-analysis/manifest-feature-map.md` | Declared media selection, audio, draft and export screens | Local media picker, audio tracks, versioned project library, MP4 export |

Project storage, undo/redo, the file schema, preview caching, mixing policy and
export presets are Trimr design decisions. The saved evidence does not establish
the original app's exact timing units, UI layout, mixing rules, persistence format
or feature availability. No proprietary SDK is copied into Trimr.

## Implemented local workflow

- Import local videos/audio into app-owned storage; probe stream availability.
- Move, trim inward, split at the playhead, assign video/audio layers.
- Set speed from 0.25x to 4x; preserve the selected source interval.
- Set volume from 0–200% or mute; all audible tracks are mixed.
- Undo/redo, grouping a drag gesture into one history entry.
- Autosave drafts, name/save/open/new projects, recover interrupted metadata writes.
- Detect missing source files when reopening a project.
- Render 720p/1080p 30 fps MP4 with black gaps, aspect-fit visual layers,
  source trims/speed, embedded audio plus audio tracks, and output limiting.
- Render/cache a 360p mixed preview when Play is pressed after edits; scrubbing
  uses that preview when available and otherwise shows the top video source.
- Export progress/cancellation and copy a completed export through the system picker.

Higher visual layers composite using bounds and opacity; equal-layer ties use insertion order.
Embedded audio from covered video clips remains audible unless muted. Preview
and export share this policy. A preview render may take time on long projects.

## Device checklist

1. Import two videos and an audio file; audio starts at the current playhead.
2. Scrub, drag, trim, split, change speed/layer/volume and undo/redo each operation.
3. Press Play; verify the prepared mix, gaps and layer changes.
4. Save a named draft, create a new project and reopen the saved draft.
5. Export and use Save a copy; play the resulting file outside Trimr.
6. Cancel rendering and confirm editing remains available.

Automated native smoke test:
`flutter test integration_test/timeline_render_test.dart -d DEVICE_ID --flavor integration --no-uninstall`.
It synthesizes media in an isolated temporary directory and checks rendered
pixel colors, gaps, duration, audio streams and audible/silent intervals.

Verified on 2026-10-20: 35 unit/widget tests passed; expanded native render smoke test
passed on TECNO KJ6 (Android 13, arm64). The Android debug build installed
successfully. Static analysis passed. iOS and long-project performance have not
been validated on hardware.

## Remaining product scope

The subsequent visual editing pass adds generated thumbnails/waveforms, snapping,
text and image/shape stickers, four effect presets, opacity, fades/dissolves and
canvas PiP positioning/resizing. These fields persist in projects with defaults
for older drafts. Native testing checks actual rendered text/sticker pixels,
PiP bounds, monochrome output, dissolve blending and cache generation.

The later expansion adds voiceover recording, transform keyframes, rotation/flip, center crop, canvas formats, animated stickers, SRT captions, audio fades/denoise/extraction, media relinking/cleanup and persisted export settings. See [expanded editing](expanded-editing.md) for controls and limits. These are independent Trimr implementations, not recovered proprietary workflows. Cloud/templates, accounts, AI tools and publishing remain at the [backend proposal](backend-plan.md) stage.
