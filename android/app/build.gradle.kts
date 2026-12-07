import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    // Note: 'kotlin-android' is omitted because AGP 9.0+ includes Kotlin support natively.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

val isReleaseBuildRequested = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
}

android {
    namespace = "com.klinciti.admin"
    // Hardcoded to 36 to satisfy flutter_ringtone_player requirements
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.klinciti.admin"
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Compact build: keep only Russian and English system strings (AGP 8.8+/9.0+)
    androidResources {
        localeFilters += listOf("ru", "en")
    }

    signingConfigs {
        create("release") {
            val storeFilePath = keystoreProperties.getProperty("storeFile")?.trim()
            val resolvedStorePassword = keystoreProperties.getProperty("storePassword")?.trim()
            val resolvedKeyAlias = keystoreProperties.getProperty("keyAlias")?.trim()
            val resolvedKeyPassword = keystoreProperties.getProperty("keyPassword")?.trim()

            if (isReleaseBuildRequested) {
                if (!keystorePropertiesFile.exists()) {
                    throw GradleException("Missing android/key.properties for release build.")
                }
                if (storeFilePath.isNullOrEmpty() ||
                    resolvedStorePassword.isNullOrEmpty() ||
                    resolvedKeyAlias.isNullOrEmpty() ||
                    resolvedKeyPassword.isNullOrEmpty()
                ) {
                    throw GradleException(
                        "android/key.properties must define storeFile, storePassword, keyAlias, and keyPassword."
                    )
                }
                val resolvedKeystore = file(storeFilePath)
                if (!resolvedKeystore.exists()) {
                    throw GradleException("Release keystore file not found: ${resolvedKeystore.absolutePath}")
                }
            }

            if (!storeFilePath.isNullOrEmpty()) {
                storeFile = file(storeFilePath)
                storePassword = resolvedStorePassword
                keyAlias = resolvedKeyAlias
                keyPassword = resolvedKeyPassword
            }
        }
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("release")

            // R8 code shrinking, obfuscation & unused resource removal
            isMinifyEnabled = true
            isShrinkResources = true
            isDebuggable = false

            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )

            ndk {
                // Keeps Play Store / Crashlytics stack traces readable without bloating APK
                debugSymbolLevel = "SYMBOL_TABLE"
            }
        }
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
                "DebugProbesKt.bin"
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}