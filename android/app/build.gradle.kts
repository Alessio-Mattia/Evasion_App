import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The values of --dart-define-from-file (env/<environment>.json), which
// Flutter passes to Gradle as base64-encoded KEY=VALUE entries.
val dartDefines: Map<String, String> =
    (project.findProperty("dart-defines") as String?)
        ?.split(",")
        ?.mapNotNull { entry ->
            val pair = String(Base64.getDecoder().decode(entry))
                .split("=", limit = 2)
            if (pair.size == 2) pair[0] to pair[1] else null
        }
        ?.toMap()
        ?: emptyMap()

// The string resources Firebase reads when the app process starts, as
// google-services.json would give them: Firebase is then ready even when a
// push wakes the closed app, before any Dart code runs. Without these
// values (tests, local stack without Firebase), nothing is added.
val firebaseResources = mapOf(
    "google_app_id" to "FIREBASE_ANDROID_APP_ID",
    "google_api_key" to "FIREBASE_ANDROID_API_KEY",
    "gcm_defaultSenderId" to "FIREBASE_MESSAGING_SENDER_ID",
    "project_id" to "FIREBASE_PROJECT_ID",
)

android {
    namespace = "ch.mattia.evasion"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ch.mattia.evasion"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        for ((resource, key) in firebaseResources) {
            dartDefines[key]?.takeIf { it.isNotEmpty() }?.let {
                resValue("string", resource, it)
            }
        }
    }

    // Disabled by default since AGP 9; the flavors use resValue for the app name.
    buildFeatures {
        resValues = true
    }

    flavorDimensions += "env"
    productFlavors {
        create("dev") {
            dimension = "env"
            applicationIdSuffix = ".dev"
            resValue("string", "app_name", "Evasion Dev")
        }
        create("prod") {
            dimension = "env"
            resValue("string", "app_name", "Evasion")
        }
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
