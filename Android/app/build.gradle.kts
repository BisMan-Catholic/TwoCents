import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// CloudKit API tokens are never committed. Each comes from a Gradle property (in
// ~/.gradle/gradle.properties or local.properties) or an environment variable, as CI does
// from repository secrets. A token only works in the CloudKit environment it was made in:
// - release builds use Production with twocents.cloudkitApiToken / CLOUDKIT_API_TOKEN
// - debug builds use Development with twocents.cloudkitApiTokenDev / CLOUDKIT_API_TOKEN_DEV
//   (set twocents.debugUsesProduction=true to point a debug build at the real budget)
val localProperties = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use(::load)
}
fun setting(name: String, env: String, default: String = ""): String =
    providers.gradleProperty(name).orNull
        ?: localProperties.getProperty(name)
        ?: providers.gradleProperty(env).orNull
        ?: System.getenv(env)
        ?: default

val cloudKitContainer = setting("twocents.cloudkitContainer", "CLOUDKIT_CONTAINER", "iCloud.com.bismanautomations.twocents")
val productionToken = setting("twocents.cloudkitApiToken", "CLOUDKIT_API_TOKEN")
val developmentToken = setting("twocents.cloudkitApiTokenDev", "CLOUDKIT_API_TOKEN_DEV")
val debugUsesProduction = setting("twocents.debugUsesProduction", "TWOCENTS_DEBUG_USES_PRODUCTION").toBoolean()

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
        versionCode = providers.gradleProperty("ckVersionCode").get().toInt()
        versionName = providers.gradleProperty("ckVersionName").get()
        // Runs PlayStoreScreenshotsTest for the Google Play assets workflow.
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        buildConfigField("String", "CLOUDKIT_CONTAINER", quoted(cloudKitContainer))
        // Apple sends the sign-in back to cloudkit-<container, lowercased>://
        manifestPlaceholders["cloudkitScheme"] = "cloudkit-" + cloudKitContainer.lowercase()
    }

    signingConfigs {
        // CI passes the upload key through environment variables; local builds stay unsigned or debug-signed.
        val keystore = System.getenv("CK_UPLOAD_KEYSTORE")
        if (keystore != null) {
            create("upload") {
                storeFile = file(keystore)
                storePassword = System.getenv("CK_UPLOAD_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("CK_UPLOAD_KEY_ALIAS")
                keyPassword = System.getenv("CK_UPLOAD_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            val production = debugUsesProduction
            buildConfigField("String", "CLOUDKIT_ENVIRONMENT", quoted(if (production) "production" else "development"))
            buildConfigField("String", "CLOUDKIT_API_TOKEN", quoted(if (production) productionToken else developmentToken))
        }
        // A debug build against Production, for trying the real budget without a release key.
        create("prodDebug") {
            initWith(getByName("debug"))
            buildConfigField("String", "CLOUDKIT_ENVIRONMENT", quoted("production"))
            buildConfigField("String", "CLOUDKIT_API_TOKEN", quoted(productionToken))
        }
        release {
            buildConfigField("String", "CLOUDKIT_ENVIRONMENT", quoted("production"))
            buildConfigField("String", "CLOUDKIT_API_TOKEN", quoted(productionToken))
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfigs.findByName("upload")?.let { signingConfig = it }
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
    androidTestImplementation(libs.androidx.test.ext.junit)
    androidTestImplementation(libs.androidx.test.runner)
    androidTestImplementation(libs.androidx.test.uiautomator)
}
