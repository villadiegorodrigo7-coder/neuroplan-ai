import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.isFile) {
        keyPropertiesFile.inputStream().use { load(it) }
    }
}

val releaseStoreFile = providers.environmentVariable("NEUROPLAN_ANDROID_KEYSTORE_FILE")
    .orNull ?: keyProperties.getProperty("storeFile")
val releaseStorePassword = providers.environmentVariable("NEUROPLAN_ANDROID_KEYSTORE_PASSWORD")
    .orNull ?: keyProperties.getProperty("storePassword")
val releaseKeyAlias = providers.environmentVariable("NEUROPLAN_ANDROID_KEY_ALIAS")
    .orNull ?: keyProperties.getProperty("keyAlias")
val releaseKeyPassword = providers.environmentVariable("NEUROPLAN_ANDROID_KEY_PASSWORD")
    .orNull ?: keyProperties.getProperty("keyPassword")
val releaseSigningReady = listOf(
    releaseStoreFile, releaseStorePassword, releaseKeyAlias, releaseKeyPassword
).all { !it.isNullOrBlank() }

android {
    namespace = "com.neuroplan.neuroplan_ai"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.neuroplan.neuroplan_ai"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningReady) {
            create("release") {
                storeFile = rootProject.file(requireNotNull(releaseStoreFile))
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

tasks.configureEach {
    if (name == "packageRelease" || name == "packageReleaseBundle") {
        doFirst {
            check(releaseSigningReady) {
                "Configura la clave de firma de Neuroplan antes de compilar una versión de distribución."
            }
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
