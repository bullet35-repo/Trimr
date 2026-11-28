# Android device tests and draft safety

The installed Flutter SDK defaults to uninstalling an integration-test app after
the test finishes. If tests use the normal application ID, Android also removes
that app's internal project JSON, recovery copies and imported media. Local
backups inside the app do not survive uninstall. Gallery originals copied into
Trimr are separate files and are not removed by this cleanup.

Use the isolated test installation:

```powershell
./tool/test_android.ps1 -Device DEVICE_ID
```

Or explicitly use both safeguards:

```text
flutter test integration_test/realtime_preview_test.dart -d DEVICE_ID --device-user 0 --flavor integration --no-uninstall
```

The integration flavor uses `com.trimr.trimr.integration`, labeled **Trimr Tests**.
The helper targets Android user 0 by default; use `-DeviceUser ID` for a different
authorized profile.
Normal `flutter run` defaults to `production`, retaining `com.trimr.trimr`.
Gradle rejects known integration-test targets/defines on production tasks before
installation. Never pass a production APK as a device-test application binary,
clear its data, or uninstall it to resolve an installation problem.

Use an emulator or the isolated package for destructive/recovery tests. Copy any
data that must survive off the device before altering installation identifiers or
running cleanup commands. MP4 exports preserve the rendered video, not editable
timeline metadata.
