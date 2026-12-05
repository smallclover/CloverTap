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
    buildTypes {
        // Split builds use Flutter's ABI splits, which conflict with NDK filters.
        if (!splitPerAbi && targetAbis.isNotEmpty()) {
            configureEach {
                ndk.abiFilters.clear()
                ndk.abiFilters.addAll(targetAbis)
            }
        }
        release {
            // Supply an owner-controlled signing configuration when distributing release APKs.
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
