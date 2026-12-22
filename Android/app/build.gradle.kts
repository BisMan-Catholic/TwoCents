import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// The CloudKit API token is never committed. Give it as a Gradle property
// (twocents.cloudkitApiToken in ~/.gradle/gradle.properties or local.properties) or in the
// CLOUDKIT_API_TOKEN environment variable, as CI does from a repository secret.
val localProperties = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use(::load)
}
fun setting(name: String, env: String, default: String = ""): String =
    providers.gradleProperty(name).orNull
        ?: localProperties.getProperty(name)
        ?: System.getenv(env)
        ?: default

val cloudKitContainer = setting("twocents.cloudkitContainer", "CLOUDKIT_CONTAINER", "iCloud.com.bismanautomations.twocents")
val cloudKitEnvironment = setting("twocents.cloudkitEnvironment", "CLOUDKIT_ENVIRONMENT", "production")
val cloudKitApiToken = setting("twocents.cloudkitApiToken", "CLOUDKIT_API_TOKEN")

fun quoted(value: String) = "\"" + value.replace("\\", "\\\\").replace("\"", "\\\"") + "\""

android {
    namespace = "com.bismanautomations.twocents.android"
    // Compose 1.13 and AndroidX need API 37.1 or later to compile against.
    compileSdk {
        version = release(37) {
            minorApiLevel = 2
        }
    }

    defaultConfig {
        applicationId = "com.bismanautomations.twocents"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"

        buildConfigField("String", "CLOUDKIT_CONTAINER", quoted(cloudKitContainer))
        buildConfigField("String", "CLOUDKIT_ENVIRONMENT", quoted(cloudKitEnvironment))
        buildConfigField("String", "CLOUDKIT_API_TOKEN", quoted(cloudKitApiToken))
        // Apple sends the sign-in back to cloudkit-<container, lowercased>://
        manifestPlaceholders["cloudkitScheme"] = "cloudkit-" + cloudKitContainer.lowercase()
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
    }
}

dependencies {
    implementation(project(":core"))
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.activity.compose)
    implementation(libs.browser)
    implementation(libs.core.ktx)
    implementation(libs.lifecycle.viewmodel.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.coroutines.android)
    debugImplementation(libs.compose.ui.tooling)
}
