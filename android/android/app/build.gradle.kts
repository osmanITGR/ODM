import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing details live outside the repo so the keystore password is
// never committed. Without the file, release builds fall back to debug keys.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.osmanit.odm"
    // receive_sharing_intent compiles against 37; the plugin with the highest
    // requirement sets the floor for the whole app.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications uses java.time, which only exists from
        // API 26 — desugaring back-fills it for the older devices minSdk allows.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.osmanit.odm"
        // Flutter's default is 24, comfortably above what MediaMuxer, the
        // foreground service types and core library desugaring require.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The Google Play build drops the self-updater's install permission and
    // flags itself as a store build; see src/play and tool/build_play.ps1.
    // Switched on with -Pplay=true, so a plain `flutter build` still
    // produces the GitHub build.
    if (project.hasProperty("play")) {
        sourceSets.getByName("release").manifest.srcFile("src/play/AndroidManifest.xml")
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                // Lets `flutter build apk --release` work before a key exists;
                // an APK signed this way cannot be updated in place later.
                signingConfigs.getByName("debug")
            }

            // Lets Play symbolicate native crashes from the bundle.
            ndk.debugSymbolLevel = "SYMBOL_TABLE"

            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
