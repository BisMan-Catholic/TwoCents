package com.bismanautomations.twocents.android.data

import android.content.Context
import com.bismanautomations.twocents.android.BuildConfig
import com.bismanautomations.twocents.core.cloudkit.CloudKitClient
import com.bismanautomations.twocents.core.cloudkit.CloudKitConfig
import com.bismanautomations.twocents.core.sync.BudgetSync
import okhttp3.OkHttpClient
import java.io.File
import java.util.concurrent.TimeUnit

/** The app's long-lived objects. */
class AppGraph(context: Context) {
    val config = CloudKitConfig(
        containerID = BuildConfig.CLOUDKIT_CONTAINER,
        environment = BuildConfig.CLOUDKIT_ENVIRONMENT,
        apiToken = BuildConfig.CLOUDKIT_API_TOKEN,
    )
    private val http = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .build()
    val client = CloudKitClient(config, KeystoreTokenStore(context), http)
    val sync = BudgetSync(client, FileCache(File(context.filesDir, "icloud-budget-${config.environment}.json")))
    val settings = Settings(context)
}

/** Small per-device settings (like the iPhone app's App Group defaults). */
class Settings(context: Context) {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    /** The name shown on expenses you log ("Donavan", "Gianna", …). */
    var spenderName: String
        get() = prefs.getString("spenderName", "").orEmpty()
        set(value) = prefs.edit().putString("spenderName", value).apply()

    /**
     * When the person last opened Apple's sign-in page (milliseconds), or 0. The callback is
     * only accepted shortly after, so another app or page can't sign this phone in to a
     * different Apple ID by opening the callback link.
     */
    var signInStartedAt: Long
        get() = prefs.getLong("signInStartedAt", 0)
        set(value) = prefs.edit().putLong("signInStartedAt", value).apply()

    /** The budget to show when there's more than one. */
    var selectedBudget: String?
        get() = prefs.getString("selectedBudget", null)
        set(value) = prefs.edit().putString("selectedBudget", value).apply()
}
