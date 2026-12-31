import java.net.URI
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Flutter encodes each --dart-define separately. Reject unsafe builds before packaging.
val dartDefines = providers.gradleProperty("dart-defines").orElse("")
val verifyApiBase = tasks.register("verifyApiBase") {
    inputs.property("defines", dartDefines)
    doLast {
        val endpoints = dartDefines.get().split(',')
            .map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
            .filter { it.startsWith("API_BASE=") }
        val uri = endpoints.singleOrNull()?.substringAfter("=")?.let {
            runCatching { URI(it) }.getOrNull()
        }
        check(uri != null && uri.scheme.equals("https", ignoreCase = true) &&
            !uri.host.isNullOrBlank() && uri.rawUserInfo == null &&
            uri.rawQuery == null && uri.rawFragment == null &&
            !uri.rawAuthority.endsWith(":") && (uri.port == -1 || uri.port in 1..65535)) {
            "Set --dart-define=API_BASE=https://your-server/api for non-debug builds."
        }
    }
}
tasks.matching { it.name == "preReleaseBuild" || it.name == "preProfileBuild" }
    .configureEach { dependsOn(verifyApiBase) }

android {
    namespace = "com.mediai.mediai"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    //compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        //sourceCompatibility = JavaVersion.VERSION_17
        //targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.mediai.mediai"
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
        multiDexEnabled = true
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
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
