import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

val flutterAbis = mapOf(
    "android-arm" to "armeabi-v7a",
    "android-arm64" to "arm64-v8a",
    "android-x64" to "x86_64",
)
val targetAbis = providers.gradleProperty("target-platform").orNull
    ?.split(",")
    ?.mapNotNull(flutterAbis::get)
    .orEmpty()
val splitPerAbi = providers.gradleProperty("split-per-abi").orNull.toBoolean()
val releaseAbi = if (targetAbis.singleOrNull() == "x86_64") "x86_64" else "arm64-v8a"
val releaseKeyFile = rootProject.file("key.properties")
val releaseKey = Properties()
if (releaseKeyFile.isFile) {
    releaseKeyFile.inputStream().use { releaseKey.load(it) }
}

android {
    namespace = "cn.agentmonitor.agent_monitor"
    compileSdk = 36
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    defaultConfig {
        applicationId = "cn.agentmonitor.agent_monitor"
        minSdk = flutter.minSdkVersion
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
    signingConfigs {
        if (releaseKeyFile.isFile) {
            create("ownerRelease") {
                storeFile = rootProject.file(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("storePassword")
                keyAlias = releaseKey.getProperty("keyAlias")
                keyPassword = releaseKey.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        // Split builds use Flutter's ABI splits, which conflict with NDK filters.
        if (!splitPerAbi && targetAbis.isNotEmpty()) {
            configureEach {
                ndk.abiFilters.clear()
                ndk.abiFilters.addAll(targetAbis)
            }
        }
        release {
            if (!splitPerAbi) {
                ndk.abiFilters.clear()
                ndk.abiFilters.add(releaseAbi)
            }
            signingConfig = signingConfigs.findByName("ownerRelease")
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
    implementation("androidx.core:core:1.17.0")
}
