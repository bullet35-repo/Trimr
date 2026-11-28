# Android device testing

- Device integration tests must use the `integration` flavor, whose application
  ID is `com.trimr.trimr.integration`. Use `tool/test_android.ps1` or include
  `--flavor integration --no-uninstall` explicitly.
- Never install or run an integration-test artifact using `com.trimr.trimr`.
  Flutter test cleanup can uninstall that package and erase personal drafts.
- Normal development uses the default `production` flavor and `flutter run`.
  Do not uninstall, clear data, or run test cleanup against the normal app.
- Gradle rejects production integration-test builds. Keep this guard when
  modifying flavors, targets or application IDs.
