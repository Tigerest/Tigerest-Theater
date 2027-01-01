plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
// The television edition: its own app beside the phone's. No web page and no Qt; the player, the danmaku and the
// settings are the phone app's own files (sharedKotlin below), everything on screen is made for a remote.
val appVersion = "3.5.1"
/** Above every beta package of the same version (3.5.0-beta1 was 30500_01): the television installs it over them. */
val stable = 99
val versionParts = appVersion.split('.').map(String::toInt)
check(versionParts.size == 3 && versionParts.drop(1).all { it in 0..99 }) { "Invalid app version $appVersion" }
val gitRevision = runCatching {
    providers.exec { commandLine("git", "rev-parse", "--short=8", "HEAD"); isIgnoreExitValue = true }.standardOutput.asText.get().trim()
}.getOrDefault("").takeIf { it.matches(Regex("[0-9a-f]+")) } ?: ""

/** Files of the phone app that need neither its web page nor Qt, taken as they are. */
val sharedKotlin = listOf("is/xyz/mpv/MPVLib.kt") + listOf(
    "BlackStart", "BoundedRead", "ClientIdentity", "CommunityBridgePolicy", "DanmakuClock", "DanmakuMatch", "DanmakuOverlay", "DanmakuParser",
    "DanmakuRepository", "DanmakuRequestGeneration", "DanmakuTimeline", "DanmakuUser", "DiagnosticsLog", "EpisodeQueue",
    "ExternalSubtitles", "IntroSkip", "MpvSurface", "PlaybackContract", "PlaybackController", "PlaybackState", "PlayerAccent",
    "PrivateDanmakuConfiguration", "Repeats", "ScreenAwake", "ServerAddress", "ServerCheck", "SessionClock", "SettingsPolicy", "SettingsStore",
    "SharedDanmakuMapping", "SmallWindow", "SoundFocus", "StartCurtain", "SubtitleOverlay", "TemporaryPlaybackSpeed", "VideoSurfaceGate", "WaitFigure", "WaitWords",
).map { "top/tigerest/theater/$it.kt" }
val phone = rootProject.layout.projectDirectory.dir("app/src/main")
val sharedSources = tasks.register<Sync>("syncSharedKotlin") {
    from(phone.dir("java")) { include(sharedKotlin) }
    into(layout.buildDirectory.dir("shared/java"))
    doLast { sharedKotlin.forEach { check(destinationDir.resolve(it).isFile) { "Shared file is gone: $it" } } }
}
val sharedPictures = tasks.register<Sync>("syncSharedPictures") {
    from(phone.dir("res")) { include("drawable/start_*.xml", "raw/wait_*.webp") }
    into(layout.buildDirectory.dir("shared/res"))
}
val sharedAssets = tasks.register<Sync>("syncSharedAssets") {
    from(rootProject.file("../resources/settings/settings_description.json")) { into("shared") }
    from(rootProject.file("../native/librarySearchData.js")) { into("shared") }
    from(rootProject.file("../native/home-art")) { include("*.png", "*.jpg", "*.webp"); into("shared/home-art") }
    from(phone.dir("assets/licenses")) { exclude("Qt*", "OpenSSL*", "NOTICE.txt"); into("licenses") }
    into(layout.buildDirectory.dir("shared/assets"))
}
val runtime = tasks.register<Exec>("prepareRuntime") {
    workingDir(rootProject.projectDir)
    commandLine("python", "tools/prepare_tv_runtime.py", layout.buildDirectory.dir("shared/runtime").get().asFile.path)
    inputs.files(rootProject.file("tools/prepare_tv_runtime.py"), rootProject.file("tv/native-runtime.lock.json"))
    outputs.dir(layout.buildDirectory.dir("shared/runtime"))
}
android {
    // The shared files name R and BuildConfig without a package, so both apps have one namespace.
    namespace = "top.tigerest.theater"
    compileSdk = 36
    defaultConfig {
        applicationId = "top.tigerest.theater.tv"
        minSdk = 28
        targetSdk = 36
        versionCode = (versionParts[0] * 10_000 + versionParts[1] * 100 + versionParts[2]) * 100 + stable
        versionName = appVersion
        buildConfigField("String", "GIT_REVISION", "\"$gitRevision\"")
        buildConfigField("String", "CLIENT_PLATFORM", "\"Android TV\"")
        // May be started on the made-up server of android/tests (AppModel.openFixture).
        buildConfigField("boolean", "FIXTURE", "false")
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    buildTypes {
        // The television emulators are x86; what is given out is for ARM only.
        debug { buildConfigField("boolean", "FIXTURE", "true"); applicationIdSuffix = ".debug"; resValue("string", "app_name", "大河影院 TV（调试）"); ndk { abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86") } }
        release { isMinifyEnabled = false; resValue("string", "app_name", "大河影院 TV"); ndk { abiFilters += listOf("armeabi-v7a", "arm64-v8a") } }
        // The release's code for android/tests/tv_speed.py: debuggable code runs several times slower and says nothing about a television.
        create("measure") {
            initWith(getByName("release")); matchingFallbacks += "release"; signingConfig = signingConfigs.getByName("debug"); isProfileable = true
            buildConfigField("boolean", "FIXTURE", "true"); applicationIdSuffix = ".debug"; resValue("string", "app_name", "大河影院 TV（测速）"); ndk { abiFilters += "x86" }
        }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    buildFeatures { buildConfig = true }
    sourceSets.getByName("main") {
        java.srcDir(layout.buildDirectory.dir("shared/java"))
        res.srcDir(layout.buildDirectory.dir("shared/res"))
        assets.srcDir(layout.buildDirectory.dir("shared/assets"))
        assets.srcDir(layout.buildDirectory.dir("shared/runtime/assets"))
        jniLibs.srcDir(layout.buildDirectory.dir("shared/runtime/libs"))
    }
    packaging { jniLibs { useLegacyPackaging = true; keepDebugSymbols += "**/*.so" } }
    testOptions { unitTests.isReturnDefaultValues = true }
    lint {
        // The shared files were written for Android 15; this app runs on 9.
        fatal += "NewApi"; abortOnError = true; checkReleaseBuilds = true
        disable += listOf("SetTextI18n", "GradleDependency", "NewerVersionAvailable", "AndroidGradlePluginVersion", "HardcodedText")
    }
}
tasks.named("preBuild") { dependsOn(sharedSources, sharedPictures, sharedAssets, runtime) }
kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
dependencies {
    implementation("androidx.activity:activity-ktx:1.10.1")
    implementation("androidx.recyclerview:recyclerview:1.4.0")
    implementation("androidx.leanback:leanback:1.0.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.9.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.9.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
    testImplementation("org.json:json:20250517")
}
