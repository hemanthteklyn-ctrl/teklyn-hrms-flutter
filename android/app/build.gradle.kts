import com.android.build.api.dsl.ApplicationExtension
import groovy.json.JsonSlurper
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

extensions.configure<ApplicationExtension>("android") {
    namespace = "com.example.attendence_poc"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.attendence_poc"
        // Minimum SDK 24 for Supabase OAuth, Credential Manager / Google Sign-In, and AndroidX DataStore
        val localProperties = Properties()
        val localFile = rootProject.file("local.properties")
        if (localFile.isFile) {
            localFile.inputStream().use { stream ->
                localProperties.load(stream)
            }
        }
        val dartEnvJson = runCatching {
            val envFile = rootProject.file("../.env.json")
            if (envFile.isFile) {
                @Suppress("UNCHECKED_CAST")
                JsonSlurper().parse(envFile) as? Map<String, Any?>
            } else {
                null
            }
        }.getOrNull()
        val resolvedMapsKey = listOf(
            providers.gradleProperty("OFFICE_MAPS_ANDROID_KEY").orNull,
            providers.gradleProperty("GOOGLE_MAPS_API_KEY").orNull,
            providers.environmentVariable("OFFICE_MAPS_ANDROID_KEY").orNull,
            providers.environmentVariable("GOOGLE_MAPS_API_KEY").orNull,
            localProperties.getProperty("OFFICE_MAPS_ANDROID_KEY"),
            localProperties.getProperty("GOOGLE_MAPS_API_KEY"),
            dartEnvJson?.get("OFFICE_MAPS_ANDROID_KEY")?.toString(),
            dartEnvJson?.get("GOOGLE_MAPS_API_KEY")?.toString(),
        ).mapNotNull { it?.trim() }.firstOrNull {
            it.isNotEmpty() &&
                !it.startsWith("YOUR_", ignoreCase = true) &&
                !it.startsWith("REPLACE", ignoreCase = true) &&
                !it.contains("PLACEHOLDER", ignoreCase = true)
        } ?: ""
        manifestPlaceholders["officeMapsKey"] = resolvedMapsKey
        minSdk = 24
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

dependencies {
    implementation("com.google.mlkit:face-detection:16.1.7")
}

flutter {
    source = "../.."
}
