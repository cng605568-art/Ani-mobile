// CI only (installed into ~/.gradle/init.d by .github/workflows/build.yml).
//
// repo.maven.apache.org rate-limits shared GitHub runner IPs (HTTP 429), which
// breaks plugin and dependency resolution at random. This routes Maven Central
// traffic through Google's official mirror:
//  * plugin resolution checks the mirror before the Gradle Plugin Portal (the
//    portal itself redirects Central-hosted artifacts to repo.maven.apache.org);
//  * every existing mavenCentral() repository is re-pointed at the mirror.
// No project-level repositories are added, so builds that only allow
// settings-declared repositories are unaffected.

val mirror = "https://maven-central.storage-download.googleapis.com/maven2/"
val centralPrefixes = listOf("https://repo.maven.apache.org/maven2", "https://repo1.maven.org/maven2")

fun RepositoryHandler.redirectCentral() {
    all {
        val repo = this
        if (repo is MavenArtifactRepository && centralPrefixes.any { repo.url.toString().startsWith(it) }) {
            repo.setUrl(mirror)
        }
    }
}

beforeSettings {
    pluginManagement.repositories {
        maven(mirror) { name = "MavenCentralMirror" }
        gradlePluginPortal()
    }
    pluginManagement.repositories.redirectCentral()
    dependencyResolutionManagement.repositories.redirectCentral()
}

allprojects {
    buildscript.repositories.redirectCentral()
    repositories.redirectCentral()
}
