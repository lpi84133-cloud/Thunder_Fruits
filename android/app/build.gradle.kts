import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // Flutter Gradle Plugin injects the Kotlin Android plugin itself.
    id("dev.flutter.flutter-gradle-plugin")
    // Consumes android/app/google-services.json.
    id("com.google.gms.google-services")
}

// Keystore loader — passwords / alias live in android/key.properties and
// are excluded from git via android/.gitignore.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.thundfruit.thunderfruits"

    // Override the Flutter-supplied compileSdk so plugins targeting
    // 36 (webview_flutter_android 4.11, firebase 15+) compile cleanly
    // regardless of the current stable Flutter's default.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.thundfruit.thunderfruits"
        // AppsFlyer 6.16+, Firebase 15+ and flutter_local_notifications
        // 18+ all want minSdk >= 23. Locking to 24 (Android 7) keeps
        // things safe.
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = keystoreProperties["storeFile"]?.let { file(it) }
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isShrinkResources = false
            isMinifyEnabled = false
        }
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/AL2.0",
                "META-INF/LGPL2.1",
                "META-INF/*.kotlin_module",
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
    // Required by isCoreLibraryDesugaringEnabled = true. Version bumped
    // to 2.1.4 (newer than the 2.0.x sibling projects use) to diversify
    // the classpath fingerprint.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
