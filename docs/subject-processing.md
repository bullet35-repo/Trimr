# Local voice cleanup and person cutouts

Select an audio/video clip and choose **Voice cleanup**. Speech filtering reduces
steady hiss/hum and attenuates quiet gaps. A bundled RNNoise model runs through
FFmpeg's arnndn filter, followed by speech EQ and gentle gating. It cannot separate
simultaneous speakers or guarantee removing music. A filtered copy is created;
the input is never edited.
Undo compares/restores the previous source during the editing session.

Select a video and choose **Remove BG** to keep people with ML Kit's bundled
selfie segmentation model. Put a background clip on a lower video layer. This is
person segmentation, not arbitrary object removal. Hair, blur, occlusions and fast
motion can produce imperfect edges. No credentials or server are needed.

Masks are sampled at 12 fps, with soft confidence edges and temporal smoothing.
Colour keeps its source cadence; output is limited to 720 pixels on its longer
side. Transparent QTRLE MOV preserves alpha for export, but uses significantly
more space than H.264. Decoded frames are processed in bounded batches; masks and
the encoded result need temporary storage. Progress and cancellation are supported.
Playback uses the existing rendered-composition preview path for transparent video.

Voice cleanup retains the original source clock up to the selected clip's
source end. Background removal processes only the selected source interval and
rebases animation keys, including interpolated boundary values. Trims, speed,
audio fades and keyframe motion stay aligned. The generated source limit prevents
extending into footage that was not processed.
Original files remain intact, and normal project persistence records the new source.
Cancel/failure removes uncommitted output and temporary frames.

Android requires API 24 in this app. The community ML Kit Flutter bridge also
supports iOS 15.5+; iOS builds require macOS/Xcode and have not been verified here.
SDK reference: https://developers.google.com/ml-kit/vision/selfie-segmentation/android

Device verification must use `tool/test_android.ps1 -Device DEVICE -Test
integration_test/subject_processing_test.dart`, which targets the separate
`com.trimr.trimr.integration` installation. Never use production for device tests.

Verified on TECNO KJ6 / Android 13: RNNoise processing reduces a deterministic
white-noise fixture's mean squared amplitude by at least half; the filtered video
opens in the native player. Segmentation removes an empty scene and retains both
opaque person pixels and transparent background pixels in Google's public
MediaPipe portrait fixture. Trimmed cutouts compose and export over another video.
These checks establish pipeline correctness, not universal perceptual quality.
The portrait is fetched into test-only temporary storage, not bundled in the app.
