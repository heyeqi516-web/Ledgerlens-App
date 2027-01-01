import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Flutter forwards the same base64-encoded dart-defines to every build type.
// Select the native identity, Kotlin resources and Flutter UI in one place.
val buildFlags = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',')
    .filter(String::isNotEmpty)
    .map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
val studioEdition = "LEDGER_G=true" in buildFlags
val probe = "LEDGER_PROBE=true" in buildFlags
val useDistributionKey = "LEDGER_PUBLISH=true" in buildFlags
require(!useDistributionKey || (!probe && !studioEdition)) { "Only the main Ledger application can be signed for distribution" }
fun signingValue(name: String): String = System.getenv(name)?.takeIf { it.isNotBlank() }
    ?: error("Missing signing variable $name")

// Resolve local AARs before AGP inspects native libraries and manifests.
val speechDir = rootProject.file(".gradle/ledger-speech")
val speechScript = rootProject.file("../../tools/prepare_voice.py")
val python = if (System.getProperty("os.name").startsWith("Windows")) "python" else "python3"
providers.exec {
    commandLine(python, "-B", speechScript.absolutePath)
    if (gradle.startParameter.isOffline) args("--offline")
}.result.get().assertNormalExitValue()

// The language runtime loads the CPU library directly. Extract only that
// native file, not the Android interpreter, NPU manager or download services.
val cpuAar by configurations.creating {
    isCanBeConsumed = false
    isTransitive = false
}
val cpuDirectory = layout.buildDirectory.dir("generated/voice-cpu")
// Use the same bzip2 reader in Android and the offline JVM archive tests.
val speechCompression by configurations.creating {
    isCanBeConsumed = false
    isTransitive = false
}
configurations.getByName("implementation").extendsFrom(speechCompression)
val speechTestLibraries by tasks.registering(Sync::class) {
    from(speechCompression)
    into(rootProject.layout.buildDirectory.dir("ledger-tests/speech-libs"))
}
val extractVoiceCpu by tasks.registering(Sync::class) {
    val archives = cpuAar
    from(archives.elements.map { items -> items.map { zipTree(it.asFile) } }) {
        include("jni/*/libLiteRt.so")
    }
    into(cpuDirectory)
}
tasks.named("preBuild") { dependsOn(extractVoiceCpu, speechTestLibraries) }

android {
    packaging.resources.merges += setOf("META-INF/NOTICE.txt", "META-INF/LICENSE.txt")
    sourceSets.getByName("main").jniLibs.srcDir(cpuDirectory.get().dir("jni").asFile)
    // Keep the optional speech model outside the APK, even on a warm 1.1.0 build.
    // GitHub distributes APKs directly. Android extracts compressed shared libraries on install.
    packaging.jniLibs.useLegacyPackaging = true
    namespace = "dev.sierror.ledger"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.ledgerlens.app"
        // Production is independently installable beside the pre-1.0
        // debug-signed previews. Never share the production ID with a probe.
        if (studioEdition) applicationIdSuffix = ".g"
        if (probe) applicationIdSuffix = ".probe"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Native AARs include their own ABIs. Keep only the ones the Flutter
    // engine actually targets so a partial ABI cannot be installed.
    val targets = providers.gradleProperty("target-platform").orNull?.split(',').orEmpty()
    if (useDistributionKey) {
        require(targets == listOf("android-arm64")) { "Build the release with --target-platform android-arm64" }
    }
    if (targets.isNotEmpty()) {
        val abiByTarget = mapOf(
            "android-x86" to "x86",
            "android-arm" to "armeabi-v7a",
            "android-arm64" to "arm64-v8a",
            "android-x64" to "x86_64",
        )
        val selected = targets.mapNotNull(abiByTarget::get)
        if (selected.isNotEmpty()) {
            packaging.jniLibs.excludes.addAll(
                (abiByTarget.values - selected.toSet()).map { "**/$it/*.so" }
            )
        }
    }

    if (studioEdition) {
        sourceSets.matching { it.name == "release" || it.name == "debug" || it.name == "profile" }
            .configureEach { res.srcDir("src/studio/res") }
    }

    if (useDistributionKey) {
        signingConfigs.create("distribution") {
            storeFile = file(signingValue("LEDGER_KEYSTORE"))
            storePassword = signingValue("LEDGER_STORE_PASSWORD")
            keyAlias = signingValue("LEDGER_KEY_ALIAS")
            keyPassword = signingValue("LEDGER_KEY_PASSWORD")
        }
    }
    buildTypes {
        release {
            proguardFiles("proguard-rules.pro")
            signingConfig = signingConfigs.getByName(if (useDistributionKey) "distribution" else "debug")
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
    speechCompression("org.apache.commons:commons-compress:1.27.1@jar")
    speechCompression("commons-io:commons-io:2.16.1@jar")
    cpuAar("com.google.ai.edge.litert:litert:2.4.1@aar")
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.20.1") {
        exclude(group = "com.google.ai.edge.litert")
    }
    implementation(files(speechDir.resolve("sherpa.aar")))
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.24.3")
}
