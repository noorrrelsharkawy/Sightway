plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = System.getenv("SIGHTWAY_KEYSTORE")
android {
    namespace = "org.sightway.companion"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    defaultConfig {
        applicationId = "org.sightway.companion"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
    // An ARM64-only Flutter build should not advertise other ABIs from the ONNX AAR.
    if (providers.gradleProperty("target-platform").orNull == "android-arm64") {
        packaging {
            jniLibs.excludes.addAll(setOf("**/armeabi-v7a/*.so", "**/x86_64/*.so", "**/x86/*.so"))
        }
    }
    if (signingFile != null) {
        signingConfigs {
            create("sightway") {
                storeFile = file(signingFile)
                storePassword = System.getenv("SIGHTWAY_PASSWORD")
                keyAlias = "sightway"
                keyPassword = storePassword
            }
        }
    }
    buildTypes {
        release {
            if (signingFile != null) signingConfig = signingConfigs.getByName("sightway")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 }
}
dependencies {
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.28.0")
}
flutter { source = "../.." }
