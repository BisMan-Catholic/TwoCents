package com.bismanautomations.twocents.android

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.browser.customtabs.CustomTabsIntent
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.bismanautomations.twocents.android.ui.AppScreen
import com.bismanautomations.twocents.android.ui.TwoCentsTheme
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private lateinit var viewModel: AppViewModel

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val graph = (application as TwoCentsApplication).graph
        val storeScreenshots = BuildConfig.DEBUG && intent.getBooleanExtra(EXTRA_STORE_SCREENSHOTS, false)
        viewModel = ViewModelProvider(
            this,
            viewModelFactory { initializer { AppViewModel(graph, storeScreenshots) } },
        )[AppViewModel::class.java]

        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                viewModel.openUrl.collect { url ->
                    CustomTabsIntent.Builder().build().launchUrl(this@MainActivity, Uri.parse(url))
                }
            }
        }
        if (savedInstanceState == null && !storeScreenshots) handleCallback(intent)

        setContent {
            TwoCentsTheme {
                AppScreen(viewModel)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleCallback(intent)
    }

    /**
     * Apple's sign-in page redirects to cloudkit-<container>://…?ckWebAuthToken=…
     * Any app or page can open that link, so [AppViewModel.completeSignIn] only accepts it
     * within 15 minutes of this app opening Apple's page, and only once per sign-in.
     */
    private fun handleCallback(intent: Intent?) {
        val data = intent?.data ?: return
        if (intent.action != Intent.ACTION_VIEW) return
        if (data.scheme != (application as TwoCentsApplication).graph.config.callbackScheme) return
        viewModel.completeSignIn(data.toString())
        // Don't handle the same callback again after a configuration change.
        setIntent(Intent(this, MainActivity::class.java))
    }

    companion object {
        /** Opens the made-up budget for the Google Play screenshots (debug builds only). */
        const val EXTRA_STORE_SCREENSHOTS = "com.bismanautomations.twocents.STORE_SCREENSHOTS"
    }
}
