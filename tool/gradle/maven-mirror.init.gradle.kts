// CI only (installed into ~/.gradle/init.d by .github/workflows/build.yml).
//
// repo.maven.apache.org rate-limits shared GitHub runner IPs (HTTP 429), which
// breaks plugin and dependency resolution at random. Resolve Maven Central
// artifacts through Google's official mirror first; anything not found there
// falls through to the build's own repositories as usual.

val mirror = "https://maven-central.storage-download.googleapis.com/maven2/"

beforeSettings {
    pluginManagement.repositories {
        maven(mirror)
        gradlePluginPortal()
    }
}

allprojects {
    buildscript.repositories { maven(mirror) }
    repositories { maven(mirror) }
}
