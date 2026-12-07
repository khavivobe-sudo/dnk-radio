import java.io.FileInputStream
import java.util.Properties
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties (keystore generated for the
// Play Store handover). Falls back to debug signing so local release builds work.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}

/**
 * The oldest Android this build installs on.
 *
 * Declared as a named constant on purpose. Flutter's built-in
 * `MinSdkVersionMigration` scans the app Gradle file on every build and rewrites
 * any *literal* `minSdk = <16..23>` back to `flutter.minSdkVersion` (which is 24
 * in Flutter 3.47). A named value is not matched by that regex, so the floor
 * stays where we put it instead of silently climbing back to 24.
 *
 * Flutter 3.47 still accepts API 23 — its dependency checker hard-errors only
 * below 23 and merely warns at 23.
 */
val dnkMinSdk = 23

android {
    namespace = "app.dnkradio.dnk_radio"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Store id. Kept distinct from the Kotlin namespace so it can stay stable.
        applicationId = "app.dnkradio"
        minSdk = dnkMinSdk
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        resourceConfigurations += listOf("vi", "en")
    }

    // ---------------------------------------------------------------------
    // Per-ABI APKs.
    //
    // The universal APK carries three copies of the same native code
    // (`libflutter.so` + `libapp.so` + `libjingle_peerconnection_so.so` for
    // arm64-v8a, armeabi-v7a and x86_64), which is ~99 MB of the 84 MB total
    // before compression. A phone only ever needs ONE of them.
    //
    // Splitting by ABI drops the download to roughly 40% for the arm64 phones
    // that make up the vast majority of the install base, and lets a 32-bit
    // Android 6 device download a 32-bit-only APK instead of paying for two
    // architectures it cannot run.
    //
    // `language` splitting is deliberately NOT enabled: the app ships exactly
    // two locale resource sets (vi/en) and the per-split overhead plus manifest
    // complexity is not worth a few hundred KB.
    // ---------------------------------------------------------------------
    splits {
        abi {
            isEnable = true
            reset()
            // x86_64 is kept for emulators and ChromeOS; x86 (32-bit) is dropped
            // because no shipping phone or supported emulator image needs it and
            // it was adding a fourth native tree for nothing.
            include("arm64-v8a", "armeabi-v7a", "x86_64")
            isUniversalApk = true
        }
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                // `storeFile` may be an absolute path (the CI keystore lives
                // outside the repo so an APK can never leak it) or a path
                // relative to `android/`. Resolve absolute paths verbatim and
                // relative ones through `file()`, which is what made the earlier
                // build fall back to the debug key on a different machine.
                val rawStoreFile = keystoreProperties.getProperty("storeFile")?.trim()
                storeFile = when {
                    rawStoreFile.isNullOrEmpty() -> null
                    File(rawStoreFile).isAbsolute -> File(rawStoreFile)
                    else -> file(rawStoreFile)
                }
                storePassword = keystoreProperties.getProperty("storePassword")

                // Full three-scheme signing. Play requires v2+; v1 (JAR) is still
                // needed by a handful of OEM launchers and sideload installers on
                // Android 6 and by some enterprise MDMs, and v3 carries the key
                // rotation lineage. Signing with all three costs ~40 KB and is the
                // only way an APK installs everywhere.
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
                // v4 is a sidecar `.idsig` file for incremental install; it is not
                // part of the APK itself and Flutter's build does not emit it.
                enableV4Signing = false
            }
        }
    }

    buildTypes {
        getByName("release") {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // v8.1.0 anti-RE hardening: non-debuggable, R8 full mode + resource
            // shrinking, paired with `--obfuscate --split-debug-info`.
            isDebuggable = false
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        getByName("debug") {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
        resources {
            excludes += setOf(
                "DebugProbesKt.bin",
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
            )
        }
    }
}

// Kotlin JVM target must match the Java target (17). AGP 9 removed
// compilerOptions from the android {} block, so configure it on the
// Kotlin extension instead.
kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
