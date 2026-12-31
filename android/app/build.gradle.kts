import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// The signing key and the Facebook app. This file is never in the repository, and the app also builds without it.
val mine = Properties().apply {
    rootProject.file("private.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

android {
    namespace = "io.github.jassimalbreekan.linemark"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.jassimalbreekan.linemark"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // The phone AI exists only for 64-bit devices.
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
        val facebook = mine.getProperty("facebookAppId", "0")
        resValue("string", "facebook_app_id", facebook)
        resValue("string", "fb_login_protocol_scheme", "fb$facebook")
        resValue("string", "facebook_client_token", mine.getProperty("facebookClientToken", "none"))
    }

    signingConfigs {
        if (mine.containsKey("storeFile")) create("release") {
            storeFile = file(mine.getProperty("storeFile"))
            storePassword = mine.getProperty("storePassword")
            keyAlias = mine.getProperty("keyAlias")
            keyPassword = mine.getProperty("keyPassword")
        }
    }

    buildTypes {
        debug {
            // An app of its own on the phone: a test never touches the real one and its data.
            applicationIdSuffix = ".debug"
        }
        release {
            // Without the key, a release build still works, signed with the debug key.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
}
