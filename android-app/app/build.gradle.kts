plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Release builds (fdroid/publish.sh) inject the version and the persistent signing
// key from outside the repo; every input is optional so `assembleDebug` in
// e2e/run.sh keeps working with the defaults. Each consumed value is logged
// (passwords masked) so a typo in a property/env name is visible in the build log.
fun gradleInput(name: String, default: String?, fromEnv: Boolean = false, secret: Boolean = false): String? {
    val raw = if (fromEnv) System.getenv(name) else project.findProperty(name) as String?
    val kind = if (fromEnv) "env" else "property"
    if (raw.isNullOrEmpty()) {
        logger.lifecycle("[scrcpy] $kind $name not set, using default=${default ?: "<none>"}")
        return default
    }
    logger.lifecycle("[scrcpy] $kind $name = ${if (secret) "****" else raw}")
    return raw
}

val appVersionCode = gradleInput("scrcpyVersionCode", "1")!!.toInt()
val appVersionName = gradleInput("scrcpyVersionName", "0.1-wip")!!
val releaseKeystore = gradleInput("SCRCPY_RELEASE_KEYSTORE", null, fromEnv = true)

android {
    namespace = "net.scrcpy.android"
    compileSdk = 36
    // Pin to the build-tools baked into scrcpy-e2e:dev (e2e/Dockerfile). Without
    // this, AGP 8.7.3 defaults to build-tools 34.0.0 and silently downloads it
    // from dl.google.com at build time — breaking hermetic / offline runs.
    buildToolsVersion = "37.0.0"

    defaultConfig {
        applicationId = "net.scrcpy.android"
        minSdk = 26
        targetSdk = 36
        versionCode = appVersionCode
        versionName = appVersionName

        ndk {
            // x86_64 = the emulator target (the proven, e2e-green path).
            // arm64-v8a = real-device ABI (M4 stretch): the native stack
            // cross-compiles + libscrcpy.so links as AArch64 (ELF/symbol-proven),
            // but is NOT yet tested on real hardware. abiFilters is a *filter*:
            // each ABI is only packaged when its jniLibs/<abi>/*.so are staged
            // (see stage-natives.sh <OUTPUT_DIR> <abi>), so listing both here is
            // safe for the x86_64-only e2e build (it stages x86_64 only).
            abiFilters += "x86_64"
            abiFilters += "arm64-v8a"
        }
    }

    sourceSets {
        named("main") {
            // Vendored SDL2 Android Java glue (org.libsdl.app.*). The dir is the
            // source root containing org/libsdl/app/*.java.
            java.srcDir("../../porting/vendor/sdl-android-java")
            // jniLibs default is src/main/jniLibs; the native .so are staged there
            // by stage-natives.sh before assembleDebug (gitignored build artifacts).
            jniLibs.srcDir("src/main/jniLibs")
        }
    }

    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                // Fail fast at configuration time: a release APK signed with a
                // missing/blank password would only fail much later in packaging.
                fun required(name: String, secret: Boolean = false) =
                    gradleInput(name, null, fromEnv = true, secret = secret)
                        ?: throw GradleException("$name must be set when SCRCPY_RELEASE_KEYSTORE is set")
                storeFile = file(releaseKeystore)
                storePassword = required("SCRCPY_RELEASE_KEYSTORE_PASSWORD", secret = true)
                keyAlias = required("SCRCPY_RELEASE_KEY_ALIAS")
                keyPassword = required("SCRCPY_RELEASE_KEY_PASSWORD", secret = true)
            }
        }
    }

    buildTypes {
        release {
            // Without SCRCPY_RELEASE_KEYSTORE the release APK stays unsigned
            // (AGP default); the debug build used by the e2e is unaffected.
            if (releaseKeystore != null) {
                signingConfig = signingConfigs.getByName("release")
            }
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    lint {
        // lintVital for release needs lint artifacts that are not baked into the
        // offline Gradle home of scrcpy-e2e:dev, so an offline assembleRelease
        // would fail. Lint is not part of the quality gate here (the e2e is).
        checkReleaseBuilds = false
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.appcompat:appcompat:1.7.0")
}
