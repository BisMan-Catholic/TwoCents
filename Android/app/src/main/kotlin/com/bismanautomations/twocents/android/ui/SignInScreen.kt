package com.bismanautomations.twocents.android.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bismanautomations.twocents.android.UiState

@Composable
fun SignInScreen(state: UiState, snackbar: SnackbarHostState, onSignIn: () -> Unit) {
    Scaffold(snackbarHost = { SnackbarHost(snackbar) }) { padding ->
        Column(
            modifier = Modifier.padding(padding).fillMaxSize().padding(32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        ) {
            Text("\uD83E\uDE99", style = MaterialTheme.typography.displayLarge)
            Text("Two Cents", style = MaterialTheme.typography.headlineMedium)
            Text(
                "Your budget lives in iCloud. Sign in with the Apple ID you use for Two Cents on " +
                    "iPhone to see and add to the same budget.",
                style = MaterialTheme.typography.bodyLarge,
                textAlign = TextAlign.Center,
            )
            Button(onClick = onSignIn, enabled = !state.signingIn, modifier = Modifier.fillMaxWidth()) {
                Text(if (state.signingIn) "Opening Apple sign-in…" else "Sign in with Apple ID")
            }
            Text(
                "Apple's own page asks for your password; Two Cents never sees it. Tick \"Keep me " +
                    "signed in\" to stay signed in for two weeks.",
                style = MaterialTheme.typography.bodySmall,
                textAlign = TextAlign.Center,
            )
            if (state.environment != "production") {
                Text(
                    "Test build: uses the iCloud ${state.environment} environment.",
                    style = MaterialTheme.typography.labelSmall,
                    textAlign = TextAlign.Center,
                )
            }
        }
    }
}
