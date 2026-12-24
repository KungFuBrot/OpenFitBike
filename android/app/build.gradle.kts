import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The key for published versions lives outside the repository. Without it the
// release build uses the debug key, which is fine for a phone of your own.
val keyFile = File(System.getProperty("user.home"), "keys/openfitbike/key.properties")
val key = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use { load(it) } }

android {
    namespace = "io.github.kungfubrot.openfitbike"
    // The health plugin's Health Connect client needs API 37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.kungfubrot.openfitbike"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Health Connect starts at Android 9.
        minSdk = 28
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = file(key.getProperty("storeFile"))
                storePassword = key.getProperty("storePassword")
                keyAlias = key.getProperty("keyAlias")
                keyPassword = key.getProperty("keyPassword")
            }
        }
    }

    // Compresses the libraries. That halves the download, which people get from GitHub and not
    // from the Play Store.
    packaging { jniLibs { useLegacyPackaging = true } }

    // Lint also looks at the libraries, and crashes on maplibre_gl without Java 21.
    lint { checkReleaseBuilds = false }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (keyFile.exists()) "release" else "debug")
        }
    }
}

// The published app is for 64-bit ARM phones. The map library alone would add about 10 MB
// for each other processor type, and Flutter overrides the usual abiFilters.
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        listOf("armeabi-v7a", "x86", "x86_64").forEach {
            variant.packaging.jniLibs.excludes.add("lib/$it/**")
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
