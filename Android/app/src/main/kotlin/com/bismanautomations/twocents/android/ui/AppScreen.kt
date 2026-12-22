@file:OptIn(ExperimentalMaterial3Api::class)

package com.bismanautomations.twocents.android.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bismanautomations.twocents.android.AppViewModel
import com.bismanautomations.twocents.android.UiState
import com.bismanautomations.twocents.core.model.Expense

private enum class Tab(val label: String, val symbol: String) {
    BUDGET("Budget", "\uD83D\uDCCA"),
    ACTIVITY("Activity", "\uD83E\uDDFE"),
    SETTINGS("Settings", "\u2699\uFE0F"),
}

/** What the editor is showing: a new expense, or one to change. */
private sealed interface Editing {
    data object New : Editing
    data class Existing(val expense: Expense) : Editing
}

@Composable
fun AppScreen(viewModel: AppViewModel) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(state.message) {
        state.message?.let {
            snackbar.showSnackbar(it)
            viewModel.dismissMessage()
        }
    }

    when {
        !state.configured -> NotConfigured(state.environment)
        !state.signedIn -> SignInScreen(state, snackbar, onSignIn = viewModel::startSignIn)
        else -> SignedIn(viewModel, state, snackbar)
    }
}

@Composable
private fun SignedIn(viewModel: AppViewModel, state: UiState, snackbar: SnackbarHostState) {
    var tab by rememberSaveable { mutableStateOf(Tab.BUDGET) }
    var editing by remember { mutableStateOf<Editing?>(null) }
    val budget = state.budget

    editing?.let { current ->
        if (budget != null) {
            BackHandler { editing = null }
            ExpenseEditor(
                budget = budget,
                existing = (current as? Editing.Existing)?.expense,
                spenderName = state.spenderName,
                saving = state.syncing,
                snackbar = snackbar,
                onSave = { draft, existing -> viewModel.saveExpense(draft, existing) { editing = null } },
                onDelete = { expense -> viewModel.deleteExpense(expense) { editing = null } },
                onClose = { editing = null },
            )
            return
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(title = { Text(budget?.household?.displayName ?: "Two Cents") })
        },
        snackbarHost = { SnackbarHost(snackbar) },
        floatingActionButton = {
            if (budget != null && tab != Tab.SETTINGS) {
                ExtendedFloatingActionButton(onClick = { editing = Editing.New }) { Text("+ Add expense") }
            }
        },
        bottomBar = {
            NavigationBar {
                Tab.entries.forEach { item ->
                    NavigationBarItem(
                        selected = tab == item,
                        onClick = { tab = item },
                        icon = { Text(item.symbol) },
                        label = { Text(item.label) },
                    )
                }
            }
        },
    ) { padding ->
        PullToRefreshBox(
            isRefreshing = state.syncing,
            onRefresh = viewModel::refresh,
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
            when {
                tab == Tab.SETTINGS -> SettingsScreen(state, viewModel)
                budget == null -> NoBudgets(state.syncing, onRetry = viewModel::refresh)
                tab == Tab.BUDGET -> BudgetScreen(state, budget, viewModel.math, onMonth = viewModel::showMonth)
                else -> ActivityScreen(state, budget, viewModel.math, onMonth = viewModel::showMonth) {
                    editing = Editing.Existing(it)
                }
            }
        }
    }
}

@Composable
private fun NoBudgets(syncing: Boolean, onRetry: () -> Unit) {
    CenteredMessage(
        title = if (syncing) "Getting your budget from iCloud…" else "No budget found",
        body = if (syncing) null else
            "Sign in with the same Apple ID you use for Two Cents on iPhone. If your spouse shared " +
                "the budget with you, accept the invite on your iPhone first.",
        action = if (syncing) null else ("Try again" to onRetry),
        busy = syncing,
    )
}

@Composable
private fun NotConfigured(environment: String) {
    val (property, secret) = if (environment == "development") {
        "twocents.cloudkitApiTokenDev" to "CLOUDKIT_API_TOKEN_DEV"
    } else {
        "twocents.cloudkitApiToken" to "CLOUDKIT_API_TOKEN"
    }
    CenteredMessage(
        title = "This build has no iCloud API token",
        body = "It uses the iCloud $environment environment. Add a CloudKit API token made in " +
            "that environment as $property in local.properties (or $secret) and build " +
            "again. See Android/README.md.",
    )
}

@Composable
fun CenteredMessage(title: String, body: String?, action: Pair<String, () -> Unit>? = null, busy: Boolean = false) {
    Box(Modifier.fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (busy) CircularProgressIndicator()
            Text(title, style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center)
            body?.let { Text(it, style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center) }
            action?.let { (label, onClick) ->
                Spacer(Modifier.height(4.dp))
                Button(onClick = onClick) { Text(label) }
            }
        }
    }
}
