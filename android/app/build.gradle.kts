plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.angoon"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.angoon"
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

// Flutter passes the device architectures with -Ptarget-platform.
val flutterTargets = providers.gradleProperty("target-platform")
    .orElse("android-arm64,android-x64").get().split(",")
val rustAbis = listOfNotNull(
    "arm64-v8a".takeIf { "android-arm64" in flutterTargets },
    "x86_64".takeIf { "android-x64" in flutterTargets }
)
val compileGit = tasks.register<Exec>("compileAngoonGit") {
    workingDir(rootProject.projectDir.parentFile)
    inputs.files(fileTree("../../rust/src"), "../../rust/build.rs", "../../rust/Cargo.toml",
        "../../rust/Cargo.lock", "../../tool/android-rust.sh")
    inputs.property("abis", rustAbis)
    outputs.files(rustAbis.map { "src/main/jniLibs/$it/libangoon_git.so" })
    doFirst { check(rustAbis.isNotEmpty()) { "Angoon requires ARM64 or x86_64" } }
    commandLine(listOf("bash", "tool/android-rust.sh") + rustAbis)
}
tasks.named("preBuild") { dependsOn(compileGit) }
