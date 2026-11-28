# GL Transitions integration

Trimr includes eight MIT-licensed shaders from the upstream GL Transitions
collection, pinned at revision `e1e4bde9b4dad3cb7bdd7ed28e4b97f469d90448`:
Cross warp, Dreamy, Swirl, Glitch Memories, Directional wipe, Circle open,
Window slice and Pixelize. This is a supported subset, not the whole collection.

Original sources, author credits, license and provenance are in
`assets/gl_transitions/`. `tool/vendor_gl_transitions.ps1` reproduces the vendor
step. The adapted `.frag` files wrap the upstream transition function for
Flutter's runtime shader API, converting texture coordinates and fixing shader
parameters at their upstream defaults. Duration is adjustable from 0.1–2 s.
License text and author notices are bundled and available from the Projects menu.

## Usage

Place two full-frame, fully opaque clips adjacent on the same layer. Select the
incoming clip, choose Transition, select a GL shader and duration, then Apply.
The incoming clip overlaps the end of its predecessor by the selected duration.
The picker animates the shader with cached source images or sample images.
Play prepares a moving-video preview using the same shader as export. Higher
video/image layers are composited afterward.

Changing a GL selection adjusts the existing overlap rather than shifting the
clip repeatedly. None restores the hard-cut boundary. Boundary/layer edits that
invalidate a pairing clear its GL metadata; reapply afterward. Triple overlaps
and transitions involving PiP/partial-opacity pairs are rejected. Regular fades
and dissolves remain available.

## Preview and export

The bundled FFmpeg is unchanged; no unprovided `gltransition` filter is assumed.
The renderer first renders source overlap intervals with offsets, speed, aspect
fitting and color effects. It extracts synchronized moving frames, runs the actual
GL shader with Flutter's FragmentProgram/Canvas renderer, encodes the shader
frames as a temporary transition patch, then composites the remaining layers and
original audio mix with FFmpeg.

Audio remains additive mixing with gain/mute and limiting; GL shaders affect
visuals. Temporary intermediates are removed after completion or failure.
Cancellation epochs allow cancellation between FFmpeg jobs and during the GPU
frame loop. PNG intermediates add disk I/O and processing time; long/high-resolution
projects need performance testing.

`buildCommand()` rejects unprepared GL metadata. Call `render()` for the complete
pipeline so shader selections cannot silently export as hard cuts. Project JSON
retains shader ID, source clip ID and duration with defaults for older projects.

## Verification

Unit tests cover pairing, replacement without timing drift, persistence,
invalidation and rejected overlap/transform cases alongside editor regressions.
`flutter test integration_test/gl_transition_test.dart -d DEVICE_ID --flavor integration --no-uninstall` checks all
eight shaders' endpoint pixels and texture orientation, then exports a GL
cross-warp timeline and checks decoded pixels before, during and after the
transition. This passed on TECNO KJ6 (Android 13, arm64). iOS shader execution
and high-resolution performance remain unverified.

Sources: https://github.com/gl-transitions/gl-transitions and
https://docs.flutter.dev/ui/design/graphics/fragment-shaders.
