package com.bismanautomations.twocents.android.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bismanautomations.twocents.android.UiState
import com.bismanautomations.twocents.core.budget.BudgetMath
import com.bismanautomations.twocents.core.budget.Money
import com.bismanautomations.twocents.core.model.Budget
import com.bismanautomations.twocents.core.model.Expense
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private val dayFormat = DateTimeFormatter.ofPattern("EEEE, MMMM d")

@Composable
fun ActivityScreen(
    state: UiState,
    budget: Budget,
    math: BudgetMath,
    onMonth: (YearMonth) -> Unit,
    onOpen: (Expense) -> Unit,
) {
    val zone = ZoneId.systemDefault()
    val days = remember(budget, state.month) {
        budget.expenses
            .filter { it.date?.let(math::monthOf) == state.month }
            .sortedByDescending { it.date ?: Instant.EPOCH }
            .groupBy { it.date!!.atZone(zone).toLocalDate() }
            .toList()
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp)) {
        item { MonthSwitcher(state.month, onMonth) }
        if (days.isEmpty()) {
            item {
                Text(
                    "Nothing logged this month yet.",
                    Modifier.padding(vertical = 24.dp),
                    style = MaterialTheme.typography.bodyLarge,
                )
            }
        }
        days.forEach { (day, expenses) ->
            item(key = "day-$day") { DayHeader(day, expenses.filterNot { it.excludeFromBudget }.sumOf { it.amountCents }) }
            items(expenses, key = { it.recordName }) { expense ->
                ExpenseRow(budget, expense, onClick = { onOpen(expense) })
                HorizontalDivider()
            }
        }
    }
}

@Composable
private fun DayHeader(day: LocalDate, totalCents: Long) {
    Row(Modifier.fillMaxWidth().padding(top = 16.dp, bottom = 4.dp)) {
        Text(
            if (day == LocalDate.now()) "Today" else day.format(dayFormat),
            Modifier.weight(1f),
            style = MaterialTheme.typography.titleSmall,
        )
        Text(Money.format(totalCents), style = MaterialTheme.typography.titleSmall)
    }
}

@Composable
private fun ExpenseRow(budget: Budget, expense: Expense, onClick: () -> Unit) {
    val category = budget.category(expense.categoryRecordName)
    val title = expense.merchant?.takeIf { it.isNotBlank() } ?: category?.displayName ?: "Expense"
    val details = listOfNotNull(
        expense.spenderName,
        category?.displayName ?: "Uncategorized",
        expense.note?.takeIf { it.isNotBlank() },
        "Left out of budget".takeIf { expense.excludeFromBudget },
    ).joinToString(" \u00B7 ")
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(category?.displayEmoji ?: "\u2754", style = MaterialTheme.typography.titleLarge)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                details,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Text(
            Money.format(expense.amountCents),
            style = MaterialTheme.typography.bodyLarge,
            textDecoration = if (expense.excludeFromBudget) TextDecoration.LineThrough else null,
        )
    }
}
