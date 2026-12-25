import groovy.json.JsonSlurper

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// The "personal" build bakes in your own provider and TMDB key from ../lumen.config.json,
// so the TV opens straight into your channels. The "store" build ships with nothing in it.
// When the config names no provider, the active one saved by the desktop app (../data/lumen.json) is used.
@Suppress("UNCHECKED_CAST")
val personalConfig: String = run {
    val keys = setOf("name", "playlist", "server", "username", "password", "tmdbKey", "openSubtitlesKey")
    val f = rootProject.file("../lumen.config.json")
    val m = (if (f.exists()) (JsonSlurper().parse(f) as Map<String, Any?>) else emptyMap()).filterKeys { it in keys }.toMutableMap()
    fun blank(k: String) = (m[k] as? String).isNullOrBlank()
    val state = rootProject.file("../data/lumen.json")
    if (blank("playlist") && (blank("server") || blank("username") || blank("password")) && state.exists()) {
        val house = (JsonSlurper().parse(state) as Map<String, Any?>)["house"] as? Map<String, Any?>
        val sources = (house?.get("sources") as? List<Map<String, Any?>>).orEmpty()
        val src = sources.firstOrNull { it["id"] == house?.get("active") } ?: sources.firstOrNull()
        if (src != null) {
            if (src["type"] == "xtream") listOf("server", "username", "password").forEach { m[it] = src[it] }
            else if (src["url"] != null) m["playlist"] = src["url"]
            if (blank("name")) m["name"] = src["name"]
        }
        if (blank("tmdbKey")) (house?.get("tmdbKey") as? String)?.let { m["tmdbKey"] = it }
    }
    groovy.json.JsonOutput.toJson(m)
}

android {
    namespace = "app.lumen.tv"
    compileSdk = 35

    defaultConfig {
        applicationId = "app.lumen.tv"
        minSdk = 25
        targetSdk = 35
        versionCode = 3
        versionName = "2.0.2"
    }

    flavorDimensions += "dist"
    productFlavors {
        create("personal") {
            dimension = "dist"
            applicationIdSuffix = ".personal"
            buildConfigField("String", "BAKED_CONFIG", "\"" + personalConfig.replace("\\", "\\\\").replace("\"", "\\\"") + "\"")
        }
        create("store") {
            dimension = "dist"
            buildConfigField("String", "BAKED_CONFIG", "\"{}\"")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    buildFeatures { buildConfig = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    sourceSets["main"].assets.srcDirs("build/generated/web")
}

// The TV app serves the same UI as the desktop: ../public goes into the APK at build time,
// passed through ../web-compat.mjs so old Android boxes (WebViews that can't parse modern JS/CSS) run it too.
// The script owns the output folder; ../public stays as written for the desktop.
val webCompat by tasks.registering(Exec::class) {
    val src = rootProject.file("../public")
    val out = layout.buildDirectory.dir("generated/web/web").get().asFile
    inputs.dir(src)
    inputs.file(rootProject.file("web-compat.mjs"))
    outputs.dir(out)
    workingDir = rootProject.projectDir
    val node = listOf("/opt/homebrew/bin/node", "/usr/local/bin/node", System.getProperty("user.home") + "/.local/bin/node").firstOrNull { file(it).exists() } ?: "node"
    commandLine(node, "web-compat.mjs", src.absolutePath, out.absolutePath)
}
tasks.named("preBuild") { dependsOn(webCompat) }

dependencies {
    val media3 = "1.4.1"
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.media3:media3-ui:$media3")
    implementation("androidx.media3:media3-datasource-okhttp:$media3")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("org.nanohttpd:nanohttpd:2.3.1")
}
