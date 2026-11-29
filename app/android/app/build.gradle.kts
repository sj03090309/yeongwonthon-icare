import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Flutter passes dart-defines as comma-separated base64 entries.
for (mode in listOf("Release", "Profile")) {
    val validateApi = tasks.register("validate${mode}ApiBase") {
        doLast {
            val properties = Properties()
            rootProject.file("local.properties").inputStream().use { properties.load(it) }
            val flutterRoot = properties.getProperty("flutter.sdk")
                ?: throw GradleException("flutter.sdk is missing from local.properties")
            val executable = if (System.getProperty("os.name").startsWith("Windows")) "dart.exe" else "dart"
            val result = ProcessBuilder(
                "$flutterRoot/bin/cache/dart-sdk/bin/$executable",
                rootProject.file("../tool/validate_api_base.dart").absolutePath,
                mode.lowercase(),
                project.findProperty("dart-defines")?.toString() ?: ""
            ).inheritIO().start().waitFor()
            if (result != 0) throw GradleException(
                "Release/profile builds require a valid HTTPS ICARE_API_BASE_URL. " +
                    "Pass --dart-define=ICARE_API_BASE_URL=https://your-api-host"
            )
        }
    }
    tasks.matching {
        it.name == "pre${mode}Build" || it.name == "compileFlutterBuild$mode"
    }.configureEach {
        dependsOn(validateApi)
    }
}

android {
    namespace = "kr.icare.icare_home"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "kr.icare.icare_home"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 29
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

dependencies {
    implementation("androidx.work:work-runtime:2.11.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}
