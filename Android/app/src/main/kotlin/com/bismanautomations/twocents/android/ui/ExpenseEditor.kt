@file:OptIn(ExperimentalMaterial3Api::class)

package com.bismanautomations.twocents.android.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.bismanautomations.twocents.core.budget.Money
import com.bismanautomations.twocents.core.model.Budget
import com.bismanautomations.twocents.core.model.Expense
import com.bismanautomations.twocents.core.model.ExpenseDraft
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

private val dateFormat = DateTimeFormatter.ofPattern("EEE, MMM d, yyyy")

@Composable
fun ExpenseEditor(
    budget: Budget,
    existing: Expense?,
    spenderName: String,
    saving: Boolean,
    snackbar: SnackbarHostState,
    onSave: (ExpenseDraft, Expense?) -> Unit,
    onDelete: (Expense) -> Unit,
    onClose: () -> Unit,
) {
    val zone = ZoneId.systemDefault()
    val categories = budget.activeCategories
    var amount by remember { mutableStateOf(existing?.let { Money.plain(it.amountCents) } ?: "") }
    var merchant by remember { mutableStateOf(existing?.merchant.orEmpty()) }
    var note by remember { mutableStateOf(existing?.note.orEmpty()) }
    var day by remember { mutableStateOf(existing?.date?.atZone(zone)?.toLocalDate() ?: LocalDate.now()) }
    // Like the iPhone app: the merchant's last category, else "Other", else the first one.
    val fallback = categories.firstOrNull { it.displayName == "Other" } ?: categories.firstOrNull()
    var categoryName by remember {
        mutableStateOf(existing?.categoryRecordName ?: fallback?.recordName)
    }
    var pickedCategory by remember { mutableStateOf(existing != null) }
    var showDatePicker by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    val cents = Money.parse(amount)

    fun dateToSave(): Instant {
        val original = existing?.date
        return when {
            original != null && original.atZone(zone).toLocalDate() == day -> original
            day == LocalDate.now() -> Instant.now()
            else -> day.atTime(LocalTime.NOON).atZone(zone).toInstant()
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(if (existing == null) "New Expense" else "Edit Expense") },
                navigationIcon = { TextButton(onClick = onClose) { Text("Cancel") } },
                actions = {
                    TextButton(
                        enabled = cents != null && !saving,
                        onClick = save@{
                            val amountCents = cents ?: return@save
                            onSave(
                                ExpenseDraft(
                                    amountCents = amountCents,
                                    merchant = merchant,
                                    note = note,
                                    date = dateToSave(),
                                    categoryRecordName = categoryName,
                                    spenderName = existing?.spenderName ?: spenderName,
                                ),
                                existing,
                            )
                        },
                    ) { Text(if (saving) "Saving…" else "Save") }
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        Column(
            Modifier.padding(padding).fillMaxSize().imePadding().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            OutlinedTextField(
                value = amount,
                onValueChange = { amount = it },
                label = { Text("Amount") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                modifier = Modifier.fillMaxWidth(),
                isError = amount.isNotEmpty() && cents == null,
            )
            OutlinedTextField(
                value = merchant,
                onValueChange = { value ->
                    merchant = value
                    if (!pickedCategory) budget.suggestedCategory(value)?.let { categoryName = it.recordName }
                },
                label = { Text("Where") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words),
                modifier = Modifier.fillMaxWidth(),
            )
            Text("Category", style = MaterialTheme.typography.labelLarge)
            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(end = 16.dp)) {
                items(categories, key = { it.recordName }) { category ->
                    FilterChip(
                        selected = categoryName == category.recordName,
                        onClick = { categoryName = category.recordName; pickedCategory = true },
                        label = { Text("${category.displayEmoji} ${category.displayName}") },
                    )
                }
            }
            OutlinedButton(onClick = { showDatePicker = true }, modifier = Modifier.fillMaxWidth()) {
                Text(if (day == LocalDate.now()) "Today" else day.format(dateFormat))
            }
            OutlinedTextField(
                value = note,
                onValueChange = { note = it },
                label = { Text("Note") },
                modifier = Modifier.fillMaxWidth(),
            )
            val who = existing?.spenderName ?: spenderName.ifBlank { null }
            Text(
                if (who != null) "Logged by $who" else "Set your name in Settings so your spouse sees who spent it.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (existing != null) {
                Button(
                    onClick = { confirmDelete = true },
                    enabled = !saving,
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("Delete Expense") }
            }
        }
    }

    if (showDatePicker) {
        val pickerState = rememberDatePickerState(
            initialSelectedDateMillis = day.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
        )
        DatePickerDialog(
            onDismissRequest = { showDatePicker = false },
            confirmButton = {
                TextButton(onClick = {
                    pickerState.selectedDateMillis?.let {
                        day = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()
                    }
                    showDatePicker = false
                }) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { showDatePicker = false }) { Text("Cancel") } },
        ) { DatePicker(state = pickerState) }
    }

    if (confirmDelete && existing != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete this expense?") },
            text = { Text("It's removed from the budget on every device, including your spouse's.") },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; onDelete(existing) }) { Text("Delete", color = OverColor) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Cancel") } },
        )
    }
}
