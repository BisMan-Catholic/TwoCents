package com.bismanautomations.twocents.android.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.unit.dp
import com.bismanautomations.twocents.android.AppViewModel
import com.bismanautomations.twocents.android.UiState

@Composable
fun SettingsScreen(state: UiState, viewModel: AppViewModel) {
    var name by remember { mutableStateOf(state.spenderName) }
    var confirmSignOut by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("Your name", style = MaterialTheme.typography.titleMedium)
        OutlinedTextField(
            value = name,
            onValueChange = { name = it; viewModel.setSpenderName(it.trim()) },
            label = { Text("Shown on expenses you log") },
            singleLine = true,
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words),
            modifier = Modifier.fillMaxWidth(),
        )

        if (state.budgets.size > 1) {
            HorizontalDivider()
            Text("Budget", style = MaterialTheme.typography.titleMedium)
            val selected = state.budget
            state.budgets.forEach { budget ->
                Row(
                    Modifier.fillMaxWidth().clickable { viewModel.selectBudget(budget) },
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    RadioButton(selected = budget == selected, onClick = { viewModel.selectBudget(budget) })
                    Column {
                        Text(budget.household.displayName)
                        Text(
                            if (budget.household.isShared) "Shared with you" else "Yours",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }

        HorizontalDivider()
        Text("iCloud", style = MaterialTheme.typography.titleMedium)
        Text(
            "Signed in with your Apple ID. Changes sync with Two Cents on iPhone, iPad and Mac. " +
                "Pull down on the budget to check for new expenses.",
            style = MaterialTheme.typography.bodyMedium,
        )
        if (state.environment != "production") {
            Text("Using the iCloud ${state.environment} environment (test data).", style = MaterialTheme.typography.bodySmall)
        }
        OutlinedButton(onClick = viewModel::refresh, enabled = !state.syncing, modifier = Modifier.fillMaxWidth()) {
            Text(if (state.syncing) "Syncing…" else "Sync now")
        }
        OutlinedButton(onClick = { confirmSignOut = true }, modifier = Modifier.fillMaxWidth()) { Text("Sign out") }

        HorizontalDivider()
        Text(
            "Two Cents for Android shows your budget and lets you log, edit and delete expenses. " +
                "Categories, income, bills and goals are set up in the iPhone or Mac app.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }

    if (confirmSignOut) {
        AlertDialog(
            onDismissRequest = { confirmSignOut = false },
            title = { Text("Sign out?") },
            text = { Text("The budget is removed from this phone. It stays in iCloud and on your other devices.") },
            confirmButton = { TextButton(onClick = { confirmSignOut = false; viewModel.signOut() }) { Text("Sign out") } },
            dismissButton = { TextButton(onClick = { confirmSignOut = false }) { Text("Cancel") } },
        )
    }
}
