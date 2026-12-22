pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "TwoCentsAndroid"

// The budget logic and the iCloud client are plain Kotlin, so they build and test anywhere.
include(":core")

// The Android app needs the Android SDK. Leave it out where there's no SDK, or with
// -PcoreOnly=true.
val hasAndroidSdk = System.getenv("ANDROID_HOME") != null ||
    System.getenv("ANDROID_SDK_ROOT") != null ||
    file("local.properties").takeIf { it.exists() }?.readText()?.contains("sdk.dir") == true
if (hasAndroidSdk && providers.gradleProperty("coreOnly").orNull != "true") {
    include(":app")
}
