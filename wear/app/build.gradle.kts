import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// The same private key as the phone app; see "Signing" in CLAUDE.md.
val keyFile = rootProject.file("../android/key.properties")
val key = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use(::load) }

android {
    namespace = "com.octavianu.morning_glory.wear"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.octavianu.pushback"
        minSdk = 30
        targetSdk = 34
        versionCode = 5
        versionName = "1.4.0"
    }

    // Same key as the phone app: the Wear data layer only links apps with
    // the same package name AND signature.
    signingConfigs {
        if (keyFile.exists()) create("private") {
            storeFile = file(key.getProperty("storeFile"))
            storePassword = key.getProperty("storePassword")
            keyAlias = "pushback"
            keyPassword = key.getProperty("storePassword")
        }
    }

    buildTypes {
        debug { signingConfigs.findByName("private")?.let { signingConfig = it } }
        release {
            signingConfig = signingConfigs.findByName("private")
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    lint { abortOnError = false }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-wearable:20.0.1")
    implementation("androidx.core:core-ktx:1.16.0")
    testImplementation("junit:junit:4.13.2")
}
