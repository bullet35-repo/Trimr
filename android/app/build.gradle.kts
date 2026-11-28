import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Device-test cleanup must never target the user's normal Trimr installation.
val deviceTestTarget = (project.findProperty("target") as String?).orEmpty()
val deviceTestDefines = (project.findProperty("dart-defines") as String?).orEmpty()
    .split(",").any { encoded ->
        runCatching {
            String(Base64.getDecoder().decode(encoded))
                .startsWith("INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=")
        }.getOrDefault(false)
    }
if ((deviceTestDefines || deviceTestTarget.contains("integration_test") ||
        deviceTestTarget.contains("flutter_test_listener")) &&
    gradle.startParameter.taskNames.any { it.contains("Production", ignoreCase = true) }) {
    throw GradleException("Run device tests with --flavor integration. Production drafts must remain untouched.")
}

android {
    namespace = "com.trimr.trimr"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    flavorDimensions += "installation"
    productFlavors {
        create("production") { dimension = "installation" }
        create("integration") {
            dimension = "installation"
            applicationIdSuffix = ".integration"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.trimr.trimr"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
