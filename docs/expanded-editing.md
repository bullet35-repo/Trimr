# Expanded local editing

The app opens on the Trimr home screen. New video opens an empty editor; Recent
projects reopens a saved draft with its canvas and settings. The editor's Home
button returns to this library after saving edits. Pull down to refresh drafts.
Keyframes opens the Make it move panel with playhead status, timestamp chips,
an Add keyframe action and removal for the key at the playhead.

## Where to find the tools

- Top resolution button → Canvas & export: 16:9, 9:16, 1:1, 4:5 or 4:3;
  480/720/1080 short-edge resolution; 24/25/30/60 fps; automatic or fixed bitrate.
  Format and export settings are saved with the project and participate in undo.
- Select a visual clip → Effects/PiP: center crop to fill, 90-degree rotation,
  horizontal/vertical flip, effects, opacity and bounds.
- Select a clip → Duplicate or Ripple delete. Ripple delete closes the gap on
  that track only and rejects overlapping clips on the same track.
- Select clips opens a checklist for batch delete or moving the selected group
  to the playhead while preserving its relative timing.
- Drag either trim handle outward to restore source media. Leading restoration
  stops at timeline zero/source zero; trailing restoration stops at the imported
  source duration. Old drafts without source-duration metadata can restore their
  leading edge; relink their media to enable trailing restoration.
- Voiceover records microphone audio and inserts it at the captured playhead.
  Start is explicit; Stop & add commits it. Cancel/backgrounding discards the take.
- Select a video with audio → Extract audio: add an independent audio track and
  mute that video as one undoable edit. Settings provides audio fades and basic
  FFT noise reduction. Export applies processing before gain/mixing.
- Text includes sans, serif and monospace families, bold, italic, background and
  colors. Appearance is saved for later editing; rasterized PNGs are exported.
- Captions imports UTF-8 SRT as editable text clips relative to the playhead.
  Import is atomic and limited to 500 cues/1 MB. Automatic transcription is part
  of the proposed backend, not the local SRT importer.
- Stickers → Animated imports GIF/animated WebP, preserving decoded frame times
  and alpha in a local QTRLE intermediate. Limit: 25 MB input, 2–300 frames,
  30 seconds, width downsampled to at most 512 pixels and height at most 1024.
  Draft canvas uses a cached still; rendered playback/export animates the sticker.
- Editor overflow menu → Manage media: replace/relink clips with validated media;
  Clean unused imports reviews files before deleting them. Current timeline,
  undo/redo, saved drafts and recovery copies protect referenced sources.
  Unreadable draft metadata stops cleanup.

## Transform animation

Select a visual clip and choose Keyframes. Add a key at the current playhead,
move to another time inside the clip, and drag/resize the canvas bounds or change
opacity in Effects. Once animation exists these changes add/update a key at the
playhead. Keys interpolate position, width, height and opacity linearly and hold
their first/last values outside the keyed interval.

The key list can seek, remove a key or clear animation. Visible keys also
appear as white diamonds directly on the timeline
clip; the key at the playhead turns gold. Tap a diamond to seek/select it and
choose Remove keyframe or Keep keyframe. Removal is undoable. Keys outside the
trimmed source interval are hidden.

Up to 32 keys are retained
per clip. Source timestamps keep animation aligned after trims, splits and speed
changes. Clear animation freezes the evaluated transform at the current playhead.
Center crop and GL transition pairs currently require nonanimated transforms;
invalid combinations are rejected. Rotation, flips and color effects remain
constant over the clip. Keyframes can animate text and sticker clips too.

## Playback and transitions

Ordinary multi-track projects play source video/audio directly against one
timeline clock. Every visible video has its own native player, so the background
and PiP layers move together. Text, images, transform keys, rotation/flip, opacity
and draft color effects composite in Flutter while source audio plays together.
Source trims, speed and audio fades are applied live. Active clips stay warm;
upcoming clips preload near their boundaries without delaying Play. No full
timeline MP4 is prepared for this path. A decoder may still need to buffer when
opening an uncached source. Drift corrections are rate-limited.

GL transitions, QTRLE animated stickers, audio noise reduction and gain above
100% retain the exact rendered-preview path. Live color effects and audio mixing
are editing previews; final export uses the FFmpeg renderer and limiter.
Canvas gestures commit once on release; seeks, history and autosave are deferred
until completion. Rapid live seeks are coalesced and obsolete setup work is
discarded when the playhead moves again.

Verified on TECNO KJ6: two moving video layers plus a separate audio track played
simultaneously and advanced their native positions, without any preview export.
Run `flutter test integration_test/realtime_preview_test.dart -d DEVICE_ID --flavor integration --no-uninstall`.

The eight bundled GL transitions now expose duration and effect strength.
Strength blends between a plain crossfade (0%) and the upstream shader (100%).
It is saved and applied identically in picker previews and exported shader frames.
This remains a curated eight-shader subset, not the entire upstream collection;
individual upstream uniforms remain at their defaults.

High-resolution/long-project GL previews still create frame intermediates and
require performance testing. This release does not provide a general real-time
GPU timeline compositor or performance guarantees on all devices.

## Validation and remaining scope

Run `flutter test`, `flutter analyze` and
`flutter test integration_test/expanded_render_test.dart -d DEVICE_ID --flavor integration --no-uninstall`.
The native test checks portrait dimensions/frame rate, rotated color regions,
moving/scaling/fading clip pixels and animated sticker color changes. Existing
native tests cover timeline mixing and GL shader endpoints/export. Microphone
permission/recording, file picking/relinking and long-project responsiveness still
need manual testing. iOS native behavior has not been verified on hardware.

Verified on 2026-10-20: 47 unit/widget tests plus the local all-shader pixel test
passed; static analysis was clean. The expanded portrait/animation/sticker native
test passed on TECNO KJ6. The final Android GL-strength test was interrupted by
wireless ADB going offline, before its suite loaded; strength/endpoints passed
in the local Flutter renderer. Microphone capture remains a manual device check.

Accounts, cloud draft sync, automatic transcription, templates/publishing and
other AI workflows are not connected. See [the backend proposal](backend-plan.md).
